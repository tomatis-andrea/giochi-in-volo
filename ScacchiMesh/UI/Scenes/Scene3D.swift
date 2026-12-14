import SceneKit
import SwiftUI
import UIKit

// Base comune dei giochi disegnati in 3D (SceneKit): scena, telecamera con bagliore,
// vista a schermo intero, materiali, texture disegnate al volo, particelle e scritte.

/// Scena 3D di un gioco. I nodi si costruiscono una volta; poi `update` li sposta a ogni immagine
/// (fino a 120 al secondo) sul thread del disegno, leggendo le ultime scene arrivate dall'host.
class GameScene3D: NSObject, SCNSceneRendererDelegate {
    let scene = SCNScene()
    let camera = SCNNode()
    var root: SCNNode { scene.rootNode }
    /// Larghezza / altezza della vista (per inquadrare il campo), aggiornata da `GameSCNView`.
    var aspect: Float = 2.16
    private var lastTime: TimeInterval = 0
    private var shakeLeft: Float = 0
    private var shakePhase: Float = 0

    override init() {
        super.init()
        let cam = SCNCamera()
        cam.wantsHDR = true
        // Esposizione fissa: quella automatica scuriva le scene chiare (il bianco delle scritte diventava grigio)
        // e cambiava luce da sola a ogni esplosione
        cam.wantsExposureAdaptation = false
        cam.bloomIntensity = 1.1
        cam.bloomThreshold = 0.85
        cam.bloomBlurRadius = 14
        cam.vignettingIntensity = 0.45
        cam.vignettingPower = 1.1
        cam.zNear = 0.1
        cam.zFar = 400
        camera.camera = cam
        root.addChildNode(camera)
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let dt = lastTime == 0 ? 1.0 / 60 : min(0.05, max(0.0005, time - lastTime))
        lastTime = time
        update(dt: Float(dt))
    }

    /// Da sovrascrivere: aggiorna i nodi (dt in secondi).
    func update(dt: Float) {}

    /// Fa tremare la telecamera (gol, esplosioni): l'ampiezza è in metri e si spegne da sola.
    func shake(_ amount: Float) { shakeLeft = max(shakeLeft, amount) }

    func shakeOffset(dt: Float) -> SCNVector3 {
        guard shakeLeft > 0.002 else { return SCNVector3Zero }
        shakeLeft *= exp(-dt * 4.5)
        shakePhase += dt * 47
        return SCNVector3(sin(shakePhase * 1.31) * shakeLeft, cos(shakePhase * 1.73) * shakeLeft * 0.8, 0)
    }

    /// Vibrazioni e suoni partono dal thread principale.
    func onMain(_ f: @escaping () -> Void) { DispatchQueue.main.async(execute: f) }

    /// Bip del conto alla rovescia, «VIA!» e fischio finale, quando cambia il messaggio grande.
    func announce(_ old: String?, _ new: String?) {
        guard let new, new != old else { return }
        if ["1", "2", "3"].contains(new) { Sound.shared.play(.beep) }
        else if new == "VIA!" { Sound.shared.play(.go) }
        else if new.hasPrefix("Vince") || new == "Fine!" { Sound.shared.play(.whistle) }
    }
}

/// Contenitore che tiene viva la scena per tutta la partita (SwiftUI ricrea spesso le viste).
final class SceneBox: ObservableObject {
    let game: GameScene3D?
    init(_ game: GameScene3D?) { self.game = game }
}

/// Vista SceneKit a schermo intero. Il consumo lo decide `GameSCNView.applyPower()`.
struct SceneHost: UIViewRepresentable {
    let game: GameScene3D

    func makeUIView(context: Context) -> SCNView {
        let v = GameSCNView(frame: .zero)
        v.game = game
        v.scene = game.scene
        v.pointOfView = game.camera
        v.delegate = game
        v.backgroundColor = .black
        v.applyPower()
        v.isUserInteractionEnabled = false
        // Prima prepara materiali e forme in sottofondo (niente scatti al primo disegno), poi compare
        v.alpha = 0
        v.prepare([game.scene]) { _ in
            DispatchQueue.main.async {
                v.ready = true
                v.applyPower()
                UIView.animate(withDuration: 0.35) { v.alpha = 1 }
            }
        }
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {}

    static func dismantleUIView(_ v: SCNView, coordinator: ()) {
        (v as? GameSCNView)?.ready = false
        v.isPlaying = false
        v.delegate = nil
    }
}

/// Vista SceneKit che comunica alla scena le proporzioni dello schermo.
final class GameSCNView: SCNView {
    weak var game: GameScene3D?
    /// Materiali pronti: si può iniziare a disegnare.
    var ready = false
    private var gameBloom: CGFloat?

