import SceneKit
import UIKit

// Scie di luce in 3D: arena al neon su un pavimento lucido che riflette tutto, vista dall'alto
// e un po' di lato. Ogni moto lascia un muro di luce semitrasparente; chi si schianta si sbriciola
// in cubetti luminosi. Coordinate: mezza cella = 25 cm, x a destra, z verso chi guarda.

final class TrailsScene: GameScene3D {
    static let colors = [UIColor(0, 225, 255), UIColor(255, 140, 20), UIColor(255, 60, 210), UIColor(150, 255, 60)]
    static func color(_ i: Int) -> UIColor { colors[i % colors.count] }
    static let cell: Float = 0.5

    private let feed: RTFeed
    private let seat: Int?
    private let frames = FrameDecoder<TrailsFrame>()
    private var bikes: [BikeNode] = []
    private var trails: [[SCNNode]] = []
    private var heads: [SCNNode] = []
    private var round = -1
    private var last: TrailsFrame?
    private var clock: Float = 0
    private let trailRoot = SCNNode()
    private var camBase = SCNVector3Zero

    init(feed: RTFeed, seat: Int?) {
        self.feed = feed
        self.seat = seat
        super.init()
        camera.camera?.projectionDirection = .horizontal
        camera.camera?.fieldOfView = 68
        camera.camera?.bloomThreshold = 0.8
        camera.camera?.bloomIntensity = 1.6
        camera.camera?.bloomBlurRadius = 16
        let pitch: Float = 1.08, dist: Float = 30
        camBase = SCNVector3(0, dist * sin(pitch), 0.9 + dist * cos(pitch))
        camera.position = camBase
        camera.eulerAngles = SCNVector3(-pitch, 0, 0)
        scene.background.contents = Tex.sky(top: UIColor(2, 2, 8), horizon: UIColor(10, 12, 40), bottom: UIColor(2, 2, 6))
        root.addChildNode(trailRoot)
        buildArena()
    }

    static func pos(_ x: Double, _ y: Double, _ h: Float = 0) -> SCNVector3 {
        SCNVector3((Float(x) + 0.5 - Float(TrailsC.cols) / 2) * cell, h, (Float(y) + 0.5 - Float(TrailsC.rows) / 2) * cell)
    }

    // MARK: - Arena

    private func buildArena() {
        let w = Float(TrailsC.cols) * Self.cell, h = Float(TrailsC.rows) * Self.cell
        // Pavimento lucido che riflette scie e moto
        let floor = SCNFloor()
        floor.reflectivity = 0.32
        floor.reflectionFalloffEnd = 2.5
        floor.reflectionResolutionScaleFactor = 0.6
        let fm = Mat.pbr(UIColor(4, 6, 14), metal: 0.2, rough: 0.35)
        floor.materials = [fm]
        root.addChildNode(SCNNode(geometry: floor))

        // Griglia luminosa
        let grid = SCNPlane(width: CGFloat(w), height: CGFloat(h))
        let gm = SCNMaterial()
        gm.lightingModel = .constant
        gm.diffuse.contents = UIColor.black
        gm.emission.contents = Self.gridTexture()
        gm.emission.intensity = 1.0
        gm.blendMode = .add
        gm.writesToDepthBuffer = false
        grid.materials = [gm]
        let gn = SCNNode(geometry: grid)
        gn.eulerAngles.x = -.pi / 2
        gn.position.y = 0.005
        root.addChildNode(gn)

        // Bordo: muri bassi al neon
        let edge = Mat.neon(UIColor(120, 200, 255), 2.2)
        let side = Mat.pbr(UIColor(10, 14, 30), metal: 0.8, rough: 0.3)
        let border: [(Float, Float, Float, Float)] = [(0, -h / 2 - 0.15, w + 0.6, 0.3), (0, h / 2 + 0.15, w + 0.6, 0.3),
                                                      (-w / 2 - 0.15, 0, 0.3, h), (w / 2 + 0.15, 0, 0.3, h)]
        for (x, z, bw, bd) in border {
            let box = SCNBox(width: CGFloat(bw), height: 0.5, length: CGFloat(bd), chamferRadius: 0.04)
            box.materials = [side]
            let n = SCNNode(geometry: box)
            n.position = SCNVector3(x, 0.25, z)
            root.addChildNode(n)
            let top = SCNBox(width: CGFloat(bw) + 0.02, height: 0.06, length: CGFloat(bd) + 0.02, chamferRadius: 0.02)
            top.materials = [edge]
            let tn = SCNNode(geometry: top)
            tn.position = SCNVector3(x, 0.52, z)
            root.addChildNode(tn)
        }
        // Torri luminose lontane, per dare profondità
        var rng = SplitMix(state: 21)
        for k in 0..<26 {
            let a = Float(k) / 26 * 2 * .pi
            let r = Float(28 + rng.range(0, 14))
            let height = CGFloat(3 + rng.range(0, 9))
            let tower = SCNBox(width: 1.2, height: height, length: 1.2, chamferRadius: 0)
            let c = Self.color(k)
            let tm = Mat.pbr(UIColor(8, 10, 22), metal: 0.8, rough: 0.3)
            tm.emission.contents = c.withAlphaComponent(0.6)
            tm.emission.intensity = 0.25
            tower.materials = [tm]
            let n = SCNNode(geometry: tower)
            n.position = SCNVector3(cos(a) * r, Float(height) / 2, sin(a) * r * 0.7 - 6)
            root.addChildNode(n)
            let cap = SCNBox(width: 1.25, height: 0.12, length: 1.25, chamferRadius: 0)
            cap.materials = [Mat.neon(c, 2.5)]
            let cn = SCNNode(geometry: cap)
            cn.position = SCNVector3(0, Float(height) / 2, 0)
            n.addChildNode(cn)
        }
        let amb = SCNLight()
        amb.type = .ambient
        amb.intensity = 260
        amb.color = UIColor(90, 110, 170)
        let an = SCNNode()
        an.light = amb
        root.addChildNode(an)
        let key = SCNLight()
        key.type = .directional
        key.intensity = 500
        let kn = SCNNode()
        kn.light = key
        kn.eulerAngles = SCNVector3(-1.1, 0.3, 0)
        root.addChildNode(kn)
        scene.lightingEnvironment.contents = Tex.environment(tint: UIColor(40, 80, 160))
    }

