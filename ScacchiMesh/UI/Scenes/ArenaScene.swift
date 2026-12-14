import SceneKit
import UIKit

// Rissa in Arena in 3D: arena di giorno vista dall'alto e un po' di lato, telecamera che ti segue,
// personaggi fatti di forme semplici (ognuno riconoscibile), cespugli, casse, acqua, colpi luminosi,
// bombe ad arco, numeri dei danni, esplosioni e mira disegnata per terra.
// Coordinate: 1 tessera = 1 metro, x a destra, z verso chi guarda (la y del motore), y in alto.

final class ArenaScene: GameScene3D {
    static let kindColors = [UIColor(140, 90, 245), UIColor(225, 64, 52), UIColor(36, 168, 140), UIColor(255, 150, 30)]
    static let me = UIColor(60, 200, 255)
    static let enemy = UIColor(255, 64, 70)

    private let feed: RTFeed
    private let seat: Int?
    private let names: [String]
    private let controls: GameControls?
    private let frames = FrameDecoder<ArenaFrame>()
    private var brawlers: [BrawlerNode] = []
    private var shotNodes: [Int: SCNNode] = [:]
    private var markers: [Int: SCNNode] = [:]
    private var lastShotPos: [Int: SCNVector3] = [:]
    private var tileNodes: [Int: SCNNode] = [:]
    private var bushes: [(node: SCNNode, p: SCNVector3)] = []
    private var broken = Set<Int>()
    private var lastEvent = 0
    private var lastMessage: String?
    private var waterMat = SCNMaterial()
    private var camTarget = SCNVector3(0, 0, 0)
    private var clock: Float = 0
    private var labelCache: [String: UIImage] = [:]
    /// Numero dei danni ancora a schermo per ogni giocatore: i colpi ravvicinati si sommano lì.
    private var damageTags: [Int: (node: SCNNode, total: Int, time: CFTimeInterval)] = [:]
    private let aimLine = SCNNode()
    private let aimFan = SCNNode()
    private let fanShape = SCNNode()
    private let aimCircle = SCNNode()
    private var aimFans: [String: SCNGeometry] = [:]

    init(feed: RTFeed, seat: Int?, names: [String], controls: GameControls?) {
        self.feed = feed
        self.seat = seat
        self.names = names
        self.controls = controls
        super.init()
        camera.camera?.projectionDirection = .horizontal
        camera.camera?.fieldOfView = 58
        camera.camera?.bloomThreshold = 1.0
        camera.camera?.bloomIntensity = 0.9
        camera.camera?.vignettingIntensity = 0.3
        scene.background.contents = Tex.sky(top: UIColor(70, 150, 235), horizon: UIColor(170, 215, 250), bottom: UIColor(120, 170, 110))
        scene.lightingEnvironment.contents = Tex.environment(tint: UIColor(150, 200, 255))
        scene.lightingEnvironment.intensity = 1.0
        buildGround()
        buildTiles()
        buildDecor()
        buildAim()
        buildLights()
    }

    static func pos(_ x: Double, _ y: Double, _ h: Float = 0) -> SCNVector3 {
        SCNVector3(Float((x - ArenaMap.w / 2) / 100), h, Float((y - ArenaMap.h / 2) / 100))
    }

    private func add(_ g: SCNGeometry, _ p: SCNVector3, _ m: SCNMaterial? = nil, to parent: SCNNode? = nil) -> SCNNode {
        if let m { g.materials = [m] }
        let n = SCNNode(geometry: g)
        n.position = p
        (parent ?? root).addChildNode(n)
        return n
    }

    // MARK: - Arena

    private func buildGround() {
        let w = CGFloat(ArenaMap.cols), h = CGFloat(ArenaMap.rows)
        let floor = SCNPlane(width: w, height: h)
        let fm = Mat.pbr(.white, metal: 0, rough: 0.9)
        fm.diffuse.contents = Self.floorTexture()
        let fn = add(floor, SCNVector3(0, 0, 0), fm)
        fn.eulerAngles.x = -.pi / 2

        // Prato fuori dall'arena
        let outside = SCNPlane(width: 120, height: 90)
        let om = Mat.pbr(UIColor(84, 150, 74), metal: 0, rough: 1)
        om.diffuse.contents = Self.grassTexture()
        Mat.tile(om.diffuse, 30, 22)
        let on = add(outside, SCNVector3(0, -0.02, 0), om)
        on.eulerAngles.x = -.pi / 2

        // Recinto di pietra tutto intorno
        let stone = Mat.pbr(UIColor(150, 132, 120), metal: 0, rough: 0.85)
        let cap = Mat.pbr(UIColor(190, 172, 156), metal: 0, rough: 0.8)
        let fence = SCNNode()
        for c in -1...ArenaMap.cols {
            for r in [-1, ArenaMap.rows] { fenceBlock(c, r, stone, cap, fence) }
        }
        for r in 0..<ArenaMap.rows {
            for c in [-1, ArenaMap.cols] { fenceBlock(c, r, stone, cap, fence) }
        }
        root.addChildNode(fence.flattenedClone())
    }

    private func fenceBlock(_ c: Int, _ r: Int, _ m: SCNMaterial, _ cap: SCNMaterial, _ parent: SCNNode) {
        let p = Self.pos(ArenaMap.center(c, r).x, ArenaMap.center(c, r).y, 0.35)
        let b = add(SCNBox(width: 1, height: 0.7, length: 1, chamferRadius: 0.04), p, m, to: parent)
        b.castsShadow = true
        _ = add(SCNBox(width: 1.04, height: 0.1, length: 1.04, chamferRadius: 0.03), p + SCNVector3(0, 0.38, 0), cap, to: parent)
    }

