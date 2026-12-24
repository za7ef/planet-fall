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
    var maxG = 0.0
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
    /// الغيوم الحجمية (يمكن إطفاؤها إن ثقلت على الجهاز)
    @Published var volumetric = UserDefaults.standard.object(forKey: "volumetric") as? Bool ?? true {
        didSet { scene?.setVolumetric(volumetric); UserDefaults.standard.set(volumetric, forKey: "volumetric") }
    }
    @Published var pose: Double = 0 { didSet { sim.pose = pose } }
    @Published var firstPerson = true { didSet { scene?.firstPerson = firstPerson } }
    /// حالة المقدمة السينمائية
    @Published var introActive = false
    @Published var letterbox: Double = 0
    @Published var titleAlpha: Double = 0
    @Published var introCaption: String?
    private var introT = 0.0
    let introLength = 54.0
    private var scoreLevel: Float = 0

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
        s.setVolumetric(volumetric)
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
        if demo { sim.zoneSeconds = 6; scene?.lightningBoost = 6 }
        demoT = 0
        introT = 0
        introActive = true
        letterbox = 1
        titleAlpha = 0
        introCaption = nil
        scoreLevel = 0
        sim.onMachCross = { [weak self] slowing in self?.machCross(slowing: slowing) }
        shownZone = -1; shownEvents = []; shownLightning = false; shownSprite = false; shownMach = false
        fact = nil
        phase = .playing
        audio.start()
        scene?.resetCamera(heading: sim.heading)
        firstPerson = false
        lastTS = 0
        link?.invalidate()
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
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

    func swell(_ a: Float) { scoreLevel = max(scoreLevel, a) }

    func skipIntro() { if introActive { introT = max(introT, introLength - 4) } }

    private func smooth(_ a: Double, _ b: Double, _ t: Double) -> Double {
        let x = max(0, min(1, (t - a) / (b - a)))
        return x * x * (3 - 2 * x)
    }

    /// المقدمة: بطاقة العنوان، ثم اقتراب من بعيد يُظهر الكوكب كاملًا، ثم لقطة مدارية، ثم منظور الخوذة.
    private func runIntro(dt: Double) {
        guard let s = scene else { return }
        let prevT = introT
        introT += dt
        let t = introT
        // الارتفاع: من 600 ألف كم إلى 1000 كم بتدرّج لوغاريتمي (اقتراب مُسرَّع، ليس سقوطًا فيزيائيًا)
        let a0 = log(6.0e8), a1 = log(1.0e6)
        let k = smooth(6, introLength - 4, t)
        let alt = exp(a0 + (a1 - a0) * k)
        sim.z = alt
        sim.vz = 0; sim.vx = 0; sim.vy = 0
        sim.medium = sim.model.medium(at: min(alt, 1.0e6))
        sim.warp = 0
        titleAlpha = t < 1.5 ? smooth(0.3, 1.5, t) : 1 - smooth(5, 7, t)
        letterbox = 1 - smooth(introLength - 10, introLength - 3, t)
        if t > 1 && prevT <= 1 { swell(0.5) }
        if t > 9 && prevT <= 9 { swell(0.8) }

        if t < 26 {
            // لقطة 1: الكوكب كاملًا، دفع بطيء نحو الأسفل
            if firstPerson { firstPerson = false }
            if !s.hideBody { s.hideBody = true }
            s.camPitch = Float(-1.5 + 0.22 * smooth(6, 26, t))
            s.camYaw = Float(.pi + 0.15 * sin(t * 0.05))
            s.camDist = Float(10 - 3 * smooth(6, 26, t))
            s.fovOverride = Float(28 + 10 * smooth(6, 26, t))
            introCaption = t > 9 && t < 20 ? "صمت تام. لا هواء هنا، فلا صوت يصل إليك." : nil
        } else if t < 42 {
            // لقطة 2: دوران بطيء حول البدلة والكوكب خلفها
            if firstPerson { firstPerson = false }
            if s.hideBody { s.hideBody = false }
            s.camYaw += Float(dt) * 0.10
            s.camPitch = Float(-0.75 - 0.2 * sin((t - 26) * 0.2))
            s.camDist = Float(4.5 - 1.0 * smooth(26, 42, t))
            s.fovOverride = 48
            introCaption = t > 29 && t < 38 ? "المشتري: أكبر من الأرض بـ1,300 مرة حجمًا. وتحتك البقعة الحمراء العظيمة." : nil
        } else {
            // لقطة 3: داخل الخوذة
            if !firstPerson { firstPerson = true; s.rackFocus() }
            s.fovOverride = nil
            s.camPitch = Float(-1.35 + 0.2 * smooth(42, introLength, t))
            introCaption = t > 45 && t < introLength - 1 ? "ارتفاعك 1,000 كم. جاذبية المشتري سرّعتك إلى قرابة 56 كم/ث… والغلاف الجوي قريب." : nil
        }
        s.update(sim: sim, dt: dt)
        updateAudio()
        if t >= introLength {
            introActive = false
            introCaption = nil
            letterbox = 0
            s.fovOverride = nil
            sim = Simulation()
            sim.pose = pose
            if demo { sim.zoneSeconds = 6 }
            // سرعة حقيقية: سقوط حر من السكون على بعد 600 ألف كم (من مركز الكوكب ≈ 670 ألف كم) حتى 1000 كم
            let gm = sim.model.G * sim.model.mass
            let r0 = sim.model.localRadius + 6.0e8, r1 = sim.model.localRadius + 1.0e6
            sim.vz = -sqrt(2 * gm * (1 / r1 - 1 / r0))
            sim.onMachCross = { [weak self] slowing in self?.machCross(slowing: slowing) }
        }
    }

    func setTurn(_ v: Double) { sim.turnInput = v }
    func setTrack(_ v: Double) { sim.trackInput = v }
    func resetCamera() { scene?.resetCamera(heading: sim.heading) }

    @objc private func tick(_ l: CADisplayLink) {
        let now = l.timestamp
        let dt = lastTS == 0 ? 1.0 / 60.0 : min(0.05, now - lastTS)
        lastTS = now
        // دورة الموسيقى الخلفية: تتلاشى ببطء بعد كل تصاعد
        scoreLevel *= Float(exp(-dt / 14))
        audio.params.scoreAmp = scoreLevel
        audio.params.breathRate = 0.22 + 0.25 * min(1, (scene?.shake ?? 0))
        if introActive {
            runIntro(dt: dt)
            hudTimer -= dt
            if hudTimer <= 0 { hudTimer = 1.0 / 12.0; publishHUD() }
            return
        }
        if demo, let s = scene {
            demoT += dt
            // حركة كاميرا مبرمجة: دوران بطيء وتغيّر في الميل والوضعية
            s.camYaw += Float(dt) * 0.12
            s.camPitch = -0.9 - 0.4 * Float(sin(demoT * 0.25))
            sim.pose = 0.3 + 0.3 * sin(demoT * 0.2)
            let fp = !(demoT > 24 && demoT < 32)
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
        h.maxG = sim.maxG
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
            swell(0.6)
            show("برق المشتري", Content.lightningFact)
        }
    }

    private func checkFacts() {
        if sim.zone != shownZone {
            shownZone = sim.zone
            let sw: [Float] = [0.3, 0.7, 0.45, 0.55, 0.75, 0.5, 0.6, 0.6, 0.95]
            swell(sw[min(sim.zone, sw.count - 1)])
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