    // MARK: - Ogni immagine

    override func update(dt: Float) {
        clock += dt
        camera.position = camBase + shakeOffset(dt: dt)
        let fresh = frames.update(from: feed.buffer)
        guard let f = frames.cur else { return }
        if bikes.count != f.r.count {
            bikes.forEach { $0.root.removeFromParentNode() }
            bikes = f.r.indices.map { i -> BikeNode in
                let b = BikeNode(color: Self.color(i), me: i == seat)
                root.addChildNode(b.root)
                return b
            }
        }
        if f.id != round { resetTrails(f) }
        if fresh { events(f) }
        let a = frames.alpha()
        let p = frames.prev

        for (i, r) in f.r.enumerated() where i < bikes.count {
            let bike = bikes[i]
            let alive = r[4] > 0
            var x = r[0], y = r[1]
            if let p, p.id == f.id, i < p.r.count, alive {
                let px = p.r[i][0], py = p.r[i][1]
                if abs(px - x) + abs(py - y) < 3 { x = px + (x - px) * a; y = py + (y - py) * a }
            }
            bike.root.isHidden = !alive
            let wp = Self.pos(x, y)
            bike.root.position = wp
            let target = Float(-atan2(r[3], r[2]))
            bike.yaw += Float(angleDiff(Double(target), Double(bike.yaw))) * min(1, dt * 22)
            bike.model.eulerAngles.y = bike.yaw
            bike.boost(r[6] > 0, clock: clock)
            // Ultimo pezzo di scia: dall'ultimo angolo fino alla moto
            if i < f.c.count, i < heads.count {
                let pts = f.c[i]
                if pts.count >= 4 {
                    let cx = Double(pts[pts.count - 4]), cy = Double(pts[pts.count - 3])
                    let endX = alive ? x : Double(pts[pts.count - 2]), endY = alive ? y : Double(pts[pts.count - 1])
                    place(heads[i], from: (cx, cy), to: (endX, endY))
                }
            }
        }
    }

    private func resetTrails(_ f: TrailsFrame) {
        round = f.id
        trailRoot.childNodes.forEach { $0.removeFromParentNode() }
        trails = f.r.indices.map { _ in [] }
        heads = f.r.indices.map { i in
            let n = segmentNode(Self.color(i))
            trailRoot.addChildNode(n)
            return n
        }
        last = nil
    }