    private func buildTiles() {
        let wallM = Mat.pbr(.white, metal: 0, rough: 0.8)
        wallM.diffuse.contents = Self.brickTexture()
        let wallTop = Mat.pbr(UIColor(236, 196, 150), metal: 0, rough: 0.75)
        let crateM = Mat.pbr(.white, metal: 0.05, rough: 0.7)
        crateM.diffuse.contents = Self.crateTexture()
        let leaf = Mat.pbr(.white, metal: 0, rough: 0.75)
        leaf.diffuse.contents = Self.leafTexture()
        waterMat = Mat.pbr(UIColor(70, 200, 240, 0.7), metal: 0.1, rough: 0.1)
        waterMat.diffuse.contents = Self.waterTexture()
        waterMat.transparency = 0.8
        waterMat.blendMode = .alpha
        let walls = SCNNode()
        var rng = SplitMix(state: 77)
        let map = ArenaMap()
        for r in 0..<ArenaMap.rows {
            for c in 0..<ArenaMap.cols {
                let center = ArenaMap.center(c, r)
                let i = r * ArenaMap.cols + c
                switch map.at(c, r) {
                case .wall:
                    let b = add(SCNBox(width: 1, height: 1.1, length: 1, chamferRadius: 0.05), Self.pos(center.x, center.y, 0.55), wallM, to: walls)
                    b.castsShadow = true
                    _ = add(SCNBox(width: 1.03, height: 0.12, length: 1.03, chamferRadius: 0.04), Self.pos(center.x, center.y, 1.12), wallTop, to: walls)
                case .crate:
                    let n = add(SCNBox(width: 0.88, height: 0.85, length: 0.88, chamferRadius: 0.05), Self.pos(center.x, center.y, 0.425), crateM)
                    n.castsShadow = true
                    tileNodes[i] = n
                case .bush:
                    let n = SCNNode()
                    n.position = Self.pos(center.x, center.y)
                    for k in 0..<4 {
                        let r0 = CGFloat(0.3 + rng.unit() * 0.12)
                        let s = add(SCNSphere(radius: r0), SCNVector3(Float(rng.range(-0.22, 0.22)), Float(r0) * 0.9 + Float(k % 2) * 0.12,
                                                                      Float(rng.range(-0.22, 0.22))), leaf, to: n)
                        s.castsShadow = true
                    }
                    root.addChildNode(n)
                    tileNodes[i] = n
                    bushes.append((n, n.position))
                case .water:
                    let wn = add(SCNPlane(width: 1, height: 1), Self.pos(center.x, center.y, 0.03), waterMat)
                    wn.eulerAngles.x = -.pi / 2
                case .floor:
                    break
                }
            }
        }
        root.addChildNode(walls.flattenedClone())
    }

    /// Alberi e sassi fuori dall'arena, per non vedere il vuoto ai bordi.
    private func buildDecor() {
        var rng = SplitMix(state: 31)
        let trunk = Mat.pbr(UIColor(120, 80, 50), metal: 0, rough: 0.9)
        let crown = Mat.pbr(UIColor(46, 140, 70), metal: 0, rough: 0.8)
        let crown2 = Mat.pbr(UIColor(70, 165, 80), metal: 0, rough: 0.8)
        let rock = Mat.pbr(UIColor(140, 140, 150), metal: 0, rough: 0.9)
        let decor = SCNNode()
        var placed = 0
        while placed < 70 {
            let x = Float(rng.range(-30, 30)), z = Float(rng.range(-20, 20))
            if abs(x) < 17.6 && abs(z) < 11.6 { continue }
            placed += 1
            if rng.next() % 4 == 0 {
                let s = CGFloat(0.3 + rng.unit() * 0.5)
                let n = add(SCNSphere(radius: s), SCNVector3(x, Float(s) * 0.5, z), rock, to: decor)
                n.scale = SCNVector3(1.3, 0.7, 1)
            } else {
                let h = Float(1.6 + rng.unit() * 1.4)
                _ = add(SCNCylinder(radius: 0.14, height: CGFloat(h * 0.5)), SCNVector3(x, h * 0.25, z), trunk, to: decor)
                let c = add(SCNCone(topRadius: 0, bottomRadius: CGFloat(0.7 + rng.unit() * 0.4), height: CGFloat(h)),
                            SCNVector3(x, h * 0.85, z), rng.next() % 2 == 0 ? crown : crown2, to: decor)
                c.castsShadow = true
            }
        }
        root.addChildNode(decor.flattenedClone())
    }

    private func buildLights() {
        let amb = SCNLight()
        amb.type = .ambient
        amb.color = UIColor(170, 190, 230)
        amb.intensity = 520
        let an = SCNNode()
        an.light = amb
        root.addChildNode(an)
        let sun = SCNLight()
        sun.type = .directional
        sun.intensity = 1250
        sun.color = UIColor(255, 244, 220)
        sun.castsShadow = true
        sun.shadowMode = .deferred
        sun.shadowColor = UIColor(20, 30, 60, 0.45)
        sun.shadowSampleCount = 12
        sun.shadowRadius = 3
        sun.shadowMapSize = CGSize(width: 2048, height: 2048)
        let sn = SCNNode()
        sn.light = sun
        sn.eulerAngles = SCNVector3(-1.0, 0.5, 0)
        root.addChildNode(sn)
    }

    // MARK: - Mira disegnata per terra

    private func buildAim() {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(white: 1, alpha: 0.32)
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        let line = SCNPlane(width: 1, height: 0.32)
        line.materials = [m]
        let ln = SCNNode(geometry: line)
        ln.eulerAngles.x = -.pi / 2
        ln.position = SCNVector3(0.5, 0, 0)
        aimLine.addChildNode(ln)
        // La forma del ventaglio è disegnata nel piano x-y: la stendo per terra
        fanShape.eulerAngles.x = -.pi / 2
        aimFan.addChildNode(fanShape)
        let ring = SCNPlane(width: 1, height: 1)
        let rm = Mat.flat(Tex.ring)
        rm.blendMode = .add
        rm.writesToDepthBuffer = false
        ring.materials = [rm]
        let rn = SCNNode(geometry: ring)
        rn.eulerAngles.x = -.pi / 2
        aimCircle.addChildNode(rn)
        for n in [aimLine, aimFan, aimCircle] {
            n.isHidden = true
            n.renderingOrder = 20
            root.addChildNode(n)
        }
    }

    private func fan(_ half: Double, _ len: CGFloat, color: UIColor) -> SCNGeometry {
        let key = "\(half)-\(len)-\(color.hash)"
        if let g = aimFans[key] { return g }
        let p = UIBezierPath()
        p.move(to: .zero)
        p.addArc(withCenter: .zero, radius: len, startAngle: CGFloat(-half), endAngle: CGFloat(half), clockwise: true)
        p.close()
        p.flatness = 0.02
        let s = SCNShape(path: p, extrusionDepth: 0.001)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color.withAlphaComponent(0.3)
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        s.materials = [m]
        aimFans[key] = s
        return s
    }

