import SceneKit
import SpriteKit
import SwiftUI

// Prova temporanea: SceneKit (3D con bagliore) e SpriteKit (2D con particelle) nel simulatore della build.
struct RenderSpike: View {
    var body: some View {
        HStack(spacing: 0) {
            SpikeSceneView()
            SpriteView(scene: SpikeSpriteScene(size: CGSize(width: 400, height: 400)), options: [.ignoresSiblingOrder])
        }
        .overlay(alignment: .bottomLeading) {
            Circle().fill(.white.opacity(0.25)).frame(width: 110, height: 110).padding(24)
        }
        .ignoresSafeArea()
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear { Orientation.lock(.landscape) }
    }
}

private struct SpikeSceneView: UIViewRepresentable {
    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.scene = Self.makeScene()
        v.antialiasingMode = .multisampling4X
        v.preferredFramesPerSecond = 60
        v.rendersContinuously = true
        v.isPlaying = true
        v.backgroundColor = .black
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {}

    static func makeScene() -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = UIColor(red: 0.01, green: 0.01, blue: 0.05, alpha: 1)

        let floor = SCNPlane(width: 40, height: 24)
        let fm = SCNMaterial()
        fm.lightingModel = .constant
        fm.diffuse.contents = gridImage()
        floor.materials = [fm]
        let floorNode = SCNNode(geometry: floor)
        floorNode.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(floorNode)

        func wall(_ x: Float, _ z: Float, _ w: CGFloat, _ d: CGFloat, _ color: UIColor) {
            let box = SCNBox(width: w, height: 1.2, length: d, chamferRadius: 0.05)
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = color.withAlphaComponent(0.55)
            m.emission.contents = color
            m.isDoubleSided = true
            box.materials = [m]
            let n = SCNNode(geometry: box)
            n.position = SCNVector3(x, 0.6, z)
            scene.rootNode.addChildNode(n)
        }
        wall(-6, 2, 0.15, 10, .cyan)
        wall(-1, -3, 10, 0.15, .cyan)
        wall(5, 4, 0.15, 8, .orange)
        wall(1, 8, 8, 0.15, .orange)

        let ball = SCNSphere(radius: 1.2)
        let bm = SCNMaterial()
        bm.lightingModel = .physicallyBased
        bm.diffuse.contents = UIColor.white
        bm.metalness.contents = 0.1
        bm.roughness.contents = 0.35
        ball.materials = [bm]
        let ballNode = SCNNode(geometry: ball)
        ballNode.position = SCNVector3(2, 1.2, 0)
        ballNode.castsShadow = true
        scene.rootNode.addChildNode(ballNode)
        ballNode.runAction(.repeatForever(.sequence([.moveBy(x: 0, y: 2, z: 0, duration: 0.6), .moveBy(x: 0, y: -2, z: 0, duration: 0.6)])))

        let sun = SCNLight()
        sun.type = .directional
        sun.castsShadow = true
        sun.shadowMode = .deferred
        sun.shadowColor = UIColor.black.withAlphaComponent(0.6)
        sun.intensity = 1200
        let sunNode = SCNNode()
        sunNode.light = sun
        sunNode.eulerAngles = SCNVector3(-1.0, 0.4, 0)
        scene.rootNode.addChildNode(sunNode)
        let amb = SCNLight()
        amb.type = .ambient
        amb.intensity = 300
        let ambNode = SCNNode()
        ambNode.light = amb
        scene.rootNode.addChildNode(ambNode)

        let cam = SCNCamera()
        cam.wantsHDR = true
        cam.bloomIntensity = 1.5
        cam.bloomThreshold = 0.5
        cam.bloomBlurRadius = 10
        cam.fieldOfView = 55
        cam.zFar = 200
        let camNode = SCNNode()
        camNode.camera = cam
        camNode.position = SCNVector3(0, 18, 16)
        camNode.look(at: SCNVector3(0, 0, 1))
        scene.rootNode.addChildNode(camNode)
        return scene
    }

    static func gridImage() -> UIImage {
        let size = CGSize(width: 1024, height: 614)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor(red: 0.02, green: 0.03, blue: 0.08, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.1, green: 0.5, blue: 1, alpha: 0.5).setStroke()
            let step: CGFloat = 25.6
            let path = UIBezierPath()
            var x: CGFloat = 0
            while x <= size.width { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)); x += step }
            var y: CGFloat = 0
            while y <= size.height { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)); y += step }
            path.lineWidth = 1.5
            path.stroke()
        }
    }
}

private final class SpikeSpriteScene: SKScene {
    override func didMove(to view: SKView) {
        scaleMode = .resizeFill
        backgroundColor = UIColor(red: 0.05, green: 0.02, blue: 0.12, alpha: 1)
        anchorPoint = CGPoint(x: 0.5, y: 0.5)
        let glow = SKSpriteNode(texture: Self.glowTexture(UIColor.systemPink))
        glow.blendMode = .add
        glow.setScale(1.5)
        addChild(glow)
        let core = SKShapeNode(circleOfRadius: 30)
        core.fillColor = .white
        core.strokeColor = .systemPink
        core.lineWidth = 4
        addChild(core)
        core.run(.repeatForever(.sequence([.scale(to: 1.2, duration: 0.4), .scale(to: 1, duration: 0.4)])))

        let sparks = SKEmitterNode()
        sparks.particleTexture = Self.glowTexture(.white)
        sparks.particleBirthRate = 120
        sparks.particleLifetime = 1.2
        sparks.particleSpeed = 180
        sparks.particleSpeedRange = 80
        sparks.emissionAngleRange = .pi * 2
        sparks.particleScale = 0.08
        sparks.particleScaleSpeed = -0.05
        sparks.particleAlphaSpeed = -0.8
        sparks.particleColor = .systemYellow
        sparks.particleColorBlendFactor = 1
        sparks.particleBlendMode = .add
        addChild(sparks)

        let label = SKLabelNode(text: "SpriteKit")
        label.fontName = "AvenirNext-Heavy"
        label.fontSize = 34
        label.position = CGPoint(x: 0, y: -120)
        addChild(label)
    }

    static func glowTexture(_ color: UIColor) -> SKTexture {
        let size = CGSize(width: 128, height: 128)
        let img = UIGraphicsImageRenderer(size: size).image { ctx in
            let colors = [color.withAlphaComponent(1).cgColor, color.withAlphaComponent(0).cgColor] as CFArray
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            ctx.cgContext.drawRadialGradient(g, startCenter: CGPoint(x: 64, y: 64), startRadius: 0,
                                             endCenter: CGPoint(x: 64, y: 64), endRadius: 64, options: [])
        }
        return SKTexture(image: img)
    }
}