    private func segmentNode(_ color: UIColor) -> SCNNode {
        let n = SCNNode()
        let wall = SCNBox(width: 1, height: 0.42, length: 0.07, chamferRadius: 0)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color.withAlphaComponent(0.55)
        m.emission.contents = color
        m.emission.intensity = 0.9
        m.blendMode = .add
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        wall.materials = [m]
        let wn = SCNNode(geometry: wall)
        wn.position.y = 0.21
        n.addChildNode(wn)
        let top = SCNBox(width: 1, height: 0.045, length: 0.09, chamferRadius: 0)
        top.materials = [Mat.neon(color.mixed(.white, 0.5), 3.2)]
        let tn = SCNNode(geometry: top)
        tn.position.y = 0.43
        n.addChildNode(tn)
        return n
    }

    /// Mette un pezzo di scia tra due punti della griglia (sono sempre in orizzontale o in verticale).
    private func place(_ n: SCNNode, from a: (Double, Double), to b: (Double, Double)) {
        let pa = Self.pos(a.0, a.1), pb = Self.pos(b.0, b.1)
        let len = max(0.04, (pb - pa).length + 0.07)
        n.position = SCNVector3((pa.x + pb.x) / 2, 0, (pa.z + pb.z) / 2)
        n.eulerAngles.y = abs(pb.z - pa.z) > abs(pb.x - pa.x) ? .pi / 2 : 0
        n.scale = SCNVector3(len, 1, 1)
        n.isHidden = (pb - pa).length < 0.01
    }

    private func events(_ f: TrailsFrame) {
        defer { last = f }
        // Scie: aggiungo i pezzi finiti (tra due angoli)
        for (i, pts) in f.c.enumerated() where i < trails.count {
            let corners = pts.count / 2 - 1           // l'ultimo punto è la cella della moto
            while trails[i].count < corners - 1 {
                let k = trails[i].count
                let n = segmentNode(Self.color(i))
                place(n, from: (Double(pts[2 * k]), Double(pts[2 * k + 1])), to: (Double(pts[2 * k + 2]), Double(pts[2 * k + 3])))
                trailRoot.addChildNode(n)
                trails[i].append(n)
            }
        }
        guard let old = last, old.id == f.id else { return }
        announce(old.m, f.m)
        if let m = f.m, m != old.m, m.hasPrefix("Round") { Sound.shared.play(.pickup) }
        for i in f.r.indices where i < old.r.count {
            if old.r[i][4] > 0 && f.r[i][4] == 0 { crash(i, at: Self.pos(old.r[i][0], old.r[i][1], 0.3)) }
            if old.r[i][6] == 0 && f.r[i][6] > 0 {
                Sound.shared.play(.boost, volume: i == seat ? 0.8 : 0.35)
                FX.spawn(FX.burst(Self.color(i), count: 30, size: 0.25, life: 0.4, speed: 3), at: Self.pos(f.r[i][0], f.r[i][1], 0.3),
                         in: root, life: 1)
                if i == seat { onMain { Haptics.tap() } }
            }
            if i == seat, old.r[i][2] != f.r[i][2] || old.r[i][3] != f.r[i][3] { Sound.shared.play(.zap); onMain { Haptics.tap() } }
        }
        if old.k > 0 && f.k == 0 { onMain { Haptics.thump() } }
    }

    private func crash(_ i: Int, at p: SCNVector3) {
        let c = Self.color(i)
        let cubes = FX.burst(c, count: 160, size: 0.12, life: 1.4, speed: 5, image: Tex.confetti, gravity: true)
        cubes.particleAngularVelocity = 400
        cubes.particleAngularVelocityVariation = 300
        cubes.orientationMode = .free
        FX.spawn(cubes, at: p, in: root)
        FX.spawn(FX.burst(c.mixed(.white, 0.6), count: 80, size: 0.6, life: 0.5, speed: 6), at: p, in: root)
        FX.flash(c, at: p + SCNVector3(0, 1.5, 0), in: root, intensity: 3000, range: 10)
        shake(0.2)
        Sound.shared.play(.crash, volume: i == seat ? 1 : 0.6)
        if i == seat { onMain { Haptics.thump() } }
        // La scia di chi è fuori si spegne un po'
        if i < trails.count {
            for n in trails[i] { n.runAction(.fadeOpacity(to: 0.35, duration: 0.6)) }
            if i < heads.count { heads[i].runAction(.fadeOpacity(to: 0.35, duration: 0.6)) }
        }
    }