    private func updateAim(me: SCNVector3, kind: Int) {
        let st = controls?.aimState() ?? GameControls.AimState()
        let v = st.value
        let len = hypot(Double(v.dx), Double(v.dy))
        guard st.active, len > 0.2 else {
            aimLine.isHidden = true; aimFan.isHidden = true; aimCircle.isHidden = true
            return
        }
        let angle = atan2(Double(v.dy), Double(v.dx))
        let color = st.isSuper ? UIColor(255, 214, 10) : UIColor.white
        let base = SCNVector3(me.x, 0.04, me.z)
        aimLine.isHidden = true; aimFan.isHidden = true; aimCircle.isHidden = true
        func line(_ length: Float, _ width: Float) {
            aimLine.isHidden = false
            aimLine.position = base
            aimLine.eulerAngles.y = Float(-angle)
            aimLine.scale = SCNVector3(length, 1, width)
            (aimLine.childNodes.first?.geometry?.firstMaterial)?.diffuse.contents = color.withAlphaComponent(0.32)
        }
        func cone(_ half: Double, _ length: CGFloat) {
            aimFan.isHidden = false
            fanShape.geometry = fan(half, length, color: color)
            aimFan.position = base
            aimFan.eulerAngles = SCNVector3(0, Float(-angle), 0)
        }
        switch (kind, st.isSuper) {
        case (0, false): line(8.2, 1)
        case (0, true): cone(0.66, 9)
        case (1, false): cone(0.3, 5.6)
        case (1, true): line(6, 2.4)
        case (2, false): line(10.5, 0.8)
        case (2, true): line(15, 2)
        default:
            let power = min(1, len)
            let dist = Float(max(st.isSuper ? 260 : 220, 760 * power) / 100)
            let radius = Float(st.isSuper ? 2.7 : 1.3)
            line(dist, 0.5)
            aimCircle.isHidden = false
            aimCircle.position = SCNVector3(me.x + dist * Float(cos(angle)), 0.05, me.z + dist * Float(sin(angle)))
            aimCircle.scale = SCNVector3(radius * 2.2, 1, radius * 2.2)
            (aimCircle.childNodes.first?.geometry?.firstMaterial)?.multiply.contents = color
        }
    }

    // MARK: - Ogni immagine

    private func ensureBrawlers(_ f: ArenaFrame) {
        guard brawlers.count != f.b.count else { return }
        brawlers.forEach { $0.root.removeFromParentNode(); $0.hud.removeFromParentNode() }
        brawlers = f.b.indices.map { i -> BrawlerNode in
            let name = i < f.n ? (i < names.count ? names[i] : "G\(i + 1)") : ArenaC.botNames[(i - f.n) % ArenaC.botNames.count]
            let b = BrawlerNode(kind: Int(f.b[i][6]), name: name, me: i == seat)
            root.addChildNode(b.root)
            root.addChildNode(b.hud)
            return b
        }
    }

    override func update(dt: Float) {
        clock += dt
        let fresh = frames.update(from: feed.buffer)
        guard let f = frames.cur else { return }
        ensureBrawlers(f)
        if fresh { events(f) }
        let a = frames.alpha()
        let p = frames.prev

        var myPos: SCNVector3? = nil
        var myRaw: V2? = nil
        if let s = seat, s < f.b.count { myRaw = V2(f.b[s][0], f.b[s][1]) }
        for (i, b) in f.b.enumerated() where i < brawlers.count {
            let node = brawlers[i]
            if Int(b[6]) != node.kind { node.rebuild(kind: Int(b[6])) }
            let flags = Int(b[8])
            let alive = flags & 1 != 0
            var pos = V2(b[0], b[1])
            var facing = b[7]
            if let p, i < p.b.count, Int(p.b[i][8]) & 1 != 0, alive {
                let pp = V2(p.b[i][0], p.b[i][1])
                if pp.dist(pos) < 150 { pos = pp + (pos - pp) * a; facing = lerpAngle(p.b[i][7], b[7], a) }
            }
            // Nemici nel cespuglio: invisibili se non sono vicini e non si sono fatti scoprire
            var hidden = !alive
            if alive, i != seat, flags & 2 != 0, flags & 4 == 0, let me = myRaw, me.dist(pos) > ArenaC.bushSee { hidden = true }
            node.root.isHidden = hidden
            node.hud.isHidden = hidden
            if hidden { continue }
            let wp = Self.pos(pos.x, pos.y)
            let moved = SCNVector3(wp.x - node.root.position.x, 0, wp.z - node.root.position.z).length
            node.root.position = wp
            node.model.eulerAngles.y = Float(-facing)
            node.animate(dt: dt, moved: moved, clock: clock)
            node.model.opacity = i == seat && flags & 2 != 0 ? 0.55 : 1
            node.shield.isHidden = flags & 64 == 0
            node.superGlow.isHidden = flags & 32 == 0
            node.regen.birthRate = flags & 8 != 0 ? 14 : 0
            node.dashTrail.birthRate = flags & 16 != 0 ? 220 : 0
            node.setBars(hp: b[2] / max(1, b[3]), ammo: b[4], me: i == seat)
            node.hud.position = SCNVector3(wp.x, 1.75, wp.z)
            if i == seat { myPos = wp }
        }

        if fresh { updateShots(f) }
        moveShots(f, p, a)
        if fresh { updateBushes(f) }

        let t = clock * 0.06
        waterMat.diffuse.contentsTransform = SCNMatrix4MakeTranslation(t, t * 0.6, 0)

        if let me = myPos, let s = seat { updateAim(me: me, kind: Int(f.b[s][6])) } else {
            aimLine.isHidden = true; aimFan.isHidden = true; aimCircle.isHidden = true
        }
        updateCamera(dt: dt, focus: myPos ?? leaderPos(f))
    }

    private func leaderPos(_ f: ArenaFrame) -> SCNVector3 {
        let alive = f.b.filter { Int($0[8]) & 1 != 0 }
        guard let best = alive.max(by: { $0[9] < $1[9] }) else { return SCNVector3Zero }
        return Self.pos(best[0], best[1])
    }

    private func updateCamera(dt: Float, focus: SCNVector3) {
        let tx = clampf(focus.x, -10.5, 10.5)
        let tz = clampf(focus.z - 0.8, -7.5, 7.5)
        camTarget.x = approach(camTarget.x, tx, rate: 6, dt: dt)
        camTarget.z = approach(camTarget.z, tz, rate: 6, dt: dt)
        let pitch: Float = 0.98, dist: Float = 14.5
        camera.position = SCNVector3(camTarget.x, dist * sin(pitch), camTarget.z + dist * cos(pitch)) + shakeOffset(dt: dt)
        camera.eulerAngles = SCNVector3(-pitch, 0, 0)
    }

    // MARK: - Colpi