    override init(frame: CGRect, options: [String: Any]? = nil) {
        super.init(frame: frame, options: options)
        let nc = NotificationCenter.default
        for name in [UIApplication.willResignActiveNotification, UIApplication.didBecomeActiveNotification,
                     Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            nc.addObserver(self, selector: #selector(powerChanged), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func powerChanged() { DispatchQueue.main.async { self.applyPower() } }

    /// Batteria prima di tutto. Le scene arrivano 30 volte al secondo: 60 immagini bastano per un movimento
    /// fluido. Con il risparmio energetico o il telefono caldo si scende a 30, senza antialiasing né bagliore.
    /// Con l'app in sottofondo non si disegna niente.
    func applyPower() {
        let active = UIApplication.shared.applicationState != .background
            && UIApplication.shared.applicationState != .inactive
        let info = ProcessInfo.processInfo
        let saving = info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical
        preferredFramesPerSecond = saving ? 30 : 60
        antialiasingMode = saving ? .none : .multisampling2X
        if let cam = game?.camera.camera {
            if gameBloom == nil { gameBloom = cam.bloomIntensity }   // ogni gioco ha il suo bagliore
            cam.bloomIntensity = saving ? 0 : gameBloom ?? 1
        }
        let run = ready && active
        rendersContinuously = run
        isPlaying = run
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.height > 0 { game?.aspect = Float(bounds.width / bounds.height) }
    }
}

// MARK: - Calcoli

extension SCNVector3 {
    static func + (a: SCNVector3, b: SCNVector3) -> SCNVector3 { SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z) }
    static func - (a: SCNVector3, b: SCNVector3) -> SCNVector3 { SCNVector3(a.x - b.x, a.y - b.y, a.z - b.z) }
    static func * (a: SCNVector3, k: Float) -> SCNVector3 { SCNVector3(a.x * k, a.y * k, a.z * k) }
    var length: Float { (x * x + y * y + z * z).squareRoot() }
}

func lerpf(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func clampf(_ v: Float, _ lo: Float, _ hi: Float) -> Float { min(hi, max(lo, v)) }

/// Avvicinamento dolce che non dipende dalle immagini al secondo (rate più alto = più svelto).
func approach(_ cur: Float, _ target: Float, rate: Float, dt: Float) -> Float {
    cur + (target - cur) * (1 - exp(-rate * dt))
}

func lerpAngle(_ a: Double, _ b: Double, _ t: Double) -> Double { a + angleDiff(b, a) * t }

// MARK: - Materiali

enum Mat {
    static func pbr(_ color: UIColor, metal: CGFloat = 0.1, rough: CGFloat = 0.5) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.metalness.contents = metal
        m.roughness.contents = rough
        return m
    }

    /// Luce al neon: non risente delle luci e, sopra 1, fa il bagliore.
    static func neon(_ color: UIColor, _ strength: CGFloat = 2) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.black
        m.emission.contents = color
        m.emission.intensity = strength
        return m
    }

    /// Immagine senza luci (cartelloni, pubblico, scritte).
    static func flat(_ image: Any, intensity: CGFloat = 1, repeatX: Float = 1, repeatY: Float = 1) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.diffuse.intensity = intensity
        tile(m.diffuse, repeatX, repeatY)
        return m
    }

    static func tile(_ p: SCNMaterialProperty, _ x: Float, _ y: Float) {
        guard x != 1 || y != 1 else { return }
        p.wrapS = .repeat
        p.wrapT = .repeat
        p.contentsTransform = SCNMatrix4MakeScale(x, y, 1)
    }

    static func glass(_ color: UIColor, alpha: CGFloat) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color.withAlphaComponent(alpha)
        m.metalness.contents = 0.0
        m.roughness.contents = 0.08
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        return m
    }
}

extension UIColor {
    convenience init(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) {
        self.init(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
    }

    func mixed(_ o: UIColor, _ t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        o.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: a1 + (a2 - a1) * t)
    }
}

// MARK: - Texture disegnate al volo

