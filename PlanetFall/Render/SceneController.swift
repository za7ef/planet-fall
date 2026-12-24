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
    var firstPerson = true {
        didSet {
            body.isHidden = firstPerson
            arms.isHidden = !firstPerson
            camPitch = firstPerson ? -1.15 : -0.95
        }
    }
    /// تتحكم بها اللقطات السينمائية
    var fovOverride: Float?
    /// إخفاء البدلة في لقطة الكوكب الكامل
    var hideBody = false { didSet { body.isHidden = hideBody || firstPerson } }
    var focusOverride: Float?
    private let arms = SCNNode()
    private let flareRoot = SCNNode()
    private var flareNodes: [(SCNNode, Float)] = []
    private let streakFlare = SCNNode()
    private let visorGlare = SCNNode()
    private let sunDisk = SCNNode()
    private let grain = SCNNode()
    private var grainMat = SCNMaterial()
    private var gradeKey = -1
    private var sunFactor: Float = 1
    private var focusKick: Float = 0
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
    /// غيوم حجمية بالتتبع الشعاعي (Raymarching) في مُعدِّل تظليل Metal
    private let volume = SCNNode()
    private var volMat = SCNMaterial()
    #if targetEnvironment(simulator)
    // محاكي CI بلا معالج رسومي حقيقي: التظليل الحجمي يجمّده، فيُعطَّل هناك فقط
    var volumetric = false
    static let customShaders = false
    #else
    var volumetric = true
    static let customShaders = true
    #endif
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
        // دقة 2× بدل 3×: الغيوم الحجمية مكلفة، و60 إطارًا ثابتة أهم من البكسلات الزائدة
        view.contentScaleFactor = 2
        view.preferredFramesPerSecond = 60
        view.isPlaying = true
        view.rendersContinuously = true
        view.allowsCameraControl = false
        buildCamera()
        buildLights()
        buildSky()
        buildBackdrop()
        buildDecks()
        buildVolume()
        buildPlayer()
        buildParticles()
        spriteImg = Procedural.spriteImage()
        view.pointOfView = cameraNode
        buildArms()
        buildCinematic()
        body.isHidden = firstPerson
        arms.isHidden = !firstPerson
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
        // درجة سينمائية: توهج خفيف، بلا ضبابية حركة، عمق ميدان، وجدول ألوان (LUT) بمنحنى شبيه بـACES
        cam.bloomIntensity = 0.35
        cam.bloomThreshold = 1.2
        cam.bloomBlurRadius = 10
        cam.motionBlurIntensity = 0
        cam.vignettingPower = 0.8
        cam.vignettingIntensity = 0.6
        cam.colorFringeStrength = 0.25
        cam.colorFringeIntensity = 0.25
        cam.saturation = 1.0
        cam.contrast = 0
        cam.wantsDepthOfField = true
        cam.focusDistance = 400
        cam.fStop = 4
        cam.apertureBladeCount = 7
        cam.focalBlurSampleCount = 12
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
        // سماء فيزيائية مبسطة: أفق أفتح ودائرة تشتت (Mie) حول الشمس
        if SceneController.customShaders { m.shaderModifiers = [.fragment: """
        #pragma arguments
        float3 sunDirW;
        float3 mieCol;
        #pragma body
        float3 vd = normalize((scn_frame.inverseViewTransform * float4(_surface.position, 0.0)).xyz);
        float hz = pow(1.0 - abs(vd.y), 4.0);
        float c = max(dot(vd, sunDirW), 0.0);
        float mie = pow(c, 32.0) * 0.9 + pow(c, 5.0) * 0.25;
        _output.color.rgb = _output.color.rgb * (0.55 + 0.9 * hz) + mieCol * mie * _output.color.a;
        """] }
        m.setValue(NSValue(scnVector3: SCNVector3(0, 1, 0)), forKey: "sunDirW")
        m.setValue(NSValue(scnVector3: SCNVector3(0, 0, 0)), forKey: "mieCol")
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
        float r = 1.0 - abs(dot(n, v));
        float thin = pow(r, 9.0);   // خط الضباب الأزرق الرفيع عند الحافة (تشتت)
        float wide = pow(r, 3.5);   // توهج كهرماني أعرض
        _output.color = float4(float3(0.55, 0.72, 1.0) * thin * 2.2 + float3(0.9, 0.72, 0.5) * wide * 0.35, 1.0);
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
            cameraNode.camera?.fieldOfView = CGFloat(fovOverride ?? 80)
            // الذراعان تتأرجحان قليلًا مع الاضطراب
            arms.position = SCNVector3(-bx * 2, -by * 2 + sin(bobT * 0.8) * 0.006, 0)
            arms.eulerAngles = SCNVector3(sin(bobT * 0.6) * 0.03 + sy * 0.4, sin(bobT * 0.45) * 0.04, sx * 0.5)
        } else {
            rigYaw.position = SCNVector3(0, 0, 0)
            cameraNode.position = SCNVector3(sx, sy, camDist)
            cameraNode.camera?.fieldOfView = CGFloat(fovOverride ?? 60)
        }
        let f = focusOverride ?? (firstPerson ? 400 : camDist)
        cameraNode.camera?.focusDistance = CGFloat(focusKick > 0 ? 0.55 : f)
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
        focusKick = max(0, focusKick - Float(dt))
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
        let planetVis = Float(max(0, min(1, (zkm - 8) / 12)))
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
        sunFactor = Float(sunF)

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
        // الغيوم الحجمية تحسب الضباب الجوي بنفسها فوق طبقة الماء
        if volumetric && z > -75_000 { fogEnd = 0 }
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
                if volumetric || abs(y) > 60_000 { n.isHidden = true; continue }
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

        updateVolume(sim: sim, sky: sky, redness: redness)

        // الجسيمات
        let speed = sim.speed
        let vis = Float(min(220, 15 + 45 * log10(1 + speed)))
        streaks.particleVelocity = CGFloat(vis)
        streaks.particleLifeSpan = CGFloat(80 / vis)
        streaks.stretchFactor = CGFloat(0.02 + Double(vis) / 2000)
        // جسيمات قريبة قليلة جدًا: الإحساس بالسرعة يأتي من الحجم الحقيقي للغيوم والأفق
        streaks.birthRate = med.density > 1e-4 ? CGFloat(4 + 14 * Double(min(1, log10(1 + speed) / 4))) : 0
        streaks.particleColor = Procedural.color(Procedural.mix(SIMD3(0.9, 0.95, 1), thermal, glow), 0.45)

        let q = sim.heatFlux
        let plasmaLevel = max(0, min(1, (log10(max(q, 1)) / 7 - 0.55) / 0.45))
        plasma.birthRate = CGFloat(plasmaLevel * 60)   // خفيف جدًا: بلا اندفاع بلازما
        plasma.particleColor = Procedural.color(Procedural.mix(SIMD3(1, 0.5, 0.15), SIMD3(1, 0.95, 0.85), Float(plasmaLevel)), 0.9)
        playerGlow.light?.intensity = CGFloat(plasmaLevel * 500 + Double(glow) * 200)
        if plasmaLevel > 0.2 { shake = max(shake, Float(plasmaLevel) * 0.6) }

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
        updateCinematic(sim: sim, dt: dt, glow: glow)
    }

    func rackFocus() { focusKick = 0.8 }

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

    // MARK: - الغيوم الحجمية

    private func buildVolume() {
        let g = SCNSphere(radius: 50)
        g.segmentCount = 24
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.black
        m.cullMode = .front
        m.blendMode = .alpha
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        if SceneController.customShaders { m.shaderModifiers = [.fragment: SceneController.volumeShader] }
        g.materials = [m]
        volMat = m
        volume.geometry = g
        volume.renderingOrder = -100
        volume.castsShadow = false
        scene.rootNode.addChildNode(volume)
    }

    private func v3(_ v: SIMD3<Float>) -> NSValue { NSValue(scnVector3: SCNVector3(v.x, v.y, v.z)) }
    private func v4(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> NSValue { NSValue(scnVector4: SCNVector4(a, b, c, d)) }

    private var volTime: Float = 0
    private func updateVolume(sim: Simulation, sky: SIMD3<Float>, redness: Float) {
        let toSun = -simd_normalize(sun.presentation.simdWorldFront)
        skyDome.geometry?.firstMaterial?.setValue(v3(toSun), forKey: "sunDirW")
        skyDome.geometry?.firstMaterial?.setValue(v3(SIMD3(1.0, 0.85, 0.65) * sunFactor * 1.4), forKey: "mieCol")
        let z = sim.z
        let active = volumetric && z > -90_000 && z < 140_000
        volume.isHidden = !active
        guard active else { return }
        volume.simdPosition = cameraNode.presentation.simdWorldPosition
        volTime += 1.0 / 60.0
        // الإحداثيات بالكيلومتر: x شرق، y ارتفاع، z شمال (الدوران يتبع اتجاه السقوط)
        let h = Float(sim.heading)
        let ex = Float(sim.x / 1000), ny = Float(sim.y / 1000)
        let cx = ex * cosf(h) - ny * sinf(h), cz = ex * sinf(h) + ny * cosf(h)
        let m = volMat
        m.setValue(v4(cx, Float(z / 1000), cz, volTime), forKey: "camKm")
        m.setValue(v3(toSun), forKey: "sunDirW")
        let r0 = Procedural.mix(SIMD3<Float>(0.97, 0.88, 0.76), SIMD3(0.95, 0.52, 0.36), redness)
        m.setValue(v4(10, 20, 0.55, 1.0 / 28), forKey: "deck0")
        m.setValue(v4(-25, -15, 0.6, 1.0 / 22), forKey: "deck1")
        m.setValue(v4(-70, -50, 0.65, 1.0 / 18), forKey: "deck2")
        m.setValue(v4(r0.x, r0.y, r0.z, 1.0), forKey: "col0")
        m.setValue(v4(0.72, 0.50, 0.34, 0.30), forKey: "col1")
        m.setValue(v4(0.70, 0.78, 0.90, 0.06), forKey: "col2")
        m.setValue(v3(SIMD3(1.0, 0.95, 0.88) * 1.7), forKey: "sunCol")
        m.setValue(v3(sky * 0.9 + SIMD3(0.05, 0.05, 0.06)), forKey: "ambCol")
        m.setValue(v3(sky), forKey: "fogCol")
        let steps: Float = ProcessInfo.processInfo.arguments.contains("-demo") ? 18 : 32
        m.setValue(v4(steps, flashLevel, 0, 420), forKey: "params")
    }

    static let volumeShader = """
    float pf_hash(float3 p) {
        p = fract(p * 0.1031);
        p += dot(p, p.zyx + 31.32);
        return fract((p.x + p.y) * p.z);
    }
    float pf_noise(float3 x) {
        float3 i = floor(x);
        float3 f = fract(x);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(mix(pf_hash(i), pf_hash(i + float3(1, 0, 0)), f.x),
                       mix(pf_hash(i + float3(0, 1, 0)), pf_hash(i + float3(1, 1, 0)), f.x), f.y),
                   mix(mix(pf_hash(i + float3(0, 0, 1)), pf_hash(i + float3(1, 0, 1)), f.x),
                       mix(pf_hash(i + float3(0, 1, 1)), pf_hash(i + float3(1, 1, 1)), f.x), f.y), f.z);
    }
    float pf_fbm(float3 p, int oct) {
        float a = 0.5;
        float s = 0.0;
        for (int i = 0; i < oct; i++) {
            s += a * pf_noise(p);
            p = p * 2.07 + float3(1.7, 9.2, 3.1);
            a *= 0.5;
        }
        return s;
    }
    float pf_den(float3 p, float4 d, float t, int oct) {
        float h = (p.y - d.x) / (d.y - d.x);
        if (h < 0.0 || h > 1.0) { return 0.0; }
        float prof = smoothstep(0.0, 0.15, h) * smoothstep(1.0, 0.6, h);
        float3 q = p * d.w;
        q.x += t * 0.01;
        float n = pf_fbm(float3(q.x, q.y * 0.7, q.z), oct);
        float c = n - (1.0 - d.z) + 0.3 * prof - 0.3 * (1.0 - prof);
        return saturate(c * 3.5);
    }

    #pragma arguments
    float4 camKm;
    float3 sunDirW;
    float4 deck0;
    float4 deck1;
    float4 deck2;
    float4 col0;
    float4 col1;
    float4 col2;
    float3 sunCol;
    float3 ambCol;
    float3 fogCol;
    float4 params;

    #pragma transparent
    #pragma body
    float3 rd = normalize((scn_frame.inverseViewTransform * float4(_surface.position, 0.0)).xyz);
    float3 ro = camKm.xyz;
    float tm = camKm.w;
    float T = 1.0;
    float3 C = float3(0.0);
    float ct = dot(rd, sunDirW);
    float g1 = 0.65;
    float hgF = (1.0 - g1 * g1) / pow(1.0 + g1 * g1 - 2.0 * g1 * ct, 1.5);
    float hgB = (1.0 - 0.09) / pow(1.09 + 0.6 * ct, 1.5);
    float phase = 0.25 * (0.7 * hgF + 0.3 * hgB) + 0.45;
    int N = int(params.x);
    float jit = pf_hash(float3(_surface.position.xy * 911.0, tm * 37.0));
    for (int kk = 0; kk < 3; kk++) {
        int k = rd.y > 0.0 ? 2 - kk : kk;
        float4 d = k == 0 ? deck0 : (k == 1 ? deck1 : deck2);
        float4 col = k == 0 ? col0 : (k == 1 ? col1 : col2);
        float t0;
        float t1;
        if (abs(rd.y) < 1e-4) {
            if (ro.y < d.x || ro.y > d.y) { continue; }
            t0 = 0.0;
            t1 = params.w;
        } else {
            float ta = (d.x - ro.y) / rd.y;
            float tb = (d.y - ro.y) / rd.y;
            t0 = max(min(ta, tb), 0.0);
            t1 = min(max(ta, tb), params.w);
        }
        if (t1 <= t0) { continue; }
        t1 = min(t1, t0 + 140.0);
        float dt = (t1 - t0) / float(N);
        float t = t0 + dt * jit;
        for (int i = 0; i < N; i++) {
            float3 p = ro + rd * t;
            float den = pf_den(p, d, tm, 4);
            if (den > 0.005) {
                float sl = pf_den(p + sunDirW * 1.5, d, tm, 2) * 1.5 + pf_den(p + sunDirW * 5.0, d, tm, 2) * 3.5;
                float Tl = exp(-sl * 1.1);
                float powder = 1.0 - exp(-den * 5.0);
                float h = saturate((p.y - d.x) / (d.y - d.x));
                float3 L = sunCol * col.w * Tl * phase * mix(1.0, powder, 0.5) * col.rgb
                         + ambCol * col.rgb * (0.3 + 0.7 * h)
                         + params.y * float3(0.8, 0.85, 1.0) * den * 2.0;
                float a = exp(-den * 1.2 * dt);
                float3 S = L * (1.0 - a);
                float ff = 1.0 - exp(-t / 120.0);
                S = mix(S, fogCol * (1.0 - a), ff);
                C += T * S;
                T *= a;
                if (T < 0.02) { break; }
            }
            t += dt;
        }
        if (T < 0.02) { break; }
    }
    _output.color = float4(C, 1.0 - T);
    """

    // MARK: - السينما: الذراعان، الوهج، الحبيبات، الدرجة اللونية

    private func buildArms() {
        let suit = pbr(UIColor(white: 0.13, alpha: 1), metal: 0.2, rough: 0.6)
        let ring = pbr(UIColor(white: 0.55, alpha: 1), metal: 1, rough: 0.25)
        let stripe = pbr(UIColor(red: 0.95, green: 0.5, blue: 0.15, alpha: 1), metal: 0, rough: 0.5)
        let glove = pbr(UIColor(white: 0.08, alpha: 1), metal: 0.1, rough: 0.75)
        let led = SCNMaterial()
        led.lightingModel = .constant
        led.diffuse.contents = UIColor.red
        led.emission.contents = UIColor(red: 1, green: 0.1, blue: 0.05, alpha: 1)
        led.emission.intensity = 4
        func arm(side: Float) -> SCNNode {
            let root = SCNNode()
            let fore = SCNNode(geometry: SCNCapsule(capRadius: 0.055, height: 0.42))
            fore.geometry?.materials = [suit]
            fore.eulerAngles.x = -.pi / 2
            fore.position = SCNVector3(0, 0, 0.1)
            root.addChildNode(fore)
            for k in 0..<2 {
                let r = SCNNode(geometry: SCNTorus(ringRadius: 0.058, pipeRadius: 0.012))
                r.geometry?.materials = [ring]
                r.eulerAngles.x = .pi / 2
                r.position = SCNVector3(0, 0, -0.08 + Float(k) * 0.03)
                root.addChildNode(r)
            }
            let st = SCNNode(geometry: SCNBox(width: 0.012, height: 0.004, length: 0.3, chamferRadius: 0.002))
            st.geometry?.materials = [stripe]
            st.position = SCNVector3(side * 0.03, 0.05, 0.12)
            root.addChildNode(st)
            let light = SCNNode(geometry: SCNSphere(radius: 0.006))
            light.geometry?.materials = [led]
            light.position = SCNVector3(side * -0.02, 0.055, -0.04)
            root.addChildNode(light)
            let palm = SCNNode(geometry: SCNBox(width: 0.09, height: 0.03, length: 0.09, chamferRadius: 0.015))
            palm.geometry?.materials = [glove]
            palm.position = SCNVector3(0, 0, -0.15)
            root.addChildNode(palm)
            for i in 0..<4 {
                let fg = SCNNode(geometry: SCNCapsule(capRadius: 0.011, height: 0.075))
                fg.geometry?.materials = [glove]
                fg.eulerAngles = SCNVector3(-.pi / 2 + 0.35, 0, 0)
                fg.position = SCNVector3(-0.033 + Float(i) * 0.022, 0.004, -0.215)
                root.addChildNode(fg)
            }
            let th = SCNNode(geometry: SCNCapsule(capRadius: 0.012, height: 0.06))
            th.geometry?.materials = [glove]
            th.eulerAngles = SCNVector3(-.pi / 2, 0, side * 0.9)
            th.position = SCNVector3(side * -0.055, 0, -0.16)
            root.addChildNode(th)
            return root
        }
        let l = arm(side: 1)
        l.position = SCNVector3(-0.2, -0.17, -0.2)
        l.eulerAngles = SCNVector3(0.25, -0.35, 0.2)
        let r = arm(side: -1)
        r.position = SCNVector3(0.22, -0.2, -0.22)
        r.eulerAngles = SCNVector3(0.3, 0.4, -0.25)
        arms.addChildNode(l)
        arms.addChildNode(r)
        let fill = SCNLight()
        fill.type = .omni
        fill.intensity = 40
        fill.color = UIColor(red: 1, green: 0.85, blue: 0.75, alpha: 1)
        fill.attenuationEndDistance = 1.5
        let fn = SCNNode(); fn.light = fill; fn.position = SCNVector3(0, 0.1, 0)
        arms.addChildNode(fn)
        cameraNode.addChildNode(arms)
    }

    private func overlayPlane(_ w: CGFloat, _ h: CGFloat, _ img: UIImage, _ order: Int) -> SCNNode {
        let p = SCNPlane(width: w, height: h)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.black
        m.emission.contents = img
        m.blendMode = .add
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        p.materials = [m]
        let n = SCNNode(geometry: p)
        n.renderingOrder = order
        return n
    }

    private func buildCinematic() {
        // قرص الشمس البعيد
        let sd = overlayPlane(1, 1, Procedural.softDot(size: 128), -250)
        sd.constraints = [SCNBillboardConstraint()]
        sd.geometry?.firstMaterial?.emission.intensity = 6
        sunDisk.addChildNode(sd)
        scene.rootNode.addChildNode(sunDisk)

        // عدسة أنامورفية: خط أفقي طويل + أشباح على المحور
        flareRoot.position = SCNVector3(0, 0, -1)
        cameraNode.addChildNode(flareRoot)
        let streak = overlayPlane(3.2, 0.05, Grade.streak(), 3000)
        streakFlare.addChildNode(streak)
        flareRoot.addChildNode(streakFlare)
        let ghosts: [(Float, CGFloat, UIColor)] = [
            (0.45, 0.10, UIColor(red: 0.4, green: 0.6, blue: 1, alpha: 1)),
            (-0.25, 0.16, UIColor(red: 0.5, green: 0.9, blue: 0.8, alpha: 1)),
            (-0.7, 0.07, UIColor(red: 1, green: 0.6, blue: 0.4, alpha: 1)),
            (-1.15, 0.22, UIColor(red: 0.45, green: 0.55, blue: 1, alpha: 1))
        ]
        for g in ghosts {
            let n = overlayPlane(g.1, g.1, Grade.ring(), 3001)
            n.geometry?.firstMaterial?.multiply.contents = g.2
            n.geometry?.firstMaterial?.emission.intensity = 0
            flareRoot.addChildNode(n)
            flareNodes.append((n, g.0))
        }
        // وهج زجاج الخوذة (انعكاس منتشر يتبع اتجاه الشمس)
        let vg = overlayPlane(1.6, 1.6, Procedural.softDot(size: 128), 3002)
        visorGlare.addChildNode(vg)
        flareRoot.addChildNode(visorGlare)

        // حبيبات فيلم خفيفة
        let gp = SCNPlane(width: 4, height: 4)
        grainMat.lightingModel = .constant
        grainMat.diffuse.contents = UIColor.black
        grainMat.emission.contents = Grade.grain()
        grainMat.emission.wrapS = .repeat
        grainMat.emission.wrapT = .repeat
        grainMat.blendMode = .add
        grainMat.transparency = 0.03
        grainMat.readsFromDepthBuffer = false
        grainMat.writesToDepthBuffer = false
        gp.materials = [grainMat]
        grain.geometry = gp
        grain.position = SCNVector3(0, 0, -0.9)
        grain.renderingOrder = 3100
        // الحبيبات معطّلة: ظهرت كتلًا خشنة تغطي الصورة
    }

    private func updateCinematic(sim: Simulation, dt: Double, glow: Float) {
        // اتجاه الشمس (عكس اتجاه الضوء)
        let lightDir = sun.presentation.simdWorldFront
        let toSun = -simd_normalize(lightDir)
        let camPos = cameraNode.presentation.simdWorldPosition
        sunDisk.simdPosition = camPos + toSun * 60_000
        sunDisk.scale = SCNVector3(2600, 2600, 2600)
        sunDisk.opacity = CGFloat(max(0, sunFactor * 1.2 - 0.2))

        let d = cameraNode.presentation.simdConvertVector(toSun, from: nil)
        let facing = max(0, -d.z)
        let vis = sunFactor * powf(facing, 2)
        if d.z < -0.05 {
            let sx = d.x / -d.z, sy = d.y / -d.z
            let fov = Float((cameraNode.camera?.fieldOfView ?? 70) * .pi / 180)
            let scale = 1 / tanf(fov / 2)
            let px = sx, py = sy
            let onScreen = max(0, 1 - max(abs(px * scale) - 1, 0) * 2)
            let a = vis * onScreen
            streakFlare.position = SCNVector3(px, py, 0)
            streakFlare.childNodes.first?.geometry?.firstMaterial?.emission.intensity = CGFloat(a * 1.3)
            for (n, t) in flareNodes {
                n.position = SCNVector3(px * t, py * t, 0)
                n.geometry?.firstMaterial?.emission.intensity = CGFloat(a * 0.35)
            }
        } else {
            streakFlare.childNodes.first?.geometry?.firstMaterial?.emission.intensity = 0
            for (n, _) in flareNodes { n.geometry?.firstMaterial?.emission.intensity = 0 }
        }
        // انعكاس على الزجاج: قوي عند مواجهة الشمس، وحافة خفيفة عند الابتعاد
        let gx = max(-0.9, min(0.9, d.x)) * 0.6, gy = max(-0.9, min(0.9, d.y)) * 0.6
        visorGlare.position = SCNVector3(gx, gy, 0)
        let glare = firstPerson ? (sunFactor * (0.06 + 0.5 * powf(facing, 3))) : 0
        visorGlare.childNodes.first?.geometry?.firstMaterial?.emission.intensity = CGFloat(glare)
        visorGlare.childNodes.first?.geometry?.firstMaterial?.emission.contents = UIColor(red: 1, green: 0.92, blue: 0.8, alpha: 1)
        visorGlare.childNodes.first?.geometry?.firstMaterial?.multiply.contents = Procedural.softDot(size: 128)

        // الحبيبات تتحرك كل إطار
        let o = Float.random(in: 0...1), p = Float.random(in: 0...1)
        grainMat.emission.contentsTransform = SCNMatrix4Translate(SCNMatrix4MakeScale(3, 3, 1), o, p, 0)

        // جدول الألوان حسب الطبقة
        let z = sim.z
        var key = 0
        if z > 60_000 { key = 0 }          // فضاء: محايد بارد
        else if z > 0 { key = 1 }          // فوق الغيوم: كريمي دافئ
        else if z > -35_000 { key = 2 }    // NH₄SH: بني
        else if z > -150_000 { key = 3 }   // الماء: أزرق فولاذي
        else if z > -1_000_000 { key = 4 } // الأعماق: بني داكن
        else { key = 5 }                   // الداخل: توهج
        let grs = JupiterModel.shared.grsEllipse(x: sim.x, y: sim.y) < 1 && z > -5_000 && z < 60_000
        if grs && key == 1 { key = 6 }
        if key != gradeKey {
            gradeKey = key
            let t: [SIMD3<Float>] = [
                SIMD3(0.95, 0.98, 1.05), SIMD3(1.05, 0.98, 0.88), SIMD3(1.0, 0.88, 0.74),
                SIMD3(0.84, 0.93, 1.06), SIMD3(0.95, 0.82, 0.70), SIMD3(1.0, 0.9, 0.85), SIMD3(1.08, 0.9, 0.82)
            ]
            let sat: [Float] = [0.95, 1.0, 0.95, 0.85, 0.8, 0.9, 1.05]
            // تدرّج لوني بسيط عبر التشبع والتعريض (جدول LUT ثلاثي الأبعاد أفسد الألوان على المحاكي)
            cameraNode.camera?.saturation = CGFloat(sat[key])
            let tk = t[key]
            _ = tk
        }
    }
}