    private func updateShots(_ f: ArenaFrame) {
        var seen = Set<Int>()
        for s in f.s {
            let id = Int(s[0])
            seen.insert(id)
            guard shotNodes[id] == nil, let kind = ShotKind(rawValue: Int(s[1])) else { continue }
            let n = makeShot(kind)
            root.addChildNode(n)
            shotNodes[id] = n
            if kind.isLob {
                let marker = SCNNode(geometry: SCNPlane(width: 1, height: 1))
                let m = Mat.flat(Tex.ring)
                m.blendMode = .add
                m.multiply.contents = UIColor(255, 90, 60)
                m.writesToDepthBuffer = false
                marker.geometry?.materials = [m]
                marker.eulerAngles.x = -.pi / 2
                let r = Float(kind == .megaBomb ? 2.7 : 1.3) * 2.2
                marker.scale = SCNVector3(r, r, r)
                marker.position = Self.pos(s[4], s[5], 0.05)
                marker.opacity = 0
                marker.runAction(.fadeOpacity(to: 0.9, duration: 0.2))
                root.addChildNode(marker)
                markers[id] = marker
            }
        }
        for (id, n) in shotNodes where !seen.contains(id) {
            if let last = lastShotPos[id], markers[id] == nil {
                FX.spawn(FX.burst(UIColor(255, 240, 200), count: 10, size: 0.12, life: 0.25, speed: 2), at: last, in: root, life: 0.8)
            }
            n.removeFromParentNode()
            shotNodes[id] = nil
            lastShotPos[id] = nil
            markers[id]?.removeFromParentNode()
            markers[id] = nil
        }
    }

    private func moveShots(_ f: ArenaFrame, _ p: ArenaFrame?, _ a: Double) {
        var prev: [Int: [Double]] = [:]
        if let p { for s in p.s { prev[Int(s[0])] = s } }
        for s in f.s {
            let id = Int(s[0])
            guard let n = shotNodes[id], let kind = ShotKind(rawValue: Int(s[1])) else { continue }
            if kind.isLob {
                var t = s[6]
                if let ps = prev[id] { t = ps[6] + (s[6] - ps[6]) * a }
                let x = s[2] + (s[4] - s[2]) * t, y = s[3] + (s[5] - s[3]) * t
                let peak: Double = kind == .megaBomb ? 2.8 : 1.9
                let h = 0.6 + 4 * peak * t * (1 - t)
                n.position = Self.pos(x, y, Float(h))
                n.eulerAngles.z = Float(t * 8)
            } else {
                var x = s[2], y = s[3]
                if let ps = prev[id] { x = ps[2] + (s[2] - ps[2]) * a; y = ps[3] + (s[3] - ps[3]) * a }
                n.position = Self.pos(x, y, 0.55)
                n.eulerAngles.y = Float(-atan2(s[5], s[4]))
            }
            lastShotPos[id] = n.position
        }
    }

    private func makeShot(_ kind: ShotKind) -> SCNNode {
        let n = SCNNode()
        func trail(_ color: UIColor, _ size: CGFloat, _ rate: CGFloat) {
            let p = FX.system(color, size: size, life: 0.18, speed: 0, rate: rate)
            n.addParticleSystem(p)
        }
        switch kind {
        case .spark:
            _ = add(SCNSphere(radius: 0.11), SCNVector3Zero, Mat.neon(UIColor(255, 230, 110), 3.5), to: n)
            trail(UIColor(190, 120, 255), 0.22, 140)
        case .storm:
            _ = add(SCNSphere(radius: 0.13), SCNVector3Zero, Mat.neon(UIColor(255, 210, 255), 3.5), to: n)
            trail(UIColor(170, 90, 255), 0.28, 140)
        case .pellet:
            _ = add(SCNSphere(radius: 0.08), SCNVector3Zero, Mat.neon(UIColor(255, 170, 60), 3.5), to: n)
            trail(UIColor(255, 110, 40), 0.14, 90)
        case .needle:
            let c = add(SCNCapsule(capRadius: 0.05, height: 0.7), SCNVector3Zero, Mat.neon(UIColor(120, 255, 200), 4), to: n)
            c.eulerAngles.z = .pi / 2
            trail(UIColor(60, 230, 170), 0.16, 160)
        case .beam:
            let c = add(SCNCapsule(capRadius: 0.14, height: 1.6), SCNVector3Zero, Mat.neon(UIColor(255, 235, 235), 5), to: n)
            c.eulerAngles.z = .pi / 2
            trail(UIColor(255, 60, 90), 0.5, 260)
        case .bomb, .megaBomb:
            let r: CGFloat = kind == .megaBomb ? 0.3 : 0.17
            _ = add(SCNSphere(radius: r), SCNVector3Zero, Mat.pbr(UIColor(30, 30, 36), metal: 0.4, rough: 0.35), to: n)
            let spark = FX.system(UIColor(255, 200, 80), size: 0.18, life: 0.25, speed: 1.2, rate: 60)
            let fuse = SCNNode()
            fuse.position = SCNVector3(0, Float(r) + 0.05, 0)
            fuse.addParticleSystem(spark)
            n.addChildNode(fuse)
        }
        return n
    }

    // MARK: - Cespugli e casse rotte

    private func updateBushes(_ f: ArenaFrame) {
        for i in f.x where !broken.contains(i) {
            broken.insert(i)
            guard let n = tileNodes[i] else { continue }
            let isBush = bushes.contains { $0.node === n }
            let color = isBush ? UIColor(60, 170, 80) : UIColor(170, 110, 60)
            // Schegge grosse e poche: si leggono come pezzi di cassa o foglie, non come rumore
            let chips = FX.burst(color, count: 16, size: 0.32, life: 0.7, speed: 5, image: Tex.confetti, additive: false, gravity: true)
            chips.particleAngularVelocity = 400
            chips.particleAngularVelocityVariation = 300
            FX.spawn(chips, at: n.position + SCNVector3(0, 0.5, 0), in: root, life: 1.4)
            FX.spawn(FX.burst(UIColor(235, 225, 205, 0.5), count: 8, size: 0.9, life: 0.6, speed: 1.2, image: Tex.smoke, additive: false),
                     at: n.position + SCNVector3(0, 0.3, 0), in: root, life: 1.2)
            n.removeFromParentNode()
            bushes.removeAll { $0.node === n }
        }
        // Se sei in un cespuglio, quelli vicini diventano trasparenti
        guard let s = seat, s < f.b.count else { return }
        let me = Self.pos(f.b[s][0], f.b[s][1])
        let inBush = Int(f.b[s][8]) & 2 != 0
        for b in bushes {
            let near = inBush && b.p.distance(to: me) < 2.2
            b.node.opacity = near ? 0.4 : 1
        }
    }

    // MARK: - Eventi

