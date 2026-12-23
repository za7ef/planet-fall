import SceneKit
import UIKit
import CoreMotion
import simd

/// المشهد ثلاثي الأبعاد: خلفية الكوكب (بمقياس متغير)، طبقات الغيوم، البرق، الجسيمات، اللاعب والكاميرا.
final class SceneController: NSObject {
    let scene = SCNScene()
    let view: SCNView

    // الكاميرا
    private let rigYaw = SCNNode()
    private let rigPitch = SCNNode()
    let cameraNode = SCNNode()
    var camYaw: Float = .pi
    var camPitch: Float = -0.95
    var camDist: Float = 7
    var gyroEnabled = false { didSet { gyroEnabled ? startGyro() : stopGyro() } }
    private let motion = CMMotionManager()
    private var gyroRef: CMAttitude?
    private var gyroYaw: Float = 0, gyroPitch: Float = 0
    var shake: Float = 0
    /// منظور الشخص الأول من داخل الخوذة
    var firstPerson = false {
        didSet {
            body.isHidden = firstPerson
            camPitch = firstPerson ? -1.15 : -0.95
        }
    }
    private var bobT: Float = 0

    // اللاعب
    let player = SCNNode()
    private let body = SCNNode()
    private let playerGlow = SCNNode()

    // الخلفية (وحدتها كيلومتر، ومقياسها يتغير مع الارتفاع)
    private let backdrop = SCNNode()
    private let planet = SCNNode()
    private var planetMaterials: [SCNMaterial] = []
    private let skyDome = SCNNode()

    // الإضاءة
    private let sun = SCNNode()
    private let ambient = SCNNode()
    private let flashLight = SCNNode()

    // الغيوم
    private struct Deck {
        let top: Double, bottom: Double
        var slices: [SCNNode]
        let material: [SCNMaterial]
    }
    private var decks: [Deck] = []
    private let vs: Double = 0.05        // وحدة مشهد لكل متر (عموديًا وأفقيًا للطبقات القريبة)

    // الجسيمات
    private let streakNode = SCNNode()
    private var streaks = SCNParticleSystem()
    private var plasma = SCNParticleSystem()
    private var precip = SCNParticleSystem()
    private var plumes = SCNParticleSystem()
    private var sparks = SCNParticleSystem()

    // البرق
    private var nextLightning: Double = 3
    var lightningBoost: Double = 1
    private var spriteImg = UIImage()
    var onLightning: ((_ distanceM: Double, _ energy: Float, _ close: Bool) -> Void)?
    var onSprite: (() -> Void)?
    private var flashLevel: Float = 0
    private var flashColor = SIMD3<Float>(0.8, 0.85, 1)

    init(frame: CGRect) {
        view = SCNView(frame: frame, options: [SCNView.Option.preferredRenderingAPI.rawValue: NSNumber(value: SCNRenderingAPI.metal.rawValue)])
        super.init()
        view.scene = scene
        view.backgroundColor = .black
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 120
        view.isPlaying = true
        view.rendersContinuously = true
        view.allowsCameraControl = false
        buildCamera()
        buildLights()
        buildSky()
        buildBackdrop()
        buildDecks()
        buildPlayer()
        buildParticles()
        spriteImg = Procedural.spriteImage()
        view.pointOfView = cameraNode
        addGestures()
    }

    // MARK: - البناء

    private func buildCamera() {
        let cam = SCNCamera()
        cam.zNear = 0.1
        cam.zFar = 100_000
        cam.fieldOfView = 70
        cam.wantsHDR = true
        cam.wantsExposureAdaptation = true
        cam.exposureAdaptationBrighteningSpeedFactor = 0.8
        cam.exposureAdaptationDarkeningSpeedFactor = 0.8
        cam.minimumExposure = -3
        cam.maximumExposure = 3
        cam.whitePoint = 1.6
        cam.bloomIntensity = 1.3
        cam.bloomThreshold = 0.9
        cam.bloomBlurRadius = 12
        cam.motionBlurIntensity = 0.35
        cam.vignettingPower = 0.6
        cam.vignettingIntensity = 0.5
        cam.colorFringeStrength = 0.5
        cam.colorFringeIntensity = 0.4
        cam.saturation = 1.08
        cam.contrast = 0.12
        cameraNode.camera = cam
        scene.rootNode.addChildNode(rigYaw)
        rigYaw.addChildNode(rigPitch)
        rigPitch.addChildNode(cameraNode)
        cameraNode.position = SCNVector3(0, 0, camDist)
    }

