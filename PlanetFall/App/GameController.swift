import SwiftUI
import QuartzCore

struct HUDState {
    var altitudeM = 1_000_000.0
    var speed = 0.0
    var vertical = 0.0
    var mach = 0.0
    var gravity = 23.7
    var accelG = 0.0
    var pressure = 0.0
    var temperature = 0.0
    var density = 0.0
    var soundSpeed = 0.0
    var warp = 1.0
    var integrity = 100.0
    var heat = 0.0
    var wind = 0.0
    var zone = 0
    var quasi = false
    var junoAudio = false
    var simTime = 0.0
    var radiusFraction = 1.0
    var shake: Float = 0
}

struct FactCard: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let text: String
}

enum Phase { case menu, playing, paused, ended }

final class GameController: ObservableObject {
    @Published var phase: Phase = .menu
    @Published var hud = HUDState()
    @Published var fact: FactCard?
    @Published var thunderNote: String?
    @Published var gyro = false { didSet { scene?.gyroEnabled = gyro } }
    @Published var pose: Double = 0 { didSet { sim.pose = pose } }
    @Published var firstPerson = false { didSet { scene?.firstPerson = firstPerson } }

    private(set) var sim = Simulation()
    private(set) var scene: SceneController?
    let audio = AudioEngine()
    let haptics = Haptics()
    private var link: CADisplayLink?
    private var lastTS: CFTimeInterval = 0
    private var hudTimer: Double = 0
    private var factTimer: Double = 0
    private var shownZone = -1
    private var shownEvents = Set<Int>()
    private var shownLightning = false
    private var shownSprite = false
    private var shownMach = false

    /// وضع العرض: يُفعَّل بمعامل التشغيل ‎-demo لتسجيل فيديو المعاينة في CI.
    let demo = ProcessInfo.processInfo.arguments.contains("-demo")
    private var demoT = 0.0

    var endTitle = ""
    var endLines: [String] = []

    func attach(_ s: SceneController) {
        scene = s
        s.onLightning = { [weak self] dist, energy, close in self?.lightning(dist: dist, energy: energy, close: close) }
        s.onSprite = { [weak self] in
            guard let self, !self.shownSprite else { return }
            self.shownSprite = true
            self.show("ظاهرة ضوئية عابرة", Content.spriteFact)
        }
    }