    private func events(_ f: ArenaFrame) {
        defer { lastMessage = f.m }
        announce(lastMessage, f.m)
        var newest = lastEvent
        for e in f.e where Int(e[0]) > lastEvent {
            newest = max(newest, Int(e[0]))
            guard let type = ArenaEvent(rawValue: Int(e[1])) else { continue }
            let p = Self.pos(e[2], e[3], 0.6)
            let who = Int(e[5])
            switch type {
            case .hit:
                damageNumber(Int(e[4]), on: who, at: p)
                if who < brawlers.count { brawlers[who].flash = 0.14 }
                Sound.shared.play(.hit, volume: who == seat ? 1 : 0.55)
                FX.spawn(FX.burst(UIColor(255, 230, 180), count: 14, size: 0.14, life: 0.3, speed: 3), at: p, in: root, life: 0.8)
                if who == seat { shake(0.12); onMain { Haptics.tap() } }
            case .ko:
                let color = who < brawlers.count ? Self.kindColors[brawlers[who].kind % 4] : UIColor.white
                FX.spawn(FX.burst(color, count: 120, size: 0.35, life: 0.8, speed: 6), at: p, in: root)
                FX.spawn(FX.burst(UIColor(255, 214, 10), count: 40, size: 0.25, life: 1.2, speed: 4, image: Tex.confetti, additive: false, gravity: true),
                         at: p, in: root)
                floatingText("KO!", color: UIColor(255, 214, 10), at: p + SCNVector3(0, 1.4, 0), big: true)
                Sound.shared.play(.ko)
                if who == seat { onMain { Haptics.thump() } }
                if Int(e[4]) == seat, who != seat { onMain { Haptics.success() } }
            case .boom:
                let r = Float(e[4] / 100)
                FX.spawn(FX.burst(UIColor(255, 150, 40), count: CGFloat(80 + r * 60), size: CGFloat(0.5 + r * 0.2), life: 0.7,
                                  speed: CGFloat(3 + r * 3)), at: p, in: root)
                let smoke = FX.burst(UIColor(225, 215, 200, 0.55), count: 18, size: CGFloat(0.7 + r * 0.25), life: 1.0, speed: 1.6,
                                     image: Tex.smoke, additive: false)
                smoke.acceleration = SCNVector3(0, 1.4, 0)
                FX.spawn(smoke, at: p, in: root, life: 2.5)
                Sound.shared.play(.boom, volume: r > 2 ? 1 : 0.7)
                FX.flash(UIColor(255, 170, 70), at: p + SCNVector3(0, 1.2, 0), in: root, intensity: 1100, range: 3.5 + CGFloat(r) * 1.5)
                groundRing(at: Self.pos(e[2], e[3], 0.06), radius: r, color: UIColor(255, 160, 60))
                if let s = seat, s < f.b.count {
                    let d = Self.pos(f.b[s][0], f.b[s][1]).distance(to: p)
                    if d < 8 { shake(0.25 * (1 - d / 8) * (r > 2 ? 1.6 : 1)) }
                }
            case .smash:
                Sound.shared.play(.crash, volume: 0.45)
            case .shot:
                let k = Int(e[4])
                Sound.shared.play(k >= 10 ? .bigShot : .shot, volume: who == seat ? 0.9 : 0.4)
                if k >= 10 {
                    groundRing(at: Self.pos(e[2], e[3], 0.06), radius: 1.2, color: UIColor(255, 214, 10))
                    if who == seat { onMain { Haptics.thump() } }
                } else {
                    FX.spawn(FX.burst(UIColor(255, 240, 200), count: 8, size: 0.2, life: 0.15, speed: 2), at: p, in: root, life: 0.5)
                }
            case .heal:
                break
            case .superReady:
                groundRing(at: Self.pos(e[2], e[3], 0.06), radius: 1, color: UIColor(255, 214, 10))
                if who == seat { Sound.shared.play(.pickup); onMain { Haptics.success() } }
            }
        }
        lastEvent = newest
    }

    private func groundRing(at p: SCNVector3, radius: Float, color: UIColor) {
        let plane = SCNPlane(width: 1, height: 1)
        let m = Mat.flat(Tex.ring)
        m.blendMode = .add
        m.multiply.contents = color
        m.writesToDepthBuffer = false
        plane.materials = [m]
        let n = SCNNode(geometry: plane)
        n.eulerAngles.x = -.pi / 2
        n.position = p
        n.scale = SCNVector3(0.3, 0.3, 0.3)
        root.addChildNode(n)
        let s = CGFloat(radius * 2.4)
        n.runAction(.sequence([.group([.scale(to: s, duration: 0.35), .fadeOut(duration: 0.45)]), .removeFromParentNode()]))
    }

    /// Danno sopra chi l'ha preso. Più colpi in meno di mezzo secondo (i pallini di un colpo, una raffica)
    /// fanno crescere lo stesso numero invece di accavallarne tanti.
    private func damageNumber(_ amount: Int, on who: Int, at p: SCNVector3) {
        let now = CACurrentMediaTime()
        let color = who == seat ? UIColor(255, 72, 72) : UIColor.white
        if let d = damageTags[who], now - d.time < 0.5, d.node.parent != nil {
            let total = d.total + amount
            damageTags[who] = (d.node, total, now)
            setText(d.node, "\(total)", color: color, height: 0.55)
            d.node.removeAllActions()
            d.node.opacity = 1
            d.node.scale = SCNVector3(1.3, 1.3, 1.3)
            d.node.runAction(floatAway(rise: 0.5))
            return
        }
        let n = SCNNode()
        n.renderingOrder = 120
        n.constraints = [SCNBillboardConstraint()]
        n.position = p + SCNVector3(Float.random(in: -0.35...0.35), 1.15, 0)
        setText(n, "\(amount)", color: color, height: 0.55)
        root.addChildNode(n)
        n.scale = SCNVector3(0.3, 0.3, 0.3)
        n.runAction(floatAway(rise: 0.8))
        damageTags[who] = (n, amount, now)
    }

    private func floatAway(rise: CGFloat) -> SCNAction {
        let pop = SCNAction.scale(to: 1, duration: 0.14)
        pop.timingMode = .easeOut
        let up = SCNAction.moveBy(x: 0, y: rise, z: 0, duration: 0.7)
        up.timingMode = .easeOut
        return .sequence([.group([pop, up]), .fadeOut(duration: 0.2), .removeFromParentNode()])
    }

    private func floatingText(_ text: String, color: UIColor, at p: SCNVector3, big: Bool = false) {
        let n = SCNNode()
        n.position = p
        n.renderingOrder = 120
        n.constraints = [SCNBillboardConstraint()]
        setText(n, text, color: color, height: big ? 0.9 : 0.5)
        root.addChildNode(n)
        n.scale = SCNVector3(0.4, 0.4, 0.4)
        n.runAction(floatAway(rise: 0.9))
    }

