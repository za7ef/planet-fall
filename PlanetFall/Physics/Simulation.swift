import Foundation

/// محاكاة السقوط بوحدات SI.
/// m·dv/dt = (m − ρV)·g·(−ẑ) − ½·ρ·CdA·|v−w|·(v−w) + قوة انزلاق أفقية من وضعية الجسم.
final class Simulation {
    let model = JupiterModel.shared

    // البدلة (خيال علمي معلن): ثقل أوزميوم حتى لا تطفو في الداخل الكثيف.
    let mass = 2000.0          // kg
    let volume = 0.09          // m³  → كثافة ≈ 22,000 kg/m³
    let cdaBelly = 1.0         // m²  بطن للأسفل
    let cdaHeadDown = 0.35     // m²  رأس للأسفل
    let noseRadius = 0.5       // m   لتقدير التسخين

    // الحالة
    var z = 1_000_000.0        // m فوق مستوى 1 bar
    var vz = 0.0               // m/s (موجب = للأعلى)
    var x = -4_000_000.0       // m شرق مركز البقعة
    var y = 0.0                // m شمال مركز البقعة
    var vx = 0.0
    var vy = 0.0

    // التحكم (يُضبط من الواجهة)
    var pose = 0.0             // 0 بطن … 1 رأس للأسفل
    var heading = 0.0          // rad (0 = شرق)
    var turnInput = 0.0        // −1 … 1
    var trackInput = 0.0       // 0 … 1 (انزلاق للأمام)

    // الزمن
    var warp = 1.0
    var invulnerable = true    // البدلة لا تنهار (طلب المستخدم)؛ الحرارة للعرض فقط
    var zoneSeconds = 60.0
    /// يسمح بالتصوير البطيء أثناء الدخول فائق السرعة (يظهر المعامل الحقيقي في الشاشة)
    var minWarp = 1.0          // بلا تصوير بطيء: الهدوء يأتي من الحجم الحقيقي
    /// الطبقات العليا أبطأ إيقاعًا ليأخذ اللاعب وقته في المنظر
    let zoneWeights: [Double] = [1.2, 1.6, 1.1, 1.0, 0.8, 0.7, 0.7, 0.7, 0.7]     // وضع العرض التجريبي يقلّلها
    var simTime = 0.0
    var realTime = 0.0

    // مخرجات
    var medium: Medium
    var integrity = 100.0
    var heatFlux = 0.0         // W/m²
    var dynamicPressure = 0.0  // Pa
    var mach = 0.0
    var accelG = 0.0           // تسارع غير الجاذبية بوحدة g الأرض
    var windX = 0.0, windY = 0.0
    var maxMach = 0.0, maxG = 0.0, maxHeat = 0.0, maxPressure = 0.0, maxTemperature = 0.0
    var quasiSteady = false
    var finished = false
    var won = false

    /// حدود المناطق (ارتفاع z بالمتر). آخر قيمة = نهاية اللعبة (2% من نصف القطر عن المركز).
    let bounds: [Double] = [320_000, 50_000, -5_000, -35_000, -150_000, -1_000_000, -12_000_000, -35_000_000, -69_384_000]
    var zone = 0

    var onMachCross: ((Bool) -> Void)?   // true = تباطؤ تحت سرعة الصوت

    init() {
        medium = model.medium(at: z)
    }

    let startZ = 1_000_000.0
    var cda: Double { cdaBelly + (cdaHeadDown - cdaBelly) * pose }
    var speed: Double { sqrt(vx * vx + vy * vy + vz * vz) }
    var depthBelowOneBar: Double { -z }
    var radiusFraction: Double { model.radius(at: z) / model.localRadius }

    func zoneIndex(for z: Double) -> Int {
        var i = 0
        while i < bounds.count - 1 && z < bounds[i] { i += 1 }
        return i
    }