    func start() {
        sim = Simulation()
        sim.pose = pose
        if demo { sim.zoneSeconds = 4; sim.invulnerable = true; scene?.lightningBoost = 6; demoT = 0 }
        sim.onMachCross = { [weak self] slowing in self?.machCross(slowing: slowing) }
        shownZone = -1; shownEvents = []; shownLightning = false; shownSprite = false; shownMach = false
        fact = nil
        phase = .playing
        audio.start()
        scene?.resetCamera(heading: sim.heading)
        lastTS = 0
        link?.invalidate()
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    func pause() {
        guard phase == .playing else { return }
        phase = .paused
        link?.isPaused = true
        audio.params.master = 0
    }

    func resume() {
        guard phase == .paused else { return }
        phase = .playing
        lastTS = 0
        link?.isPaused = false
        audio.params.master = 0.9
    }

    func quit() {
        link?.invalidate(); link = nil
        audio.stop()
        phase = .menu
    }

    func setTurn(_ v: Double) { sim.turnInput = v }
    func setTrack(_ v: Double) { sim.trackInput = v }
    func resetCamera() { scene?.resetCamera(heading: sim.heading) }

    @objc private func tick(_ l: CADisplayLink) {
        let now = l.timestamp
        let dt = lastTS == 0 ? 1.0 / 60.0 : min(0.05, now - lastTS)
        lastTS = now
        if demo, let s = scene {
            demoT += dt
            // حركة كاميرا مبرمجة: دوران بطيء وتغيّر في الميل والوضعية
            s.camYaw += Float(dt) * 0.35
            s.camPitch = -0.6 - 0.5 * Float(sin(demoT * 0.4))
            sim.pose = 0.5 + 0.5 * sin(demoT * 0.25)
            sim.turnInput = sin(demoT * 0.6) > 0.7 ? 1 : 0
            let fp = demoT > 20 && demoT < 29
            if fp != firstPerson { firstPerson = fp }
        }
        sim.step(realDt: dt)
        scene?.update(sim: sim, dt: dt)
        updateAudio()
        checkFacts()
        factTimer -= dt
        if factTimer <= 0 && fact != nil { withAnimation(.easeOut(duration: 0.3)) { fact = nil } }
        hudTimer -= dt
        if hudTimer <= 0 {
            hudTimer = 1.0 / 12.0
            publishHUD()
        }
        if sim.finished { finish() }
    }

    private func publishHUD() {
        let m = sim.medium
        var h = HUDState()
        h.altitudeM = sim.z
        h.speed = sim.speed
        h.vertical = sim.vz
        h.mach = m.density > 1e-6 ? sim.mach : 0
        h.gravity = m.gravity
        h.accelG = sim.accelG
        h.pressure = m.pressure
        h.temperature = m.temperature
        h.density = m.density
        h.soundSpeed = m.soundSpeed
        h.warp = sim.warp
        h.integrity = sim.integrity
        h.heat = sim.heatFlux
        h.wind = sqrt(sim.windX * sim.windX + sim.windY * sim.windY)
        h.zone = sim.zone
        h.quasi = sim.quasiSteady
        h.junoAudio = audio.junoVolume > 0.05
        h.simTime = sim.simTime
        h.radiusFraction = sim.radiusFraction
        h.shake = scene?.shake ?? 0
        hud = h
    }

    // MARK: - الصوت

    private func updateAudio() {
        let m = sim.medium
        let p = audio.params
        let hasMedium = m.density > 1e-6
        // الصوت يحتاج وسط: الهدير من الضغط الديناميكي ½ρv²
        let q = sim.dynamicPressure
        let loud = hasMedium ? Float(min(1, log10(1 + q) / 5.5)) : 0
        p.windAmp = loud * 0.55
        // كلما زادت السرعة نسبةً لسرعة الصوت صار الصوت أحدّ، وكلما زاد الضغط صار أكتم
        let bright = Float(min(0.5, 0.02 + 0.12 * min(sim.mach, 3)))
        p.windBright = bright
        let pBar = m.pressure / 1e5
        p.muffle = Float(max(0.03, min(1, 1.2 - 0.18 * log10(max(pBar, 1e-6) + 1) * 2)))
        // هدير منخفض في الأعماق
        let deep = max(0, min(1, (-sim.z - 100_000) / 2_000_000))
        p.rumbleAmp = Float(deep) * 0.35 + (hasMedium ? loud * 0.05 : 0)
        p.rumbleFreq = Float(28 + 30 * (1 - deep))
        // بيانات جونو الراديوية: فقط فوق الغلاف الجوي
        let jv = Float(max(0, min(1, (sim.z - 200_000) / 150_000)))
        audio.junoVolume = jv * 0.7
    }

    private func machCross(slowing: Bool) {
        let m = sim.medium
        let amp = Float(min(1, 0.3 + log10(1 + sim.dynamicPressure) / 8))
        audio.sonicBoom(amp: amp)
        haptics.sonicBoom()
        scene?.addImpact(1.2)
        if !shownMach {
            shownMach = true
            let c = Int(m.soundSpeed.rounded())
            show(slowing ? "رجعت تحت سرعة الصوت" : "اخترقت حاجز الصوت",
                 Content.machFact + " سرعة الصوت عندك الحين: \(c) م/ث.")
        }
    }

    private func lightning(dist: Double, energy: Float, close: Bool) {
        let c = sim.medium.soundSpeed
        let simDelay = dist / max(c, 1)
        let realDelay = simDelay / max(sim.warp, 1)
        let near = Float(min(1, 3_000 / dist))
        haptics.lightning(strength: 0.3 + 0.7 * near)
        scene?.addImpact(0.3 + 1.2 * near)
        let hasMedium = sim.medium.density > 1e-6
        if hasMedium {
            let amp = min(1, energy * (0.25 + 1.2 * near))
            let bright = 0.02 + 0.3 * near
            let len = 2.5 + dist / 12_000
            audio.thunder(delay: realDelay, amp: amp, bright: bright, length: len)
            DispatchQueue.main.asyncAfter(deadline: .now() + realDelay) { [weak self] in
                self?.haptics.thunder(strength: 0.2 + 0.8 * near, duration: min(2.5, len * 0.5))
                self?.scene?.addImpact(0.2 + 0.8 * near)
            }
            let km = dist / 1000
            thunderNote = String(format: "⚡︎ على بعد %.1f كم ← الرعد بعد %.1f ث (سرعة الصوت %ld م/ث)", km, simDelay, Int(c))
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.thunderNote = nil }
        }
        if close {
            sim.damage(Double(6 + 14 * energy))
            haptics.hit()
        }
        if !shownLightning && sim.z < 0 {
            shownLightning = true
            show("برق المشتري", Content.lightningFact)
        }
    }