    /// Scritta a fumetto: contorno scuro spesso disegnato sotto, colore pieno sopra.
    private func setText(_ n: SCNNode, _ text: String, color: UIColor, height h: CGFloat) {
        let key = text + "|\(color.hash)"
        let img: UIImage
        if let c = labelCache[key] { img = c } else {
            let base = UIFont.systemFont(ofSize: 64, weight: .black)
            let font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 64) } ?? base
            let fill = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
            let outline = NSAttributedString(string: text, attributes: [
                .font: font, .strokeColor: UIColor(20, 14, 30), .strokeWidth: 22,
            ])
            let size = fill.size()
            img = Tex.image(Int(size.width + 28), Int(size.height + 20)) { ctx, _ in
                UIGraphicsPushContext(ctx)
                ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 0, color: UIColor(0, 0, 0, 0.45).cgColor)
                outline.draw(at: CGPoint(x: 14, y: 8))
                ctx.setShadow(offset: .zero, blur: 0, color: nil)
                fill.draw(at: CGPoint(x: 14, y: 8))
                UIGraphicsPopContext()
            }
            if labelCache.count < 400 { labelCache[key] = img }
        }
        let plane = SCNPlane(width: h * img.size.width / img.size.height, height: h)
        let m = Mat.flat(img, intensity: 1.15)
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        plane.materials = [m]
        n.geometry = plane
    }

    // MARK: - Texture

    static func floorTexture() -> UIImage {
        let px = 64
        let map = ArenaMap()
        return Tex.image(ArenaMap.cols * px, ArenaMap.rows * px, opaque: true) { ctx, s in
            var rng = SplitMix(state: 3)
            for r in 0..<ArenaMap.rows {
                for c in 0..<ArenaMap.cols {
                    let rect = CGRect(x: c * px, y: r * px, width: px, height: px)
                    let even = (r + c) % 2 == 0
                    ctx.setFillColor((even ? UIColor(116, 196, 92) : UIColor(104, 184, 84)).cgColor)
                    ctx.fill(rect)
                    if map.at(c, r) == .water {
                        ctx.setFillColor(UIColor(30, 110, 170).cgColor)
                        ctx.fill(rect)
                    }
                }
            }
            // Ciuffi d'erba e fiorellini
            for _ in 0..<1600 {
                let x = CGFloat(rng.next() % UInt64(s.width)), y = CGFloat(rng.next() % UInt64(s.height))
                let flower = rng.next() % 9 == 0
                let colors = [UIColor(255, 250, 250), UIColor(255, 214, 10), UIColor(255, 130, 170)]
                ctx.setFillColor((flower ? colors[Int(rng.next() % 3)] : UIColor(70, 150, 60, 0.6)).cgColor)
                let d: CGFloat = flower ? 5 : 4
                ctx.fillEllipse(in: CGRect(x: x, y: y, width: d, height: flower ? d : 9))
            }
            // Ombra morbida ai piedi dei muri e bordi della vasca
            for r in 0..<ArenaMap.rows {
                for c in 0..<ArenaMap.cols {
                    let t = map.at(c, r)
                    let rect = CGRect(x: c * px, y: r * px, width: px, height: px)
                    if t == .wall {
                        ctx.setFillColor(UIColor(0, 30, 0, 0.18).cgColor)
                        ctx.fill(rect.insetBy(dx: -8, dy: -8))
                    } else if t == .water {
                        ctx.setStrokeColor(UIColor(200, 190, 160).cgColor)
                        ctx.setLineWidth(6)
                        for (dc, dr, edge) in [(0, -1, CGRectEdge.minYEdge), (0, 1, .maxYEdge), (-1, 0, .minXEdge), (1, 0, .maxXEdge)]
                        where map.at(c + dc, r + dr) != .water {
                            let (line, _) = rect.divided(atDistance: 6, from: edge)
                            ctx.setFillColor(UIColor(214, 200, 168).cgColor)
                            ctx.fill(line)
                        }
                    }
                }
            }
            // Partenze: cerchi chiari
            for sp in ArenaMap.spawns {
                let c = CGPoint(x: sp.x / ArenaMap.tile * Double(px), y: sp.y / ArenaMap.tile * Double(px))
                ctx.setStrokeColor(UIColor(255, 255, 255, 0.45).cgColor)
                ctx.setLineWidth(5)
                ctx.strokeEllipse(in: CGRect(x: c.x - 40, y: c.y - 40, width: 80, height: 80))
            }
        }
    }

    static func grassTexture() -> UIImage {
        Tex.image(128, 128, opaque: true) { ctx, s in
            ctx.setFillColor(UIColor(84, 150, 74).cgColor)
            ctx.fill(CGRect(origin: .zero, size: s))
            var rng = SplitMix(state: 9)
            for _ in 0..<160 {
                ctx.setFillColor(UIColor(60, 120, 55, 0.6).cgColor)
                ctx.fillEllipse(in: CGRect(x: CGFloat(rng.next() % 128), y: CGFloat(rng.next() % 128), width: 3, height: 8))
            }
        }
    }

    static func brickTexture() -> UIImage {
        Tex.image(128, 128, opaque: true) { ctx, s in
            ctx.setFillColor(UIColor(196, 134, 92).cgColor)
            ctx.fill(CGRect(origin: .zero, size: s))
            ctx.setStrokeColor(UIColor(150, 96, 66).cgColor)
            ctx.setLineWidth(4)
            for row in 0..<4 {
                let y = CGFloat(row) * 32
                ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: 128, y: y))
                let off: CGFloat = row % 2 == 0 ? 0 : 32
                for k in 0..<3 {
                    let x = off + CGFloat(k) * 64
                    ctx.move(to: CGPoint(x: x, y: y)); ctx.addLine(to: CGPoint(x: x, y: y + 32))
                }
            }
            ctx.strokePath()
        }
    }

    static func crateTexture() -> UIImage {
        Tex.image(128, 128, opaque: true) { ctx, s in
            ctx.setFillColor(UIColor(190, 124, 64).cgColor)
            ctx.fill(CGRect(origin: .zero, size: s))
            ctx.setFillColor(UIColor(160, 100, 50).cgColor)
            for k in 0..<4 { ctx.fill(CGRect(x: 0, y: CGFloat(k) * 32 + 30, width: 128, height: 3)) }
            ctx.setStrokeColor(UIColor(110, 66, 34).cgColor)
            ctx.setLineWidth(12)
            ctx.stroke(CGRect(x: 6, y: 6, width: 116, height: 116))
            ctx.setLineWidth(10)
            ctx.move(to: CGPoint(x: 10, y: 10)); ctx.addLine(to: CGPoint(x: 118, y: 118))
            ctx.strokePath()
            ctx.setFillColor(UIColor(80, 80, 90).cgColor)
            for (x, y) in [(4, 4), (108, 4), (4, 108), (108, 108)] { ctx.fill(CGRect(x: x, y: y, width: 16, height: 16)) }
        }
    }

    static func leafTexture() -> UIImage {
        Tex.image(128, 128, opaque: true) { ctx, s in
            ctx.setFillColor(UIColor(48, 160, 72).cgColor)
            ctx.fill(CGRect(origin: .zero, size: s))
            var rng = SplitMix(state: 4)
            for _ in 0..<90 {
                let light = rng.next() % 2 == 0
                ctx.setFillColor((light ? UIColor(90, 200, 100) : UIColor(30, 120, 56)).cgColor)
                ctx.fillEllipse(in: CGRect(x: CGFloat(rng.next() % 128) - 6, y: CGFloat(rng.next() % 128) - 4, width: 16, height: 10))
            }
        }
    }

    static func waterTexture() -> UIImage {
        Tex.image(128, 128) { ctx, s in
            ctx.setFillColor(UIColor(60, 180, 235, 0.75).cgColor)
            ctx.fill(CGRect(origin: .zero, size: s))
            ctx.setStrokeColor(UIColor(220, 250, 255, 0.7).cgColor)
            ctx.setLineWidth(3)
            for k in 0..<4 {
                let y = CGFloat(k) * 32 + 12
                ctx.move(to: CGPoint(x: 0, y: y))
                for x in stride(from: CGFloat(0), through: 128, by: 16) {
                    ctx.addLine(to: CGPoint(x: x, y: y + (Int(x / 16) % 2 == 0 ? 4 : -4)))
                }
            }
            ctx.strokePath()
        }
    }
}

