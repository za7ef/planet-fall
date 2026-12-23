import AVFoundation

/// متغيرات التركيب الصوتي. الكتابة من الخيط الرئيسي والقراءة من خيط الصوت (قيم Float بسيطة).
final class SynthParams {
    var windAmp: Float = 0
    var windBright: Float = 0.05      // معامل مرشح تمرير منخفض (0…1)
    var rumbleAmp: Float = 0
    var rumbleFreq: Float = 35
    var muffle: Float = 1             // 1 = واضح، يقل مع الضغط
    var master: Float = 0.9
    // داخل البدلة (يُسمع دائمًا لأن الهواء داخل الخوذة وسط): تنفّس وطنين خفيف
    var breathAmp: Float = 0.10
    var breathRate: Float = 0.22      // دورة/ثانية
    var humAmp: Float = 0.012
    // موسيقى خلفية إجرائية (فنية): تتصاعد في اللحظات المهمة فقط
    var scoreAmp: Float = 0
    // ضربة صوتية
    var boomTrigger: Int = 0
    var boomAmp: Float = 0
    // الرعد: 6 خانات
    let slots = 6
    var thunderDelay: UnsafeMutablePointer<Int>       // عيّنات متبقية قبل الوصول
    var thunderAmp: UnsafeMutablePointer<Float>
    var thunderBright: UnsafeMutablePointer<Float>
    var thunderLen: UnsafeMutablePointer<Int>
    var thunderArmed: UnsafeMutablePointer<Int>       // 1 = بانتظار
    init() {
        thunderDelay = .allocate(capacity: 6); thunderDelay.initialize(repeating: 0, count: 6)
        thunderAmp = .allocate(capacity: 6); thunderAmp.initialize(repeating: 0, count: 6)
        thunderBright = .allocate(capacity: 6); thunderBright.initialize(repeating: 0, count: 6)
        thunderLen = .allocate(capacity: 6); thunderLen.initialize(repeating: 0, count: 6)
        thunderArmed = .allocate(capacity: 6); thunderArmed.initialize(repeating: 0, count: 6)
    }
}

final class AudioEngine {
    let engine = AVAudioEngine()
    let params = SynthParams()
    private var source: AVAudioSourceNode?
    private let junoPlayer = AVAudioPlayerNode()
    private var junoBuffer: AVAudioPCMBuffer?
    private(set) var junoPlaying = false
    private var sampleRate: Double = 44100
    var thunderCallback: ((Int) -> Void)?