    static func gridTexture() -> UIImage {
        let px = 32
        return Tex.image(TrailsC.cols * px / 2, TrailsC.rows * px / 2) { ctx, s in
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(CGRect(origin: .zero, size: s))
            let step = CGFloat(px) / 2
            for k in 0...TrailsC.cols {
                let major = k % 8 == 0
                ctx.setFillColor(UIColor(40, 120, 255, major ? 0.55 : 0.22).cgColor)
                ctx.fill(CGRect(x: CGFloat(k) * step - (major ? 1.5 : 0.75), y: 0, width: major ? 3 : 1.5, height: s.height))
            }
            for k in 0...TrailsC.rows {
                let major = k % 6 == 0
                ctx.setFillColor(UIColor(40, 120, 255, major ? 0.55 : 0.22).cgColor)
                ctx.fill(CGRect(x: 0, y: CGFloat(k) * step - (major ? 1.5 : 0.75), width: s.width, height: major ? 3 : 1.5))
            }
        }
    }
}

// MARK: - Una moto di luce

private final class BikeNode {
    let root = SCNNode()
    let model = SCNNode()
    var yaw: Float = 0
    private let flame: SCNParticleSystem
    private let glow: SCNLight
    private let wheelMats: [SCNMaterial]

    init(color: UIColor, me: Bool) {
        flame = FX.system(color.mixed(.white, 0.3), size: 0.45, life: 0.25, speed: 5, rate: 0, spread: 10)
        glow = SCNLight()
        let rim = Mat.neon(color, 2.6)
        wheelMats = [rim]
        root.addChildNode(model)
        // Più grande del vero: vista da lontano deve leggersi come una moto, non come un puntino
        model.scale = SCNVector3(1.6, 1.6, 1.6)
        // Il muso sta sulla testa della scia (è lì che si scontra), il resto della moto dietro
        let chassis = SCNNode()
        chassis.position = SCNVector3(-0.45, 0, 0)
        model.addChildNode(chassis)
        let body = Mat.pbr(UIColor(14, 16, 26), metal: 0.85, rough: 0.2)
        let canopy = Mat.pbr(color.mixed(.black, 0.55), metal: 0.9, rough: 0.08)

        // Scocca bassa e lunga, ruote come anelli luminosi
        let shell = SCNNode(geometry: SCNCapsule(capRadius: 0.16, height: 1.1))
        shell.geometry?.materials = [body]
        shell.eulerAngles.z = .pi / 2
        shell.position = SCNVector3(0, 0.24, 0)
        shell.scale = SCNVector3(1, 1, 0.8)
        chassis.addChildNode(shell)
        let top = SCNNode(geometry: SCNCapsule(capRadius: 0.11, height: 0.5))
        top.geometry?.materials = [canopy]
        top.eulerAngles.z = .pi / 2
        top.position = SCNVector3(-0.05, 0.36, 0)
        chassis.addChildNode(top)
        let stripe = SCNNode(geometry: SCNBox(width: 1.0, height: 0.03, length: 0.27, chamferRadius: 0.01))
        stripe.geometry?.materials = [Mat.neon(color, 2.2)]
        stripe.position = SCNVector3(0, 0.22, 0)
        chassis.addChildNode(stripe)
        for x: Float in [-0.42, 0.42] {
            let ring = SCNNode(geometry: SCNTorus(ringRadius: 0.17, pipeRadius: 0.035))
            ring.geometry?.materials = [rim]
            ring.eulerAngles.x = .pi / 2
            ring.position = SCNVector3(x, 0.19, 0)
            chassis.addChildNode(ring)
            let disc = SCNNode(geometry: SCNCylinder(radius: 0.15, height: 0.1))
            disc.geometry?.materials = [body]
            disc.eulerAngles.x = .pi / 2
            disc.position = ring.position
            chassis.addChildNode(disc)
        }
        let tail = SCNNode()
        tail.position = SCNVector3(-0.62, 0.22, 0)
        flame.emittingDirection = SCNVector3(-1, 0, 0)
        tail.addParticleSystem(flame)
        chassis.addChildNode(tail)

        // Pozza di luce colorata sotto la moto
        glow.type = .omni
        glow.color = color
        glow.intensity = 480
        glow.attenuationStartDistance = 0.2
        glow.attenuationEndDistance = 2.2
        let gn = SCNNode()
        gn.light = glow
        gn.position = SCNVector3(0, 0.6, 0)
        root.addChildNode(gn)

        if me {
            let arrow = Tag3D.node("TU", color: color.mixed(.black, 0.35), me: true, height: 0.9)
            arrow.position = SCNVector3(0, 1.9, 0)
            root.addChildNode(arrow)
        }
    }

    func boost(_ on: Bool, clock: Float) {
        flame.birthRate = on ? 260 : 0
        glow.intensity = on ? 900 : 480
        wheelMats.forEach { $0.emission.intensity = on ? 4 : 2.6 }
    }
}