    func step(realDt: Double) {
        if finished { return }
        let dt = min(realDt, 1.0 / 20.0)
        realTime += dt
        heading += turnInput * 1.4 * dt

        // تسريع الزمن: كل منطقة تأخذ تقريبًا 45 ثانية حقيقية
        zone = zoneIndex(for: z)
        let top = min(zone == 0 ? 1_000_000.0 : bounds[zone - 1], startZ)
        let thickness = top - bounds[zone]
        let target = max(minWarp, min(2.0e6, thickness / (max(abs(vz), 1.0) * zoneSeconds * zoneWeights[min(zone, zoneWeights.count - 1)])))
        warp = exp(log(warp) + (log(target) - log(warp)) * min(1.0, dt * 1.5))
        let ds = dt * warp
        simTime += ds

        // تكامل
        var m = model.medium(at: z)
        let rhoEff = max(m.density, 1e-30)
        let netW = (mass - m.density * volume) * m.gravity
        let vt = sqrt(max(netW, 0) * 2.0 / (rhoEff * cda))
        let tau = mass / max(rhoEff * cda * max(speed, vt, 1e-3), 1e-30)
        let maxSub = 3000
        let needed = Int((ds / (0.2 * tau)).rounded(.up))
        let prevMach = mach
        var peakA = 0.0

        // وضع السرعة الحدية فقط إذا كانت السرعة قريبة من الحدية؛ الدخول فائق السرعة يُكامَل خطوة بخطوة دائمًا
        if needed > maxSub && speed < 1.3 * vt {
            // سرعة حدية (تسريع عالٍ): الحركة تتبع السرعة الحدية محليًا
            quasiSteady = true
            let n = 50
            let h = ds / Double(n)
            for _ in 0..<n {
                m = model.medium(at: z)
                let nw = (mass - m.density * volume) * m.gravity
                let v = sqrt(max(nw, 0) * 2.0 / (max(m.density, 1e-30) * cda))
                let w = model.wind(x: x, y: y, z: z)
                let glide = trackInput * 0.35 * v
                vz = -v
                vx = w.0 + glide * cos(heading)
                vy = w.1 + glide * sin(heading)
                z += vz * h; x += vx * h; y += vy * h
                if z <= bounds[bounds.count - 1] { break }
            }
            peakA = m.gravity
        } else {
            quasiSteady = false
            let n = max(1, min(needed, maxSub))
            let h = ds / Double(n)
            for _ in 0..<n {
                m = model.medium(at: z)
                let w = model.wind(x: x, y: y, z: z)
                let rx = vx - w.0, ry = vy - w.1, rz = vz
                let rel = sqrt(rx * rx + ry * ry + rz * rz)
                let k = 0.5 * m.density * cda * rel / mass
                var ax = -k * rx, ay = -k * ry
                var az = -k * rz - (mass - m.density * volume) * m.gravity / mass
                // انزلاق (tracking): رفع أفقي جزء من السحب العمودي
                let lift = trackInput * 0.35 * 0.5 * m.density * cda * rz * rz / mass
                ax += lift * cos(heading); ay += lift * sin(heading)
                let aero = sqrt(ax * ax + ay * ay + (az + m.gravity) * (az + m.gravity))
                peakA = max(peakA, aero)
                vx += ax * h; vy += ay * h; vz += az * h
                x += vx * h; y += vy * h; z += vz * h
                if z <= bounds[bounds.count - 1] { break }
            }
        }

        medium = model.medium(at: z)
        let w = model.wind(x: x, y: y, z: z)
        windX = w.0; windY = w.1
        let rx = vx - w.0, ry = vy - w.1
        let rel2 = rx * rx + ry * ry + vz * vz
        dynamicPressure = 0.5 * medium.density * rel2
        mach = sqrt(rel2) / medium.soundSpeed
        accelG = peakA / 9.80665
        // تسخين Sutton–Graves (تقريب)
        heatFlux = 1.9e-4 * sqrt(medium.density / noseRadius) * pow(sqrt(rel2), 3)
        // الضرر حسب زمن المحاكاة، بحد أقصى ~6% لكل ثانية لعب حتى لا يقفز مع تسريع الزمن
        if !invulnerable {
            integrity -= min(max(0, heatFlux - 1.0e6) / 1.0e6 * 0.4 * ds, 6.0 * dt)
        }

        maxMach = max(maxMach, medium.density > 1e-6 ? mach : 0)
        maxG = max(maxG, accelG)
        maxHeat = max(maxHeat, heatFlux)
        maxPressure = max(maxPressure, medium.pressure)
        maxTemperature = max(maxTemperature, medium.temperature)

        if medium.density > 1e-6 {
            if prevMach >= 1 && mach < 1 { onMachCross?(true) }
            if prevMach < 1 && mach >= 1 && prevMach > 0 { onMachCross?(false) }
        }

        zone = zoneIndex(for: z)
        if z <= bounds[bounds.count - 1] {
            finished = true; won = true
        } else if integrity <= 0 {
            integrity = 0
            finished = true; won = false
        }
    }

    func damage(_ amount: Double) {
        if invulnerable { return }
        integrity = max(0, integrity - amount)
        if integrity <= 0 && !finished { finished = true; won = false }
    }
}