// MARK: - Un personaggio

private final class BrawlerNode {
    let root = SCNNode()          // posizione per terra
    let model = SCNNode()         // il personaggio, girato dove guarda
    let hud = SCNNode()           // nome, vita e colpi, sempre rivolti alla telecamera
    let shield = SCNNode()
    let superGlow = SCNNode()
    let regen: SCNParticleSystem
    let dashTrail: SCNParticleSystem
    private(set) var kind: Int
    private var body = SCNNode()
    private var feet: [SCNNode] = []
    private var paints: [SCNMaterial] = []
    private let hpFill = SCNNode()
    private let hpMat: SCNMaterial
    private var ammo: [SCNNode] = []
    private var phase: Float = 0
    private var bob: Float = 0
    var flash: Float = 0

    init(kind: Int, name: String, me: Bool) {
        self.kind = kind
        regen = FX.system(UIColor(90, 255, 120), size: 0.14, life: 0.8, speed: 0.8, rate: 0, spread: 25)
        dashTrail = FX.system(UIColor(255, 220, 120), size: 0.5, life: 0.3, speed: 0, rate: 0)
        hpMat = Mat.flat(me ? UIColor(70, 230, 90) : UIColor(240, 60, 60))
        root.addChildNode(model)

        // Cerchio per terra: azzurro per te, rosso per gli altri
        let ring = SCNNode(geometry: SCNPlane(width: 1.0, height: 1.0))
        let rm = Mat.flat(Tex.ring)
        rm.blendMode = .add
        rm.multiply.contents = me ? ArenaScene.me : ArenaScene.enemy
        rm.writesToDepthBuffer = false
        ring.geometry?.materials = [rm]
        ring.eulerAngles.x = -.pi / 2
        ring.position = SCNVector3(0, 0.03, 0)
        root.addChildNode(ring)

        let bubble = SCNSphere(radius: 0.62)
        let bm = Mat.glass(UIColor(120, 220, 255), alpha: 0.25)
        bm.emission.contents = UIColor(60, 160, 255)
        bm.emission.intensity = 0.6
        bubble.materials = [bm]
        shield.geometry = bubble
        shield.position = SCNVector3(0, 0.55, 0)
        root.addChildNode(shield)

        let glow = SCNPlane(width: 1.5, height: 1.5)
        let gm = Mat.flat(Tex.glow)
        gm.blendMode = .add
        gm.multiply.contents = UIColor(255, 214, 10)
        gm.writesToDepthBuffer = false
        glow.materials = [gm]
        superGlow.geometry = glow
        superGlow.eulerAngles.x = -.pi / 2
        superGlow.position = SCNVector3(0, 0.04, 0)
        root.addChildNode(superGlow)

        let fx = SCNNode()
        fx.position = SCNVector3(0, 0.3, 0)
        regen.emitterShape = SCNSphere(radius: 0.35)
        regen.birthLocation = .volume
        fx.addParticleSystem(regen)
        fx.addParticleSystem(dashTrail)
        root.addChildNode(fx)

        // Nome, barra della vita e (per te) i colpi pronti
        hud.constraints = [SCNBillboardConstraint()]
        let tag = Tag3D.node(me ? "TU" : name, color: (me ? ArenaScene.me : UIColor(40, 40, 50)).mixed(.black, 0.2), me: false,
                             height: 0.26, billboard: false)
        tag.position = SCNVector3(0, 0.3, 0)
        hud.addChildNode(tag)
        let bg = SCNNode(geometry: SCNPlane(width: 1.0, height: 0.14))
        let bgm = Mat.flat(UIColor(20, 20, 26, 0.85))
        bg.geometry?.materials = [bgm]
        hpFill.geometry = SCNPlane(width: 0.94, height: 0.09)
        hpFill.geometry?.materials = [hpMat]
        hpFill.position = SCNVector3(0, 0, 0.001)
        for n in [bg, hpFill] {
            n.geometry?.firstMaterial?.readsFromDepthBuffer = false
            n.renderingOrder = 110
            hud.addChildNode(n)
        }
        hpFill.renderingOrder = 111
        if me {
            for k in 0..<3 {
                let seg = SCNNode(geometry: SCNPlane(width: 0.3, height: 0.07))
                seg.geometry?.materials = [Mat.flat(UIColor(255, 160, 40))]
                seg.geometry?.firstMaterial?.readsFromDepthBuffer = false
                seg.renderingOrder = 111
                seg.position = SCNVector3(Float(k - 1) * 0.32, -0.13, 0)
                hud.addChildNode(seg)
                ammo.append(seg)
            }
        }
        build()
    }

    func rebuild(kind: Int) {
        self.kind = kind
        build()
    }

    private func paint(_ c: UIColor, metal: CGFloat = 0.05, rough: CGFloat = 0.55) -> SCNMaterial {
        let m = Mat.pbr(c, metal: metal, rough: rough)
        paints.append(m)
        return m
    }

    @discardableResult
    private func part(_ g: SCNGeometry, _ p: SCNVector3, _ m: SCNMaterial) -> SCNNode {
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.position = p
        n.castsShadow = true
        body.addChildNode(n)
        return n
    }