enum Tex {
    static func image(_ w: Int, _ h: Int, opaque: Bool = false, _ draw: (CGContext, CGSize) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        let size = CGSize(width: w, height: h)
        return UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext, size) }
    }

    static func linear(_ ctx: CGContext, _ colors: [UIColor], from: CGPoint, to: CGPoint, locations: [CGFloat]? = nil) {
        guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map(\.cgColor) as CFArray,
                                 locations: locations) else { return }
        ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    static func radial(_ ctx: CGContext, _ colors: [UIColor], center: CGPoint, radius: CGFloat, locations: [CGFloat]? = nil) {
        guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map(\.cgColor) as CFArray,
                                 locations: locations) else { return }
        ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    /// Puntino luminoso sfumato: la base di quasi tutte le particelle.
    static let glow: UIImage = image(64, 64) { ctx, s in
        radial(ctx, [.white, UIColor(white: 1, alpha: 0.35), UIColor(white: 1, alpha: 0)],
               center: CGPoint(x: 32, y: 32), radius: 32, locations: [0, 0.35, 1])
    }

    /// Fumo morbido.
    static let smoke: UIImage = image(64, 64) { ctx, s in
        radial(ctx, [UIColor(white: 1, alpha: 0.55), UIColor(white: 1, alpha: 0.2), UIColor(white: 1, alpha: 0)],
               center: CGPoint(x: 32, y: 32), radius: 32, locations: [0, 0.5, 1])
    }

    /// Coriandolo rettangolare.
    static let confetti: UIImage = image(16, 10) { ctx, s in
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(origin: .zero, size: s))
    }

    /// Ombra tonda da mettere sotto gli oggetti.
    static let shadow: UIImage = image(128, 128) { ctx, s in
        radial(ctx, [UIColor(white: 0, alpha: 0.75), UIColor(white: 0, alpha: 0.35), UIColor(white: 0, alpha: 0)],
               center: CGPoint(x: 64, y: 64), radius: 64, locations: [0, 0.55, 1])
    }

    /// Anello luminoso (onde d'urto, piattaforme).
    static let ring: UIImage = image(128, 128) { ctx, s in
        ctx.setStrokeColor(UIColor.white.cgColor)
        for (w, a) in [(14.0, 0.25), (8.0, 0.5), (3.0, 1.0)] {
            ctx.setLineWidth(w)
            ctx.setStrokeColor(UIColor(white: 1, alpha: a).cgColor)
            ctx.strokeEllipse(in: CGRect(x: 10, y: 10, width: 108, height: 108))
        }
    }

    /// Cielo notturno sfumato per lo sfondo.
    static func sky(top: UIColor, horizon: UIColor, bottom: UIColor) -> UIImage {
        image(16, 512, opaque: true) { ctx, s in
            linear(ctx, [top, horizon, bottom], from: .zero, to: CGPoint(x: 0, y: s.height), locations: [0, 0.55, 1])
        }
    }

    /// Ambiente per i riflessi dei materiali lucidi: cielo scuro, una fascia chiara e qualche faro.
    static func environment(tint: UIColor) -> UIImage {
        image(512, 256, opaque: true) { ctx, s in
            linear(ctx, [UIColor(6, 8, 20), tint.mixed(.white, 0.35), UIColor(30, 34, 48), UIColor(4, 5, 10)],
                   from: .zero, to: CGPoint(x: 0, y: s.height), locations: [0, 0.42, 0.55, 1])
            for i in 0..<6 {
                let x = CGFloat(i) * s.width / 6 + 30
                radial(ctx, [.white, UIColor(white: 1, alpha: 0)], center: CGPoint(x: x, y: 70), radius: 26)
            }
        }
    }
}

// MARK: - Particelle

enum FX {
    /// Sistema di particelle sfumate; colore e grandezza si spengono nel corso della vita.
    static func system(_ color: UIColor, image: UIImage = Tex.glow, size: CGFloat, life: CGFloat, speed: CGFloat,
                       rate: CGFloat, spread: CGFloat = 180, additive: Bool = true, shrink: Bool = true) -> SCNParticleSystem {
        let p = SCNParticleSystem()
        p.particleImage = image
        p.particleColor = color
        p.particleSize = size
        p.particleSizeVariation = size * 0.4
        p.particleLifeSpan = life
        p.particleLifeSpanVariation = life * 0.35
        p.particleVelocity = speed
        p.particleVelocityVariation = speed * 0.45
        p.birthRate = rate
        p.spreadingAngle = spread
        p.blendMode = additive ? .additive : .alpha
        p.isLightingEnabled = false
        p.loops = true
        p.emittingDirection = SCNVector3(0, 1, 0)
        let fade = CAKeyframeAnimation()
        fade.values = [1.0, 0.85, 0.0]
        fade.keyTimes = [0, 0.4, 1]
        var controllers: [SCNParticleSystem.ParticleProperty: SCNParticlePropertyController] = [
            .opacity: SCNParticlePropertyController(animation: fade),
        ]
        if shrink {
            let sz = CAKeyframeAnimation()
            sz.values = [size, size * 0.8, size * 0.1]
            sz.keyTimes = [0, 0.3, 1]
            controllers[.size] = SCNParticlePropertyController(animation: sz)
        }
        p.propertyControllers = controllers
        return p
    }