/// أدوات الدرجة اللونية والعدسة (تُولَّد إجرائيًا).
enum Grade {
    /// جدول ألوان ثلاثي الأبعاد 16³ بصيغة SceneKit (عرض 16 × ارتفاع 256): منحنى فيلمي شبيه بـACES + لون + رفع السواد.
    static func lut(tint: SIMD3<Float>, lift: Float, sat: Float) -> UIImage {
        let n = 16
        let w = n, h = n * n
        var px = [UInt8](repeating: 255, count: w * h * 4)
        func aces(_ x: Float) -> Float {
            // منحنى Narkowicz المختصر، مع إعادة تطبيع لأن المدخل مُحوَّل نغميًا مسبقًا
            let v = x * 1.35
            let y = (v * (2.51 * v + 0.03)) / (v * (2.43 * v + 0.59) + 0.14)
            let n1: Float = 1.35
            let m = (n1 * (2.51 * n1 + 0.03)) / (n1 * (2.43 * n1 + 0.59) + 0.14)
            return min(1, max(0, y / m))
        }
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    var c = SIMD3<Float>(Float(r), Float(g), Float(b)) / Float(n - 1)
                    let l = simd_dot(c, SIMD3(0.2126, 0.7152, 0.0722))
                    c = SIMD3(repeating: l) + (c - SIMD3(repeating: l)) * sat
                    c = c * tint
                    c = SIMD3(aces(c.x), aces(c.y), aces(c.z))
                    c = SIMD3(repeating: lift) + c * (1 - lift)
                    let i = ((b * n + g) * w + r) * 4
                    px[i] = UInt8(max(0, min(255, c.x * 255)))
                    px[i + 1] = UInt8(max(0, min(255, c.y * 255)))
                    px[i + 2] = UInt8(max(0, min(255, c.z * 255)))
                }
            }
        }
        return image(px, w, h)
    }

    static func streak() -> UIImage {
        let w = 256, h = 16
        var px = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let u = abs(Float(x) / Float(w - 1) * 2 - 1)
                let v = abs(Float(y) / Float(h - 1) * 2 - 1)
                let a = powf(max(0, 1 - u), 2.2) * expf(-v * v * 6)
                let i = (y * w + x) * 4
                px[i] = UInt8(150 * a); px[i + 1] = UInt8(190 * a); px[i + 2] = UInt8(255 * a); px[i + 3] = 255
            }
        }
        return image(px, w, h)
    }

    static func ring() -> UIImage {
        let s = 64
        var px = [UInt8](repeating: 0, count: s * s * 4)
        for y in 0..<s {
            for x in 0..<s {
                let dx = Float(x) / Float(s - 1) * 2 - 1, dy = Float(y) / Float(s - 1) * 2 - 1
                let r = sqrtf(dx * dx + dy * dy)
                let a = r > 1 ? 0 : (0.25 + 0.75 * powf(r, 4)) * (1 - powf(r, 12))
                let i = (y * s + x) * 4
                px[i] = UInt8(255 * a); px[i + 1] = UInt8(255 * a); px[i + 2] = UInt8(255 * a); px[i + 3] = 255
            }
        }
        return image(px, s, s)
    }

    static func grain() -> UIImage {
        let s = 256
        var px = [UInt8](repeating: 0, count: s * s * 4)
        var g = SystemRandomNumberGenerator()
        for i in 0..<(s * s) {
            let v = UInt8.random(in: 0...255, using: &g)
            px[i * 4] = v; px[i * 4 + 1] = v; px[i * 4 + 2] = v; px[i * 4 + 3] = 255
        }
        return image(px, s, s)
    }

    private static func image(_ px: [UInt8], _ w: Int, _ h: Int) -> UIImage {
        let data = Data(px) as CFData
        let provider = CGDataProvider(data: data)!
        let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                         space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return UIImage(cgImage: cg)
    }
}