    private func checkFacts() {
        if sim.zone != shownZone {
            shownZone = sim.zone
            let z = Content.zones[min(sim.zone, Content.zones.count - 1)]
            show(z.title, z.fact)
        }
        let depthKm = -sim.z / 1000
        for (i, e) in Content.events.enumerated() where !shownEvents.contains(i) && depthKm >= e.depthKm {
            shownEvents.insert(i)
            show(e.title, e.fact)
        }
    }

    private func show(_ title: String, _ text: String) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { fact = FactCard(title: title, text: text) }
        factTimer = 10
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    private func finish() {
        guard phase == .playing else { return }
        link?.invalidate(); link = nil
        publishHUD()
        audio.stop()
        let depth = -sim.z / 1000
        if sim.won {
            endTitle = "وصلت لقلب المشتري 🏆"
        } else {
            endTitle = "انهارت البدلة 💥"
        }
        endLines = [
            depth >= 0 ? "العمق: \(Format.km(depth * 1000))" : "الارتفاع: \(Format.km(-depth * 1000))",
            "زمن السقوط الحقيقي (فيزيائيًا): \(Format.duration(sim.simTime))",
            "زمن اللعب: \(Format.duration(sim.realTime))",
            "أقصى ماخ: \(String(format: "%.1f", sim.maxMach))",
            "أقصى تسارع: \(String(format: "%.0f", sim.maxG)) g",
            "أقصى تسخين: \(Format.heat(sim.maxHeat))",
            "أعلى ضغط: \(Format.pressure(sim.maxPressure))",
            "أعلى حرارة: \(Format.temperature(sim.maxTemperature))",
            "سلامة البدلة: \(Int(sim.integrity))%"
        ]
        let best = UserDefaults.standard.double(forKey: "best_depth_jupiter")
        if depth > best { UserDefaults.standard.set(depth, forKey: "best_depth_jupiter") }
        phase = .ended
    }
}

enum Format {
    static func num(_ v: Double, _ digits: Int = 0) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = digits
        f.minimumFractionDigits = digits
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }
    static func km(_ m: Double) -> String {
        abs(m) < 10_000 ? "\(num(m / 1000, 2)) كم" : "\(num(m / 1000)) كم"
    }
    static func pressure(_ pa: Double) -> String {
        let bar = pa / 1e5
        if bar < 1e-6 { return String(format: "%.1e بار", bar) }
        if bar < 0.01 { return String(format: "%.4f بار", bar) }
        if bar < 100 { return "\(num(bar, 2)) بار" }
        if bar < 1e6 { return "\(num(bar)) بار" }
        return "\(num(bar / 1e6, 1)) مليون بار"
    }
    static func temperature(_ k: Double) -> String { "\(num(k)) K (\(num(k - 273.15))°م)" }
    static func heat(_ w: Double) -> String {
        w >= 1e6 ? "\(num(w / 1e6, 1)) MW/m²" : "\(num(w / 1e3, 1)) kW/m²"
    }
    static func warp(_ w: Double) -> String {
        if w < 10 { return "×\(num(w, 1))" }
        return "×\(num(w))"
    }
    static func duration(_ s: Double) -> String {
        if s < 120 { return "\(num(s)) ث" }
        if s < 7200 { return "\(num(s / 60, 1)) دقيقة" }
        if s < 172_800 { return "\(num(s / 3600, 1)) ساعة" }
        if s < 3.15e7 * 2 { return "\(num(s / 86400, 1)) يوم" }
        return "\(num(s / 3.15576e7, 1)) سنة"
    }
}