    /// Esplosione: tante particelle in un colpo solo.
    static func burst(_ color: UIColor, count: CGFloat, size: CGFloat, life: CGFloat, speed: CGFloat,
                      image: UIImage = Tex.glow, additive: Bool = true, gravity: Bool = false, stretch: CGFloat = 0) -> SCNParticleSystem {
        let p = system(color, image: image, size: size, life: life, speed: speed, rate: count * 20, additive: additive)
        p.loops = false
        p.emissionDuration = 0.05
        p.birthLocation = .volume
        p.emitterShape = SCNSphere(radius: 0.05)
        p.birthDirection = .random
        p.dampingFactor = 1.2
        p.isAffectedByGravity = gravity
        p.stretchFactor = stretch
        return p
    }

    /// Coriandoli colorati che ricadono.
    static func confetti(_ colors: [UIColor], count: CGFloat) -> SCNParticleSystem {
        let p = burst(colors[0], count: count, size: 0.07, life: 3.2, speed: 9, image: Tex.confetti, additive: false, gravity: true)
        p.particleColorVariation = SCNVector4(0.08, 0.15, 0.25, 0)
        p.particleAngularVelocity = 500
        p.particleAngularVelocityVariation = 400
        p.dampingFactor = 1.6
        p.propertyControllers = [:]
        p.orientationMode = .free
        return p
    }

    /// Lancia un sistema una tantum in un punto della scena e lo toglie dopo `life` secondi.
    static func spawn(_ system: SCNParticleSystem, at p: SCNVector3, in root: SCNNode, life: TimeInterval = 3.5) {
        let n = SCNNode()
        n.position = p
        n.addParticleSystem(system)
        root.addChildNode(n)
        n.runAction(.sequence([.wait(duration: life), .removeFromParentNode()]))
    }

    /// Lampo di luce colorata che si spegne (gol, esplosioni).
    static func flash(_ color: UIColor, at p: SCNVector3, in root: SCNNode, intensity: CGFloat = 4000, range: CGFloat = 12) {
        let light = SCNLight()
        light.type = .omni
        light.color = color
        light.intensity = intensity
        light.attenuationStartDistance = 0
        light.attenuationEndDistance = range
        let n = SCNNode()
        n.light = light
        n.position = p
        root.addChildNode(n)
        n.runAction(.sequence([
            .customAction(duration: 0.8) { node, t in node.light?.intensity = intensity * (1 - t / 0.8) },
            .removeFromParentNode(),
        ]))
    }
}

// MARK: - Scritte sopra i personaggi

enum Tag3D {
    static func image(_ text: String, color: UIColor, me: Bool) -> UIImage {
        let font = UIFont.systemFont(ofSize: 40, weight: .heavy)
        let str = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.white])
        let ts = str.size()
        let w = Int(ts.width + 40), h = me ? 90 : 64
        return Tex.image(w, h) { ctx, s in
            let pill = CGRect(x: 2, y: 2, width: s.width - 4, height: 60)
            let path = UIBezierPath(roundedRect: pill, cornerRadius: 30)
            ctx.setFillColor(color.withAlphaComponent(0.88).cgColor)
            ctx.addPath(path.cgPath)
            ctx.fillPath()
            if me {
                ctx.setStrokeColor(UIColor(255, 214, 10).cgColor)
                ctx.setLineWidth(4)
                ctx.addPath(path.cgPath)
                ctx.strokePath()
                ctx.setFillColor(UIColor(255, 214, 10).cgColor)
                ctx.move(to: CGPoint(x: s.width / 2 - 13, y: 66))
                ctx.addLine(to: CGPoint(x: s.width / 2 + 13, y: 66))
                ctx.addLine(to: CGPoint(x: s.width / 2, y: 86))
                ctx.fillPath()
            }
            UIGraphicsPushContext(ctx)
            str.draw(at: CGPoint(x: (s.width - ts.width) / 2, y: 32 - ts.height / 2))
            UIGraphicsPopContext()
        }
    }

    /// Cartellino col nome, sempre davanti a tutto e girato verso la telecamera.
    static func node(_ text: String, color: UIColor, me: Bool, height: CGFloat, billboard: Bool = true) -> SCNNode {
        let img = image(text, color: color, me: me)
        let plane = SCNPlane(width: height * img.size.width / img.size.height, height: height)
        let m = Mat.flat(img, intensity: 0.9)
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        plane.materials = [m]
        let n = SCNNode(geometry: plane)
        n.renderingOrder = 100
        if billboard { n.constraints = [SCNBillboardConstraint()] }
        return n
    }
}
