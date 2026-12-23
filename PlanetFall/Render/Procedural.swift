import UIKit
import GameplayKit
import SceneKit
import simd

enum Procedural {
    /// لون إشعاع الجسم الأسود (تقريب Tanner Helland)، قيم 0…1.
    static func blackbody(_ kelvin: Double) -> SIMD3<Float> {
        let t = max(1000, min(40000, kelvin)) / 100
        var r: Double, g: Double, b: Double
        if t <= 66 { r = 255 } else { r = 329.698727446 * pow(t - 60, -0.1332047592) }
        if t <= 66 { g = 99.4708025861 * log(t) - 161.1195681661 } else { g = 288.1221695283 * pow(t - 60, -0.0755148492) }
        if t >= 66 { b = 255 } else if t <= 19 { b = 0 } else { b = 138.5177312231 * log(t - 10) - 305.0447927307 }
        return SIMD3<Float>(Float(max(0, min(255, r)) / 255), Float(max(0, min(255, g)) / 255), Float(max(0, min(255, b)) / 255))
    }

    static func color(_ c: SIMD3<Float>, _ a: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: a)
    }

    static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        a + (b - a) * max(0, min(1, t))
    }

    /// نسيج غيوم شفاف ومتكرر بدون فواصل، من ضجيج Perlin.
    static func cloudTexture(size n: Int, seed: Int32, tint: SIMD3<Float>, coverage: Float, frequency: Double) -> UIImage {
        let src = GKPerlinNoiseSource(frequency: frequency, octaveCount: 6, persistence: 0.55, lacunarity: 2.0, seed: seed)
        let noise = GKNoise(src)
        let map = GKNoiseMap(noise, size: vector_double2(1, 1), origin: vector_double2(0, 0),
                             sampleCount: vector_int2(Int32(n), Int32(n)), seamless: true)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return UIImage() }
        let px = data.bindMemory(to: UInt8.self, capacity: n * n * 4)
        for j in 0..<n {
            for i in 0..<n {
                let v = map.value(at: vector_int2(Int32(i), Int32(j)))   // ‎−1…1
                let d = (v + 1) * 0.5
                var a = (d - (1 - coverage)) / 0.35
                a = max(0, min(1, a))
                a = a * a * (3 - 2 * a)
                let shade = 0.55 + 0.45 * d
                let k = (j * n + i) * 4
                px[k] = UInt8(max(0, min(255, tint.x * shade * a * 255)))
                px[k + 1] = UInt8(max(0, min(255, tint.y * shade * a * 255)))
                px[k + 2] = UInt8(max(0, min(255, tint.z * shade * a * 255)))
                px[k + 3] = UInt8(a * 255)
            }
        }
        guard let img = ctx.makeImage() else { return UIImage() }
        return UIImage(cgImage: img)
    }

    /// نقطة ناعمة للجسيمات.
    static func softDot(size: Int = 64) -> UIImage {
        let r = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return r.image { c in
            let cs = CGColorSpaceCreateDeviceRGB()
            let colors = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
                let m = CGFloat(size) / 2
                c.cgContext.drawRadialGradient(g, startCenter: CGPoint(x: m, y: m), startRadius: 0,
                                               endCenter: CGPoint(x: m, y: m), endRadius: m, options: [])
            }
        }
    }

    /// شكل «sprite» أحمر (ظاهرة ضوئية عابرة).
    static func spriteImage() -> UIImage {
        let w: CGFloat = 128, h: CGFloat = 256
        let r = UIGraphicsImageRenderer(size: CGSize(width: w, height: h))
        return r.image { c in
            let cg = c.cgContext
            cg.setBlendMode(.plusLighter)
            for k in 0..<14 {
                let x = w / 2 + CGFloat.random(in: -40...40)
                let path = UIBezierPath()
                path.move(to: CGPoint(x: w / 2, y: h * 0.35))
                path.addQuadCurve(to: CGPoint(x: x, y: h * CGFloat.random(in: 0.75...0.98)),
                                  controlPoint: CGPoint(x: (x + w / 2) / 2 + CGFloat.random(in: -10...10), y: h * 0.6))
                cg.setStrokeColor(UIColor(red: 1, green: 0.25, blue: 0.35, alpha: 0.35 + 0.03 * CGFloat(k % 4)).cgColor)
                cg.setLineWidth(CGFloat.random(in: 1.5...4))
                cg.addPath(path.cgPath); cg.strokePath()
            }
            let cs = CGColorSpaceCreateDeviceRGB()
            let colors = [UIColor(red: 1, green: 0.3, blue: 0.3, alpha: 0.9).cgColor, UIColor(red: 1, green: 0.1, blue: 0.2, alpha: 0).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
                cg.drawRadialGradient(g, startCenter: CGPoint(x: w / 2, y: h * 0.3), startRadius: 0,
                                      endCenter: CGPoint(x: w / 2, y: h * 0.3), endRadius: w * 0.45, options: [])
            }
        }
    }

    /// سماء نجوم (equirectangular).
    static func starfield(width: Int = 2048, height: Int = 1024) -> UIImage {
        let r = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        return r.image { c in
            let cg = c.cgContext
            cg.setFillColor(UIColor.black.cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: width, height: height))
            var gen = SystemRandomNumberGenerator()
            for _ in 0..<5000 {
                let x = CGFloat.random(in: 0..<CGFloat(width), using: &gen)
                let y = CGFloat.random(in: 0..<CGFloat(height), using: &gen)
                let m = pow(CGFloat.random(in: 0...1, using: &gen), 6)
                let s = 0.6 + m * 2.2
                let tint = CGFloat.random(in: 0.8...1, using: &gen)
                cg.setFillColor(UIColor(red: tint, green: tint, blue: 1, alpha: 0.35 + 0.65 * m).cgColor)
                cg.fillEllipse(in: CGRect(x: x, y: y, width: s, height: s))
            }
        }
    }

    /// تدرج عمودي لإضاءة البيئة (انعكاسات PBR).
    static func gradient(top: SIMD3<Float>, bottom: SIMD3<Float>) -> UIImage {
        let r = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 32))
        return r.image { c in
            let cs = CGColorSpaceCreateDeviceRGB()
            let colors = [color(top).cgColor, color(bottom).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
                c.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 32), options: [])
            }
        }
    }

    /// كرة بإحداثيات نسيج معروفة، مدوّرة بحيث تكون النقطة (lat0, lon0) في اتجاه +Y.
    /// الشرق عند تلك النقطة = +Z، والشمال = −X.
    static func orientedSphere(radius: Float, lat0: Double, lon0: Double, segU: Int, segV: Int) -> SCNGeometry {
        var verts: [SCNVector3] = []
        var norms: [SCNVector3] = []
        var uvs: [CGPoint] = []
        verts.reserveCapacity((segU + 1) * (segV + 1))
        let alpha = (90.0 - lat0) * Double.pi / 180
        let ca = cos(alpha), sa = sin(alpha)
        for j in 0...segV {
            let v = Double(j) / Double(segV)
            let lat = (90.0 - v * 180.0) * Double.pi / 180
            for i in 0...segU {
                let u = Double(i) / Double(segU)
                let lon = (-180.0 + u * 360.0) * Double.pi / 180
                let d = lon - lon0 * Double.pi / 180
                let x = cos(lat) * cos(d), y = sin(lat), z = cos(lat) * sin(d)
                let xr = x * ca - y * sa, yr = x * sa + y * ca
                let n = SCNVector3(Float(xr), Float(yr), Float(z))
                norms.append(n)
                verts.append(SCNVector3(n.x * radius, n.y * radius, n.z * radius))
                uvs.append(CGPoint(x: u, y: v))
            }
        }
        var idx: [UInt32] = []
        idx.reserveCapacity(segU * segV * 6)
        let row = segU + 1
        for j in 0..<segV {
            for i in 0..<segU {
                let a = UInt32(j * row + i), b = UInt32(j * row + i + 1)
                let c = UInt32((j + 1) * row + i), d = UInt32((j + 1) * row + i + 1)
                idx += [a, b, c, b, d, c]
            }
        }
        let geo = SCNGeometry(sources: [SCNGeometrySource(vertices: verts),
                                        SCNGeometrySource(normals: norms),
                                        SCNGeometrySource(textureCoordinates: uvs)],
                              elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        return geo
    }

    /// رقعة منحنية على سطح الكرة فوق النقطة +Y (لصورة جونو للبقعة).
    static func sphericalPatch(radius: Float, widthKm: Float, heightKm: Float, segments n: Int) -> SCNGeometry {
        var verts: [SCNVector3] = [], norms: [SCNVector3] = [], uvs: [CGPoint] = []
        for j in 0...n {
            let v = Float(j) / Float(n)
            for i in 0...n {
                let u = Float(i) / Float(n)
                let e = (u - 0.5) * widthKm / radius
                let no = (0.5 - v) * heightKm / radius
                var d = SIMD3<Float>(-tan(no), 1, tan(e))
                d = simd_normalize(d)
                norms.append(SCNVector3(d.x, d.y, d.z))
                verts.append(SCNVector3(d.x * radius, d.y * radius, d.z * radius))
                uvs.append(CGPoint(x: CGFloat(u), y: CGFloat(v)))
            }
        }
        var idx: [UInt32] = []
        let row = n + 1
        for j in 0..<n {
            for i in 0..<n {
                let a = UInt32(j * row + i), b = UInt32(j * row + i + 1)
                let c = UInt32((j + 1) * row + i), d = UInt32((j + 1) * row + i + 1)
                idx += [a, b, c, b, d, c]
            }
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: verts),
                                     SCNGeometrySource(normals: norms),
                                     SCNGeometrySource(textureCoordinates: uvs)],
                           elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
    }
}