    init() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        sampleRate = session.sampleRate > 0 ? session.sampleRate : 44100
        build()
    }

    private func build() {
        let p = params
        let sr = Float(sampleRate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }

        // حالة DSP داخل الإغلاق
        var seed: UInt32 = 0x9E3779B9
        var lp1: Float = 0, lp2: Float = 0, lp3: Float = 0
        var gustPhase: Float = 0
        var rumPhase: Float = 0, rumLP: Float = 0
        var boomT: Int = -1, lastBoom = 0, boomLP: Float = 0, boomA: Float = 0
        var thT = [Int](repeating: -1, count: 6)
        var thLP = [Float](repeating: 0, count: 6)
        var thMod = [Float](repeating: 0, count: 6)
        var thA = [Float](repeating: 0, count: 6)
        var thB = [Float](repeating: 0, count: 6)
        var thL = [Int](repeating: 0, count: 6)
        var outLP: Float = 0
        var brPhase: Float = 0, brLP1: Float = 0, brLP2: Float = 0
        var humPhase: Float = 0
        var scLvl: Float = 0
        var scPh = [Float](repeating: 0, count: 5)
        var scLP: Float = 0
        let scRatios: [Float] = [1, 1.5, 2, 2.52, 3]
        var scT: Float = 0
        var sampleCounter = 0

        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let n = Int(frameCount)
            if p.boomTrigger != lastBoom { lastBoom = p.boomTrigger; boomT = 0; boomA = p.boomAmp }
            for i in 0..<6 where p.thunderArmed[i] == 1 {
                // تقدّم العدّاد
                p.thunderDelay[i] -= n
                if p.thunderDelay[i] <= 0 {
                    p.thunderArmed[i] = 0
                    thT[i] = 0; thA[i] = p.thunderAmp[i]; thB[i] = p.thunderBright[i]; thL[i] = p.thunderLen[i]
                }
            }
            let wa = p.windAmp, wb = p.windBright, ra = p.rumbleAmp
            let rf = p.rumbleFreq, mu = max(0.02, min(1, p.muffle)), master = p.master
            for f in 0..<n {
                seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
                let noise = Float(Int32(bitPattern: seed)) / Float(Int32.max)
                // رياح: ضجيج مرشّح مع هبّات
                gustPhase += 0.35 / sr
                if gustPhase > 1 { gustPhase -= 1 }
                let gust = 0.75 + 0.25 * sinf(gustPhase * 6.2831853) + 0.1 * sinf(gustPhase * 23.1)
                lp1 += wb * (noise - lp1)
                lp2 += wb * (lp1 - lp2)
                lp3 += (wb * 0.08) * (lp2 - lp3)
                var s = (lp2 - lp3) * 3.0 * wa * gust
                // هدير منخفض
                rumPhase += rf / sr
                if rumPhase > 1 { rumPhase -= 1 }
                rumLP += 0.004 * (noise - rumLP)
                s += ra * (0.5 * sinf(rumPhase * 6.2831853) + 6.0 * rumLP)
                // ضربة صوتية: موجة N ثم ذيل
                if boomT >= 0 {
                    let t = Float(boomT) / sr
                    let T: Float = 0.11
                    var b: Float = 0
                    if t < T { b = 1.0 - 2.0 * t / T } else if t < T + 0.004 { b = 1.0 }
                    boomLP += 0.02 * (noise - boomLP)
                    b += boomLP * 8.0 * expf(-t * 1.6)
                    s += b * boomA * expf(-t * 0.9)
                    boomT += 1
                    if t > 3.5 { boomT = -1 }
                }
                // رعد
                for k in 0..<6 where thT[k] >= 0 {
                    let t = Float(thT[k]) / sr
                    let len = Float(max(thL[k], 1)) / sr
                    thLP[k] += thB[k] * (noise - thLP[k])
                    thMod[k] += 0.0006 * (noise - thMod[k])
                    let crack: Float = t < 0.06 ? noise * (1 - t / 0.06) * thB[k] * 6 : 0
                    let env = (t < 0.05 ? t / 0.05 : expf(-(t - 0.05) / (len * 0.35))) * (0.6 + 6.0 * abs(thMod[k]))
                    s += (thLP[k] * 5.0 * env + crack) * thA[k]
                    thT[k] += 1
                    if t > len { thT[k] = -1 }
                }
                // كتم مع الضغط
                outLP += mu * (s - outLP)
                // داخل الخوذة: تنفّس (ضجيج مرشّح بغلاف شهيق/زفير)
                brPhase += p.breathRate / sr
                if brPhase > 1 { brPhase -= 1 }
                let ph = brPhase
                let env: Float = ph < 0.38 ? powf(sinf(ph / 0.38 * 3.14159), 2) * 0.7
                    : (ph < 0.8 ? powf(sinf((ph - 0.38) / 0.42 * 3.14159), 2) : 0)
                brLP1 += 0.25 * (noise - brLP1)
                brLP2 += 0.03 * (brLP1 - brLP2)
                let breath = (brLP1 - brLP2) * env * p.breathAmp * 2.5
                humPhase += 58 / sr
                if humPhase > 1 { humPhase -= 1 }
                let hum = sinf(humPhase * 6.2831853) * p.humAmp
                // الموسيقى: وسادة من خمس نغمات بطيئة التذبذب
                scLvl += (p.scoreAmp - scLvl) * 0.00003
                var sc: Float = 0
                if scLvl > 0.001 {
                    scT += 1 / sr
                    for k in 0..<5 {
                        let fq = 55 * scRatios[k] * (1 + 0.003 * sinf(scT * (0.13 + Float(k) * 0.07)))
                        scPh[k] += fq / sr
                        if scPh[k] > 1 { scPh[k] -= 1 }
                        let amp = 0.5 + 0.5 * sinf(scT * (0.05 + Float(k) * 0.031) + Float(k))
                        sc += sinf(scPh[k] * 6.2831853) * amp * (k == 0 ? 0.5 : 0.25)
                    }
                    scLP += 0.02 * (sc - scLP)
                    sc = scLP * scLvl * 0.25
                }
                var o = outLP * master + (breath + hum + sc) * master
                o = tanhf(o)
                for b in 0..<abl.count {
                    let ptr = abl[b].mData!.assumingMemoryBound(to: Float.self)
                    ptr[f] = o
                }
                sampleCounter += 1
            }
            return noErr
        }
        source = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)

        engine.attach(junoPlayer)
        if let url = Bundle.main.url(forResource: "juno_waves_aurora", withExtension: "m4a"),
           let file = try? AVAudioFile(forReading: url),
           let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) {
            try? file.read(into: buf)
            junoBuffer = buf
            engine.connect(junoPlayer, to: engine.mainMixerNode, format: file.processingFormat)
        }
        junoPlayer.volume = 0
    }

    func start() {
        if !engine.isRunning { try? engine.start() }
        if let b = junoBuffer, !junoPlaying {
            junoPlayer.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
            junoPlayer.play()
            junoPlaying = true
        }
    }

    func stop() {
        junoPlayer.stop()
        junoPlaying = false
        engine.pause()
        params.windAmp = 0; params.rumbleAmp = 0
    }

    var junoVolume: Float {
        get { junoPlayer.volume }
        set { junoPlayer.volume = newValue }
    }

    func sonicBoom(amp: Float) {
        params.boomAmp = amp
        params.boomTrigger &+= 1
    }

    /// جدولة رعد يصل بعد delay ثانية حقيقية.
    func thunder(delay: Double, amp: Float, bright: Float, length: Double) {
        for i in 0..<params.slots where params.thunderArmed[i] == 0 {
            params.thunderDelay[i] = Int(delay * sampleRate)
            params.thunderAmp[i] = amp
            params.thunderBright[i] = bright
            params.thunderLen[i] = Int(length * sampleRate)
            params.thunderArmed[i] = 1
            return
        }
    }
}
