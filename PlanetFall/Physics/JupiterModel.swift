import Foundation

/// حالة الوسط المحيط عند ارتفاع معيّن (وحدات SI).
struct Medium {
    var pressure: Double      // Pa
    var temperature: Double   // K
    var density: Double       // kg/m³
    var gravity: Double       // m/s²
    var soundSpeed: Double    // m/s
}

/// نموذج المشتري عند البقعة الحمراء العظيمة.
/// المرجع الوحيد للثوابت: research/jupiter.md
/// - الغلاف الجوي: توازن هيدروستاتيكي لغاز مثالي (H₂/He، μ = 2.22 g/mol) مع منحنى حرارة مأخوذ من غاليليو وجونو.
/// - الداخل: بوليتروب n = 1 (ρ = ρc·sin x / x) مع نظرية القشرة للجاذبية.
/// - يُمزج النموذجان بين عمق 700 و 1500 كم.
final class JupiterModel {
    static let shared = JupiterModel()

    // ثوابت (NASA NSSDCA Jupiter Fact Sheet)
    let G = 6.674e-11
    let mass = 1.89813e27
    let meanRadius = 69_911_000.0
    /// نصف القطر المحلي عند خط عرض البقعة الحمراء (~22° جنوبًا) عند مستوى 1 bar.
    let localRadius = 70_800_000.0
    /// الجاذبية الفعّالة عند البقعة الحمراء (تشمل الطرد المركزي).
    let surfaceGravity = 23.7
    let molarMass = 2.22e-3
    let gasConstant = 8.314462618
    let gamma = 1.4

    let rhoCenter: Double
    let polytropeK: Double
    let polytropeSurfaceG: Double

    // جدول الضغط
    let zTop = 1_000_000.0
    let zBottom = -1_500_000.0
    let tableStep = 100.0
    private var lnP: [Double] = []

    /// منحنى الحرارة: (الارتفاع بالكيلومتر فوق مستوى 1 bar، الحرارة بالكلفن)
    let temperatureTable: [(Double, Double)] = [
        (1000, 1500), (800, 1600), (500, 900), (320, 250), (200, 170), (120, 160),
        (50, 112), (20, 125), (0, 165), (-20, 205), (-60, 280), (-132, 425),
        (-1000, 2050), (-12000, 7000), (-35000, 14000), (-70800, 20000)
    ]

    init() {
        rhoCenter = Double.pi * mass / (4.0 * meanRadius * meanRadius * meanRadius)
        polytropeK = 2.0 * G * meanRadius * meanRadius / Double.pi
        polytropeSurfaceG = G * mass / (meanRadius * meanRadius)
        buildPressureTable()
    }

    func temperature(_ z: Double) -> Double {
        let zk = z / 1000.0
        let t = temperatureTable
        if zk >= t[0].0 { return t[0].1 }
        for i in 0..<(t.count - 1) {
            let a = t[i], b = t[i + 1]
            if zk >= b.0 {
                let f = (zk - a.0) / (b.0 - a.0)
                return a.1 + (b.1 - a.1) * f
            }
        }
        return t[t.count - 1].1
    }

    private func gasGravity(_ z: Double) -> Double {
        let r = localRadius / (localRadius + z)
        return surfaceGravity * r * r
    }

    private func buildPressureTable() {
        let n = Int((zTop - zBottom) / tableStep) + 1
        var a = [Double](repeating: 0, count: n)
        let i0 = Int(zTop / tableStep)
        a[i0] = log(1.0e5)
        var i = i0
        while i > 0 {
            let z = zTop - Double(i) * tableStep
            a[i - 1] = a[i] - molarMass * gasGravity(z) / (gasConstant * temperature(z)) * tableStep
            i -= 1
        }
        i = i0
        while i < n - 1 {
            let z = zTop - Double(i) * tableStep
            a[i + 1] = a[i] + molarMass * gasGravity(z) / (gasConstant * temperature(z)) * tableStep
            i += 1
        }
        lnP = a
    }

    private func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    /// نصف القطر الحقيقي (م) من الارتفاع z فوق مستوى 1 bar.
    func radius(at z: Double) -> Double { localRadius + z }

    func medium(at z: Double) -> Medium {
        let zc = min(zTop, max(zBottom, z))
        let fi = (zTop - zc) / tableStep
        let i = min(lnP.count - 2, max(0, Int(fi)))
        let f = fi - Double(i)
        let lp = lnP[i] + (lnP[i + 1] - lnP[i]) * f
        let t = temperature(z)
        let pGas = exp(lp)
        let rhoGas = pGas * molarMass / (gasConstant * t)
        let cGas = sqrt(gamma * gasConstant * t / molarMass)
        let gGas = gasGravity(max(z, -localRadius * 0.5))

        let depth = -z
        let w = smoothstep(700_000, 1_500_000, depth)
        if w <= 0 {
            return Medium(pressure: pGas, temperature: t, density: rhoGas, gravity: gGas, soundSpeed: cGas)
        }
        // بوليتروب n = 1
        let r = max(1.0, meanRadius * (localRadius + z) / localRadius)
        let x = max(1e-6, Double.pi * r / meanRadius)
        let rhoP = rhoCenter * sin(x) / x
        let pP = max(1.0, polytropeK * rhoP * rhoP)
        let mEnc = 4.0 * rhoCenter * pow(meanRadius, 3) / (Double.pi * Double.pi) * (sin(x) - x * cos(x))
        let gP = G * mEnc / (r * r) * (surfaceGravity / polytropeSurfaceG)
        let cP = sqrt(2.0 * polytropeK * rhoP)

        let p = exp((1 - w) * log(pGas) + w * log(pP))
        return Medium(pressure: p,
                      temperature: t,
                      density: (1 - w) * rhoGas + w * rhoP,
                      gravity: (1 - w) * gGas + w * gP,
                      soundSpeed: (1 - w) * cGas + w * cP)
    }

    /// رياح البقعة الحمراء: إعصار مضاد يدور عكس عقارب الساعة (نصف الكرة الجنوبي).
    /// x شرقًا، y شمالًا (م) من مركز البقعة. تقل مع الارتفاع فوق الغيوم، وتتلاشى تحت ~350 كم (جونو).
    func wind(x: Double, y: Double, z: Double) -> (Double, Double) {
        let a = 7_000_000.0, b = 5_500_000.0
        let s = sqrt((x / a) * (x / a) + (y / b) * (y / b))
        let vMax = 170.0
        let prof: Double = s < 0.85 ? pow(s / 0.85, 2) : exp(-pow((s - 0.85) / 0.35, 2))
        let depthFactor: Double = z > 0 ? exp(-z / 80_000) : exp(z / 350_000)
        let gx = x / (a * a), gy = y / (b * b)
        let gl = sqrt(gx * gx + gy * gy)
        if gl < 1e-20 { return (0, 0) }
        let tx = -gy / gl, ty = gx / gl
        let v = vMax * prof * depthFactor
        return (tx * v, ty * v)
    }

    /// هل النقطة داخل بيضاوي البقعة؟ (0 = المركز، 1 = الحافة)
    func grsEllipse(x: Double, y: Double) -> Double {
        let a = 7_000_000.0, b = 5_500_000.0
        return sqrt((x / a) * (x / a) + (y / b) * (y / b))
    }
}