    /// Costruisce il personaggio con forme semplici: guarda verso +x.
    private func build() {
        body.removeFromParentNode()
        body = SCNNode()
        paints = []
        feet = []
        model.addChildNode(body)
        let skin = paint(UIColor(255, 212, 170))
        let dark = paint(UIColor(40, 40, 50), metal: 0.3, rough: 0.4)
        let white = paint(.white, rough: 0.3)
        let pupil = paint(UIColor(20, 20, 30), rough: 0.2)
        let main = paint(ArenaScene.kindColors[kind % 4], rough: 0.45)
        var headY: Float = 0.92, headR: CGFloat = 0.23

        switch kind % 4 {
        case 0:   // Scintilla: capelli a punte gialli, cannoncino con la punta luminosa
            part(SCNCapsule(capRadius: 0.27, height: 0.78), SCNVector3(0, 0.44, 0), main)
            part(SCNSphere(radius: headR), SCNVector3(0, headY, 0), skin)
            let hair = paint(UIColor(255, 214, 40), rough: 0.4)
            for k in 0..<5 {
                let a = Float(k) / 4 * Float.pi - Float.pi / 2
                let cone = part(SCNCone(topRadius: 0, bottomRadius: 0.08, height: 0.26), SCNVector3(-0.06 + 0.06 * cos(a), headY + 0.2, 0.12 * sin(a)), hair)
                cone.eulerAngles = SCNVector3(0.5 * sin(a), 0, 0.35)
            }
            let gun = part(SCNCylinder(radius: 0.06, height: 0.42), SCNVector3(0.26, 0.55, 0.24), dark)
            gun.eulerAngles.z = .pi / 2
            part(SCNSphere(radius: 0.075), SCNVector3(0.48, 0.55, 0.24), Mat.neon(UIColor(90, 230, 255), 3))
        case 1:   // Tuono: grosso, elmetto, spallacci e fucile a canne mozze
            part(SCNCapsule(capRadius: 0.34, height: 0.84), SCNVector3(0, 0.46, 0), main)
            headY = 0.98; headR = 0.22
            part(SCNSphere(radius: headR), SCNVector3(0, headY, 0), skin)
            part(SCNCylinder(radius: 0.245, height: 0.14), SCNVector3(-0.02, headY + 0.13, 0), dark)
            part(SCNBox(width: 0.12, height: 0.03, length: 0.42, chamferRadius: 0.01), SCNVector3(0.2, headY + 0.07, 0), dark)
            for z: Float in [-0.32, 0.32] { part(SCNSphere(radius: 0.15), SCNVector3(0, 0.74, z), dark) }
            part(SCNBox(width: 0.5, height: 0.12, length: 0.12, chamferRadius: 0.03), SCNVector3(0.3, 0.52, 0.3), dark)
            let barrel = part(SCNCylinder(radius: 0.05, height: 0.3), SCNVector3(0.6, 0.55, 0.3), paint(UIColor(90, 90, 100), metal: 0.8, rough: 0.3))
            barrel.eulerAngles.z = .pi / 2
        case 2:   // Ago: snello, cappuccio a punta, fucile lungo col mirino rosso
            part(SCNCapsule(capRadius: 0.24, height: 0.84), SCNVector3(0, 0.44, 0), main)
            headR = 0.21
            part(SCNSphere(radius: headR), SCNVector3(0, headY, 0), skin)
            let hood = part(SCNCone(topRadius: 0, bottomRadius: 0.27, height: 0.42), SCNVector3(-0.05, headY + 0.17, 0), paint(UIColor(20, 100, 80)))
            hood.eulerAngles.z = 0.25
            let rifle = part(SCNCylinder(radius: 0.035, height: 1.0), SCNVector3(0.32, 0.6, 0.22), dark)
            rifle.eulerAngles.z = .pi / 2
            part(SCNCylinder(radius: 0.045, height: 0.16), SCNVector3(0.2, 0.68, 0.22), Mat.neon(UIColor(255, 60, 60), 2.5)).eulerAngles.z = .pi / 2
        default:  // Petardo: tondo, occhialoni, zaino di bombe e una bomba in mano
            part(SCNSphere(radius: 0.37), SCNVector3(0, 0.42, 0), main)
            headY = 0.88; headR = 0.21
            part(SCNSphere(radius: headR), SCNVector3(0, headY, 0), skin)
            part(SCNBox(width: 0.3, height: 0.36, length: 0.36, chamferRadius: 0.05), SCNVector3(-0.32, 0.55, 0), paint(UIColor(130, 84, 50)))
            for z: Float in [-0.09, 0.09] { part(SCNSphere(radius: 0.1), SCNVector3(-0.34, 0.8, z), dark) }
            part(SCNSphere(radius: 0.13), SCNVector3(0.34, 0.5, 0.26), dark)
        }
        // Occhi (Petardo ha gli occhialoni)
        for z: Float in [-0.085, 0.085] {
            let ex = Float(headR) * 0.82
            if kind % 4 == 3 {
                let g = part(SCNCylinder(radius: 0.075, height: 0.05), SCNVector3(ex, headY + 0.03, z), dark)
                g.eulerAngles.z = .pi / 2
                part(SCNSphere(radius: 0.055), SCNVector3(ex + 0.02, headY + 0.03, z), Mat.neon(UIColor(120, 230, 255), 1.6))
            } else {
                part(SCNSphere(radius: 0.06), SCNVector3(ex, headY + 0.02, z), white)
                part(SCNSphere(radius: 0.032), SCNVector3(ex + 0.045, headY + 0.02, z), pupil)
            }
        }
        // Piedi
        for z: Float in [-0.13, 0.13] {
            let foot = part(SCNSphere(radius: 0.1), SCNVector3(0, 0.07, z), dark)
            foot.scale = SCNVector3(1.3, 0.8, 1)
            feet.append(foot)
        }
    }

    func animate(dt: Float, moved: Float, clock: Float) {
        let speed = moved / max(dt, 0.001)
        let walking = speed > 0.4
        if walking { phase += dt * 13 }
        bob = approach(bob, walking ? 1 : 0, rate: 10, dt: dt)
        body.position.y = abs(sin(phase)) * 0.07 * bob
        body.eulerAngles.z = -0.12 * bob
        for (k, f) in feet.enumerated() {
            f.position.x = sin(phase + Float(k) * .pi) * 0.13 * bob
        }
        if flash > 0 {
            flash = max(0, flash - dt)
            let e = CGFloat(flash / 0.14)
            for m in paints { m.emission.contents = UIColor.white; m.emission.intensity = e }
        } else if paints.first?.emission.intensity ?? 0 > 0 {
            for m in paints { m.emission.intensity = 0 }
        }
        superGlow.eulerAngles.y = clock * 2
    }

    func setBars(hp: Double, ammo count: Double, me: Bool) {
        let k = Float(max(0.001, min(1, hp)))
        hpFill.scale = SCNVector3(k, 1, 1)
        hpFill.position.x = -0.47 * (1 - k)
        for (i, seg) in ammo.enumerated() {
            let fill = Float(max(0, min(1, count - Double(i))))
            seg.scale = SCNVector3(max(0.001, fill), 1, 1)
            seg.position.x = Float(i - 1) * 0.32 - 0.15 * (1 - fill)
            seg.opacity = fill >= 1 ? 1 : 0.5
        }
    }
}