    private func buildLights() {
        let l = SCNLight()
        l.type = .directional
        l.intensity = 1600
        l.color = UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)
        sun.light = l
        // الشمس من الشرق بارتفاع ~40°
        sun.eulerAngles = SCNVector3(-0.7, 0.35, 0)
        scene.rootNode.addChildNode(sun)

        let a = SCNLight()
        a.type = .ambient
        a.intensity = 60
        a.color = UIColor(white: 0.6, alpha: 1)
        ambient.light = a
        scene.rootNode.addChildNode(ambient)

        let f = SCNLight()
        f.type = .omni
        f.intensity = 0
        f.color = UIColor(red: 0.8, green: 0.85, blue: 1, alpha: 1)
        f.attenuationStartDistance = 0
        f.attenuationEndDistance = 6000
        f.attenuationFalloffExponent = 1.4
        flashLight.light = f
        scene.rootNode.addChildNode(flashLight)

        scene.lightingEnvironment.contents = Procedural.gradient(top: SIMD3(0.05, 0.06, 0.1), bottom: SIMD3(0.5, 0.42, 0.35))
        scene.lightingEnvironment.intensity = 1
    }

    private func buildSky() {
        scene.background.contents = Procedural.starfield()
        let s = SCNSphere(radius: 90_000)
        s.segmentCount = 32
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.black
        m.transparency = 0
        m.cullMode = .front
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        m.isDoubleSided = false
        s.materials = [m]
        skyDome.geometry = s
        skyDome.renderingOrder = -300
        scene.rootNode.addChildNode(skyDome)
    }

    private func buildBackdrop() {
        let R: Float = 70_800
        // خريطة المشتري: مركز البقعة في الخريطة عند خط عرض −20.74° وطول −46.4°
        let geo = Procedural.orientedSphere(radius: R, lat0: -20.74, lon0: -46.4, segU: 256, segV: 128)
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = UIImage(named: "jupiter_4k.jpg") ?? UIImage(contentsOfFile: Bundle.main.path(forResource: "jupiter_4k", ofType: "jpg") ?? "")
        m.diffuse.mipFilter = .linear
        m.diffuse.maxAnisotropy = 8
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        geo.materials = [m]
        let sphere = SCNNode(geometry: geo)
        sphere.renderingOrder = -200
        planet.addChildNode(sphere)

        // صورة JunoCam الحقيقية للبقعة على رقعة منحنية
        let patch = Procedural.sphericalPatch(radius: R + 3, widthKm: 17_000, heightKm: 13_800, segments: 48)
        let pm = SCNMaterial()
        pm.lightingModel = .lambert
        pm.diffuse.contents = UIImage(contentsOfFile: Bundle.main.path(forResource: "grs_decal", ofType: "png") ?? "")
        pm.diffuse.mipFilter = .linear
        pm.diffuse.maxAnisotropy = 8
        pm.transparencyMode = .aOne
        pm.readsFromDepthBuffer = false
        pm.writesToDepthBuffer = false
        pm.isDoubleSided = true
        patch.materials = [pm]
        let decal = SCNNode(geometry: patch)
        decal.renderingOrder = -199
        planet.addChildNode(decal)

        // توهج الحافة (الغلاف الجوي من بعيد)
        let limb = SCNSphere(radius: CGFloat(R + 350))
        limb.segmentCount = 128
        let lm = SCNMaterial()
        lm.lightingModel = .constant
        lm.blendMode = .add
        lm.readsFromDepthBuffer = false
        lm.writesToDepthBuffer = false
        lm.cullMode = .back
        lm.shaderModifiers = [.fragment: """
        float3 n = normalize(_surface.normal);
        float3 v = normalize(_surface.view);
        float f = pow(1.0 - abs(dot(n, v)), 5.0);
        _output.color = float4(float3(0.85, 0.80, 0.70) * f * 1.6, 1.0);
        """]
        limb.materials = [lm]
        let limbNode = SCNNode(geometry: limb)
        limbNode.renderingOrder = -198
        planet.addChildNode(limbNode)

        planetMaterials = [m, pm, lm]
        backdrop.addChildNode(planet)
        scene.rootNode.addChildNode(backdrop)
    }

    private func buildDecks() {
        // (أعلى، أسفل) بالمتر، اللون، التغطية، البذرة
        let defs: [(Double, Double, SIMD3<Float>, Float, Int32, Double)] = [
            (20_000, 10_000, SIMD3(0.95, 0.80, 0.68), 0.62, 11, 3),     // NH₃ (لون البقعة يُضاف لاحقًا)
            (-15_000, -25_000, SIMD3(0.70, 0.48, 0.32), 0.66, 23, 4),   // NH₄SH
            (-50_000, -70_000, SIMD3(0.80, 0.86, 0.95), 0.70, 37, 3)    // H₂O
        ]
        for d in defs {
            let img = Procedural.cloudTexture(size: 512, seed: d.4, tint: d.2, coverage: d.3, frequency: d.5)
            var slices: [SCNNode] = []
            var mats: [SCNMaterial] = []
            for k in 0..<5 {
                let plane = SCNPlane(width: 7000, height: 7000)
                let m = SCNMaterial()
                m.lightingModel = .lambert
                m.diffuse.contents = img
                m.diffuse.wrapS = .repeat
                m.diffuse.wrapT = .repeat
                m.diffuse.mipFilter = .linear
                m.transparencyMode = .aOne
                m.isDoubleSided = true
                m.writesToDepthBuffer = false
                m.multiply.contents = UIColor.white
                plane.materials = [m]
                let n = SCNNode(geometry: plane)
                n.eulerAngles.x = -.pi / 2
                n.eulerAngles.y = Float(k) * 1.1
                n.isHidden = true
                scene.rootNode.addChildNode(n)
                slices.append(n)
                mats.append(m)
            }
            decks.append(Deck(top: d.0, bottom: d.1, slices: slices, material: mats))
        }
    }

    private func pbr(_ color: UIColor, metal: CGFloat, rough: CGFloat) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.metalness.contents = metal
        m.roughness.contents = rough
        return m
    }

    private func buildPlayer() {
        let suit = pbr(UIColor(white: 0.9, alpha: 1), metal: 0, rough: 0.55)
        let visor = pbr(UIColor(red: 1, green: 0.78, blue: 0.35, alpha: 1), metal: 1, rough: 0.08)
        let dark = pbr(UIColor(white: 0.18, alpha: 1), metal: 0.95, rough: 0.28)
        let accent = pbr(UIColor(red: 1, green: 0.45, blue: 0.2, alpha: 1), metal: 0.1, rough: 0.4)

        // الجذع ممدود على +Z (الرأس للأمام)، الصدر للأسفل (−Y)
        let torso = SCNNode(geometry: SCNCapsule(capRadius: 0.26, height: 1.0))
        torso.geometry?.materials = [suit]
        torso.eulerAngles.x = .pi / 2
        body.addChildNode(torso)

        let helmet = SCNNode(geometry: SCNSphere(radius: 0.21))
        helmet.geometry?.materials = [suit]
        helmet.position = SCNVector3(0, 0.02, 0.66)
        body.addChildNode(helmet)
        let visorNode = SCNNode(geometry: SCNSphere(radius: 0.17))
        visorNode.geometry?.materials = [visor]
        visorNode.position = SCNVector3(0, -0.06, 0.72)
        visorNode.scale = SCNVector3(1, 0.8, 0.7)
        body.addChildNode(visorNode)

        let pack = SCNNode(geometry: SCNBox(width: 0.42, height: 0.18, length: 0.55, chamferRadius: 0.05))
        pack.geometry?.materials = [suit]
        pack.position = SCNVector3(0, 0.26, 0.05)
        body.addChildNode(pack)

        let belt = SCNNode(geometry: SCNTorus(ringRadius: 0.28, pipeRadius: 0.06))
        belt.geometry?.materials = [dark]
        belt.eulerAngles.x = .pi / 2
        belt.position = SCNVector3(0, 0, -0.15)
        body.addChildNode(belt)

        func limb(_ len: CGFloat, _ r: CGFloat, _ pos: SCNVector3, _ rot: SCNVector3, _ mat: SCNMaterial) {
            let n = SCNNode(geometry: SCNCapsule(capRadius: r, height: len))
            n.geometry?.materials = [mat]
            n.position = pos
            n.eulerAngles = rot
            body.addChildNode(n)
        }
        // ذراعان مفرودتان (وضعية القفز الحر) وساقان
        limb(0.75, 0.08, SCNVector3(-0.5, 0.05, 0.45), SCNVector3(0, 0, 1.1), suit)
        limb(0.75, 0.08, SCNVector3(0.5, 0.05, 0.45), SCNVector3(0, 0, -1.1), suit)
        limb(0.9, 0.1, SCNVector3(-0.2, 0.08, -0.85), SCNVector3(.pi / 2 - 0.25, 0, 0.25), suit)
        limb(0.9, 0.1, SCNVector3(0.2, 0.08, -0.85), SCNVector3(.pi / 2 - 0.25, 0, -0.25), suit)
        let stripe = SCNNode(geometry: SCNBox(width: 0.44, height: 0.02, length: 0.12, chamferRadius: 0.01))
        stripe.geometry?.materials = [accent]
        stripe.position = SCNVector3(0, 0.36, 0.2)
        body.addChildNode(stripe)

        let glow = SCNLight()
        glow.type = .omni
        glow.intensity = 0
        glow.color = UIColor(red: 1, green: 0.55, blue: 0.25, alpha: 1)
        glow.attenuationEndDistance = 12
        playerGlow.light = glow
        playerGlow.position = SCNVector3(0, -0.8, 0)

        player.addChildNode(body)
        player.addChildNode(playerGlow)
        scene.rootNode.addChildNode(player)
    }

    private func particle(color: UIColor, size: CGFloat, life: CGFloat, additive: Bool) -> SCNParticleSystem {
        let p = SCNParticleSystem()
        p.particleImage = Procedural.softDot()
        p.particleColor = color
        p.particleSize = size
        p.particleSizeVariation = size * 0.5
        p.particleLifeSpan = life
        p.particleLifeSpanVariation = life * 0.3
        p.birthRate = 0
        p.birthLocation = .volume
        p.emittingDirection = SCNVector3(0, 1, 0)
        p.spreadingAngle = 4
        p.isAffectedByGravity = false
        p.isLightingEnabled = false
        p.blendMode = additive ? .additive : .alpha
        p.loops = true
        return p
    }

    private func buildParticles() {
        streaks = particle(color: UIColor(white: 1, alpha: 0.5), size: 0.05, life: 0.8, additive: true)
        streaks.emitterShape = SCNBox(width: 70, height: 1, length: 70, chamferRadius: 0)
        streaks.stretchFactor = 0.08
        streakNode.position = SCNVector3(0, -40, 0)
        streakNode.addParticleSystem(streaks)
        scene.rootNode.addChildNode(streakNode)

        plasma = particle(color: UIColor(red: 1, green: 0.55, blue: 0.2, alpha: 0.9), size: 0.22, life: 0.35, additive: true)
        plasma.emitterShape = SCNSphere(radius: 0.6)
        plasma.spreadingAngle = 25
        plasma.particleVelocity = 25
        plasma.particleVelocityVariation = 10
        plasma.stretchFactor = 0.05
        let pn = SCNNode()
        pn.position = SCNVector3(0, -0.5, 0)
        pn.addParticleSystem(plasma)
        player.addChildNode(pn)

        precip = particle(color: UIColor(white: 1, alpha: 0.6), size: 0.04, life: 1.2, additive: true)
        precip.emitterShape = SCNBox(width: 30, height: 1, length: 30, chamferRadius: 0)
        precip.stretchFactor = 0.03
        let rn = SCNNode()
        rn.position = SCNVector3(0, -18, 0)
        rn.addParticleSystem(precip)
        scene.rootNode.addChildNode(rn)

        plumes = particle(color: UIColor(red: 1, green: 0.5, blue: 0.2, alpha: 0.12), size: 18, life: 7, additive: true)
        plumes.emitterShape = SCNBox(width: 160, height: 1, length: 160, chamferRadius: 0)
        plumes.spreadingAngle = 30
        let pl = SCNNode()
        pl.position = SCNVector3(0, -80, 0)
        pl.addParticleSystem(plumes)
        scene.rootNode.addChildNode(pl)

        sparks = particle(color: UIColor(red: 0.6, green: 0.8, blue: 1, alpha: 0.9), size: 0.12, life: 0.6, additive: true)
        sparks.emitterShape = SCNBox(width: 40, height: 40, length: 40, chamferRadius: 0)
        sparks.spreadingAngle = 180
        sparks.particleVelocity = 6
        sparks.stretchFactor = 0.1
        let sn = SCNNode()
        sn.addParticleSystem(sparks)
        scene.rootNode.addChildNode(sn)
    }

    // MARK: - الكاميرا والإيماءات

    private func addGestures() {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(onPan(_:)))
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(onPinch(_:)))
        view.addGestureRecognizer(pinch)
    }

    @objc private func onPan(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: view)
        g.setTranslation(.zero, in: view)
        camYaw -= Float(t.x) * 0.008
        camPitch = max(-1.5, min(1.3, camPitch - Float(t.y) * 0.006))
    }

    private var pinchStart: Float = 7
    @objc private func onPinch(_ g: UIPinchGestureRecognizer) {
        if g.state == .began { pinchStart = camDist }
        camDist = max(2.2, min(30, pinchStart / Float(max(g.scale, 0.05))))
    }

    func resetCamera(heading: Double) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.5
        camYaw = Float.pi - Float(heading)
        camPitch = firstPerson ? -1.15 : -0.95
        camDist = 7
        if gyroEnabled { gyroRef = motion.deviceMotion?.attitude }
        applyCamera()
        SCNTransaction.commit()
    }

    private func startGyro() {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 60.0
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical)
        gyroRef = nil
    }

    private func stopGyro() {
        motion.stopDeviceMotionUpdates()
        gyroYaw = 0; gyroPitch = 0
    }

    private func applyCamera() {
        rigYaw.eulerAngles = SCNVector3(0, camYaw + gyroYaw, 0)
        rigPitch.eulerAngles = SCNVector3(max(-1.55, min(1.4, camPitch + gyroPitch)), 0, 0)
        let sx = Float.random(in: -1...1) * shake * 0.08
        let sy = Float.random(in: -1...1) * shake * 0.08
        if firstPerson {
            // داخل الخوذة: الرأس يهتز مع الاضطراب، وحركة تنفّس خفيفة
            let bob = min(1, shake)
            let bx = sin(bobT * 7.3) * 0.012 * bob + sx * 0.25
            let by = sin(bobT * 0.9) * 0.004 + sin(bobT * 11.1) * 0.01 * bob + sy * 0.25
            rigYaw.position = SCNVector3(0, 0.25, 0)
            cameraNode.position = SCNVector3(bx, by, 0)
            cameraNode.camera?.fieldOfView = 82
        } else {
            rigYaw.position = SCNVector3(0, 0, 0)
            cameraNode.position = SCNVector3(sx, sy, camDist)
            cameraNode.camera?.fieldOfView = 70
        }
    }

    // MARK: - التحديث كل إطار

    func update(sim: Simulation, dt: Double) {
        let z = sim.z
        let zkm = z / 1000
        let med = sim.medium

        // الجيروسكوب
        if gyroEnabled, let att = motion.deviceMotion?.attitude {
            if gyroRef == nil { gyroRef = att.copy() as? CMAttitude }
            if let ref = gyroRef {
                let a = att.copy() as! CMAttitude
                a.multiply(byInverseOf: ref)
                gyroYaw = Float(a.yaw)
                gyroPitch = Float(a.pitch)
            }
        }
        shake = max(0, shake - Float(dt) * 3)
        bobT += Float(dt)
        let turb = Float(min(1, log10(1 + sim.dynamicPressure) / 6))
        shake = max(shake, turb * 0.6 * Float(sim.mach > 0.8 && sim.mach < 1.3 ? 2 : 1))
        applyCamera()

        // اللاعب: الوضعية والاتجاه + اهتزاز اضطراب
        player.eulerAngles = SCNVector3(0, -Float(sim.heading), 0)
        let wob = turb * 0.12
        body.eulerAngles = SCNVector3(Float(sim.pose) * .pi / 2 + Float.random(in: -wob...wob),
                                      0, Float(-sim.turnInput) * 0.35 + Float.random(in: -wob...wob))

        // خلفية الكوكب
        let alt = max(zkm, 0.5)
        let k = Float(300.0 / alt)
        backdrop.scale = SCNVector3(k, k, k)
        let R = 70_800.0
        let te = sim.x / 1000 / R, tn = sim.y / 1000 / R
        let dp = simd_normalize(SIMD3<Float>(Float(-tan(tn)), 1, Float(tan(te))))
        planet.simdOrientation = simd_quatf(from: dp, to: SIMD3<Float>(0, 1, 0))
        planet.position = SCNVector3(0, Float(-(R + zkm)), 0)
        let planetVis = Float(max(0, min(1, (zkm - 12) / 40)))
        backdrop.isHidden = planetVis <= 0.001
        for m in planetMaterials { m.transparency = CGFloat(planetVis) }

        // ضوء الشمس: يخفت بعمق بصري تقريبي لكل طبقة غيوم
        var tau = 0.0
        tau += 1.2 * smooth(20_000, 10_000, z)
        tau += 2.0 * smooth(-15_000, -25_000, z)
        tau += 3.5 * smooth(-50_000, -70_000, z)
        tau += max(0, -z - 70_000) / 40_000
        let sunF = exp(-tau)
        sun.light?.intensity = CGFloat(1600 * sunF)

        // لون السماء والضباب
        let thermal = Procedural.blackbody(med.temperature)
        let glow = Float(max(0, min(1, (med.temperature - 750) / 4000)))
        let pLog = Float(max(0, min(1, (log10(max(med.pressure, 1e-12)) + 2) / 8)))   // 0.01 Pa → 1 MPa
        let upperSky = SIMD3<Float>(0.10, 0.13, 0.25)
        let cloudSky = SIMD3<Float>(0.75, 0.62, 0.48)
        let deepSky = SIMD3<Float>(0.18, 0.10, 0.06)
        var sky = Procedural.mix(upperSky, cloudSky, Float(smooth(80_000, 0, z)))
        sky = Procedural.mix(sky, deepSky, Float(smooth(-40_000, -120_000, z)))
        sky = sky * Float(0.15 + 0.85 * sunF)
        sky = Procedural.mix(sky, thermal * (0.6 + 2.5 * glow), glow)
        // داخل الكوكب: توهج أزرق-أبيض في الهيدروجين المعدني (فني)
        if z < -12_000_000 { sky = Procedural.mix(sky, SIMD3(0.75, 0.85, 1.0) * 2.2, 0.35) }
        let atmo = Float(max(0, min(1, pLog * 1.6)))
        skyDome.geometry?.firstMaterial?.diffuse.contents = Procedural.color(sky + flashColor * flashLevel * 0.8)
        skyDome.geometry?.firstMaterial?.transparency = CGFloat(atmo)

        // الضباب: يكثف داخل الغيوم ومع الضغط
        var fogEnd: Double = 0
        if med.density > 1e-5 {
            fogEnd = 60_000 / pow(1 + med.density * 40, 1.2)
            fogEnd = max(fogEnd, 140)
        }
        for d in decks where z < d.top && z > d.bottom { fogEnd = min(fogEnd == 0 ? 90 : fogEnd, 90) }
        scene.fogStartDistance = 0
        scene.fogEndDistance = CGFloat(fogEnd)
        scene.fogDensityExponent = 1.4
        scene.fogColor = Procedural.color(sky + flashColor * flashLevel * 1.5)

        let amb = ambient.light!
        amb.intensity = CGFloat(40 + 900 * sunF * Double(atmo) + Double(glow) * 1500 + Double(flashLevel) * 1200)
        amb.color = Procedural.color(Procedural.mix(SIMD3(0.7, 0.72, 0.8), thermal, glow))

        // الغيوم: مواضع الشرائح والإزاحة الأفقية
        let grsS = JupiterModel.shared.grsEllipse(x: sim.x, y: sim.y)
        let redness = Float(max(0, min(1, (1.05 - grsS) / 0.25)))
        for (di, d) in decks.enumerated() {
            for (si, n) in d.slices.enumerated() {
                let f = Double(si) / Double(d.slices.count - 1)
                let sz = d.top + (d.bottom - d.top) * f
                let y = (sz - z) * vs
                if abs(y) > 60_000 { n.isHidden = true; continue }
                n.isHidden = false
                n.position = SCNVector3(0, Float(y), 0)
                n.renderingOrder = Int(-abs(y)) + 1000
                let m = d.material[si]
                let tile = 1750.0 / vs
                let u = (sim.y / tile + Double(si) * 0.37).truncatingRemainder(dividingBy: 1)
                let v = (sim.x / tile + Double(si) * 0.21).truncatingRemainder(dividingBy: 1)
                var t = SCNMatrix4MakeScale(4, 4, 1)
                t = SCNMatrix4Translate(t, Float(u), Float(v), 0)
                m.diffuse.contentsTransform = t
                if di == 0 {
                    let tint = Procedural.mix(SIMD3(1, 1, 1), SIMD3(1.0, 0.62, 0.42), redness)
                    m.multiply.contents = Procedural.color(tint)
                }
                m.emission.contents = Procedural.color(flashColor * flashLevel * 0.6 + thermal * glow * 0.4)
            }
        }

        // الجسيمات
        let speed = sim.speed
        let vis = Float(min(220, 15 + 45 * log10(1 + speed)))
        streaks.particleVelocity = CGFloat(vis)
        streaks.particleLifeSpan = CGFloat(80 / vis)
        streaks.stretchFactor = CGFloat(0.02 + Double(vis) / 2000)
        streaks.birthRate = med.density > 1e-7 ? CGFloat(60 + 400 * Double(min(1, log10(1 + speed) / 4))) : 30
        streaks.particleColor = Procedural.color(Procedural.mix(SIMD3(0.9, 0.95, 1), thermal, glow), 0.45)

        let q = sim.heatFlux
        let plasmaLevel = max(0, min(1, (log10(max(q, 1)) / 7 - 0.55) / 0.45))
        plasma.birthRate = CGFloat(plasmaLevel * 900)
        plasma.particleColor = Procedural.color(Procedural.mix(SIMD3(1, 0.5, 0.15), SIMD3(1, 0.95, 0.85), Float(plasmaLevel)), 0.9)
        playerGlow.light?.intensity = CGFloat(plasmaLevel * 4000 + Double(glow) * 300)
        if plasmaLevel > 0.2 { shake = max(shake, Float(plasmaLevel)) }

        var inDeck = -1
        for (i, d) in decks.enumerated() where z < d.top && z > d.bottom { inDeck = i }
        precip.birthRate = inDeck >= 0 ? 260 : 0
        precip.particleVelocity = CGFloat(min(160, 10 + Double(vis) * 0.6))
        precip.particleColor = inDeck == 2 ? UIColor(red: 0.75, green: 0.85, blue: 1, alpha: 0.6) : UIColor(white: 1, alpha: 0.7)

        let deep = z < -150_000
        plumes.birthRate = deep ? CGFloat(6 + 20 * Double(glow)) : 0
        plumes.particleVelocity = CGFloat(4 + Double(vis) * 0.15)
        plumes.particleColor = Procedural.color(thermal, 0.10)
        sparks.birthRate = z < -12_000_000 && z > -35_000_000 ? 40 : 0

        // البرق
        updateLightning(sim: sim, dt: dt)
    }

    private func smooth(_ start: Double, _ end: Double, _ z: Double) -> Double {
        // 0 فوق start، 1 تحت end
        let t = max(0, min(1, (start - z) / (start - end)))
        return t * t * (3 - 2 * t)
    }

    // MARK: - البرق

    private func lightningRate(z: Double) -> (rate: Double, deckIndex: Int) {
        if z > 60_000 { return (0, -1) }
        if z > -5_000 { return (0.12, 2) }            // ترى البرق تحتك بعيدًا
        if z > -35_000 { return (0.28, 1) }           // برق ضحل
        if z > -150_000 { return (0.55, 2) }          // برق غيوم الماء
        if z > -300_000 { return (0.08, 2) }
        return (0, -1)
    }

    private func updateLightning(sim: Simulation, dt: Double) {
        flashLevel = max(0, flashLevel - Float(dt) * 3.2)
        flashLight.light?.intensity = CGFloat(flashLevel) * 2_000_000
        let (rate, deckIndex) = lightningRate(z: sim.z)
        guard rate > 0, deckIndex >= 0 else { return }
        nextLightning -= dt
        if nextLightning > 0 { return }
        nextLightning = -log(Double.random(in: 0.0001...1)) / (rate * lightningBoost)

        let deck = decks[deckIndex]
        let shallow = sim.z < -5_000 && sim.z > -35_000
        // المسافة الأفقية: غالبًا بعيدة، وأحيانًا قريبة
        let close = Double.random(in: 0...1) < 0.12 && sim.z < 0
        let horiz = close ? Double.random(in: 300...2_500) : Double.random(in: 4_000...45_000)
        let ang = Double.random(in: 0..<(2 * .pi))
        let zl = Double.random(in: deck.bottom...deck.top)
        let dz = zl - sim.z
        let dist = sqrt(horiz * horiz + dz * dz)
        let px = Float(cos(ang) * horiz * vs), pz = Float(sin(ang) * horiz * vs)
        let py = Float(dz * vs)
        flashLight.position = SCNVector3(px, py, pz)
        let energy: Float = shallow ? Float.random(in: 0.25...0.6) : Float.random(in: 0.6...1.0)
        let nearF = Float(min(1, 3_000 / dist))
        flashLevel = min(3, flashLevel + energy * (0.6 + 2.4 * nearF))
        flashColor = SIMD3(0.82, 0.86, 1.0)

        spawnBolt(at: SCNVector3(px, py, pz), height: Float((deck.top - deck.bottom) * vs), energy: energy)
        if sim.z > -2_000 && Double.random(in: 0...1) < 0.3 {
            spawnSprite(near: SCNVector3(px, Float((60_000 - sim.z) * vs * 0.05) + 40, pz))
        }
        onLightning?(dist, energy, close)
    }

    private func spawnBolt(at p: SCNVector3, height: Float, energy: Float) {
        let root = SCNNode()
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.diffuse.contents = UIColor(red: 0.85, green: 0.9, blue: 1, alpha: 1)
        mat.emission.contents = UIColor(red: 0.85, green: 0.9, blue: 1, alpha: 1)
        mat.emission.intensity = CGFloat(6 + 10 * energy)
        mat.blendMode = .add
        mat.writesToDepthBuffer = false
        func branch(from start: SIMD3<Float>, dir: SIMD3<Float>, length: Float, segs: Int, width: CGFloat, depth: Int) {
            var cur = start
            let step = length / Float(segs)
            for _ in 0..<segs {
                let jitter = SIMD3<Float>(Float.random(in: -0.6...0.6), 0, Float.random(in: -0.6...0.6)) * step
                let next = cur + dir * step + jitter
                let seg = next - cur
                let len = simd_length(seg)
                let c = SCNCylinder(radius: width, height: CGFloat(len))
                c.radialSegmentCount = 5
                c.materials = [mat]
                let n = SCNNode(geometry: c)
                n.simdPosition = (cur + next) / 2
                n.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: simd_normalize(seg))
                root.addChildNode(n)
                if depth < 2 && Float.random(in: 0...1) < 0.22 {
                    let bd = simd_normalize(dir + SIMD3<Float>(Float.random(in: -1...1), 0, Float.random(in: -1...1)))
                    branch(from: next, dir: bd, length: length * 0.35, segs: max(3, segs / 2), width: width * 0.6, depth: depth + 1)
                }
                cur = next
            }
        }
        let h = max(40, height)
        branch(from: SIMD3<Float>(p.x, p.y + h / 2, p.z), dir: SIMD3<Float>(0, -1, 0), length: h, segs: 14, width: CGFloat(1.2 + 2.5 * energy), depth: 0)
        root.renderingOrder = 2000
        scene.rootNode.addChildNode(root)
        let flicker = SCNAction.sequence([
            .fadeOpacity(to: 0.2, duration: 0.05), .fadeOpacity(to: 1, duration: 0.03),
            .wait(duration: 0.06), .fadeOpacity(to: 0.4, duration: 0.05), .fadeOpacity(to: 1, duration: 0.03),
            .fadeOut(duration: 0.35), .removeFromParentNode()
        ])
        root.runAction(flicker)
    }

    private func spawnSprite(near p: SCNVector3) {
        let plane = SCNPlane(width: 220, height: 440)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = spriteImg
        m.emission.contents = spriteImg
        m.emission.intensity = 3
        m.blendMode = .add
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        plane.materials = [m]
        let n = SCNNode(geometry: plane)
        n.position = p
        n.constraints = [SCNBillboardConstraint()]
        n.opacity = 0
        n.renderingOrder = 1500
        scene.rootNode.addChildNode(n)
        n.runAction(.sequence([.fadeIn(duration: 0.04), .wait(duration: 0.12), .fadeOut(duration: 0.25), .removeFromParentNode()]))
        onSprite?()
    }

    func addImpact(_ amount: Float) { shake = max(shake, amount) }
}
