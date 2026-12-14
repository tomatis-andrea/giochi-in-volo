import SceneKit
import UIKit

// Turbo Calcio in 3D: stadio di notte visto di lato, macchine lucide, palla luminosa,
// fiammate del turbo, esplosioni, coriandoli ai gol e telecamera che segue te e la palla.
// Coordinate: 1 metro = 100 unità del motore, x al centro del campo, y in alto, z verso chi guarda.

final class SoccerScene: GameScene3D {
    static let blue = UIColor(30, 136, 255)
    static let orange = UIColor(255, 122, 18)
    static func team(_ t: Int) -> UIColor { t == 0 ? blue : orange }

    private let feed: RTFeed
    private let seat: Int?
    private let names: [String]
    private let frames = FrameDecoder<SoccerFrame>()
    private let depth: CGFloat = 4
    private var cars: [CarNode] = []
    private let ball = SCNNode()
    private let ballSpin = SCNNode()
    private let ballShadow = SCNNode()
    private var ballTrail = SCNParticleSystem()
    private var pads: [Pad] = []
    private var ledMaterial = SCNMaterial()
    private var ledRepeats: Float = 4
    private var last: SoccerFrame?
    private var camCenter = SCNVector3(0, 3, 0)
    private var camWidth: Float = 14
    private var fov: Float = 68
    private var ballRoll: Float = 0
    private var lastBallX: Float = 0
    private var clock: Float = 0

    private struct Pad {
        let x: Double
        let base: SCNNode
        let orb: SCNNode?
        let on: SCNMaterial
        let off: SCNMaterial
        var lit = true
    }

    init(feed: RTFeed, seat: Int?, names: [String]) {
        self.feed = feed
        self.seat = seat
        self.names = names
        super.init()
        camera.camera?.projectionDirection = .horizontal
        camera.camera?.fieldOfView = 68
        scene.background.contents = Tex.sky(top: UIColor(3, 4, 14), horizon: UIColor(22, 26, 64), bottom: UIColor(6, 6, 14))
        scene.lightingEnvironment.contents = Tex.environment(tint: UIColor(60, 90, 160))
        scene.lightingEnvironment.intensity = 1.3
        buildStadium()
        buildField()
        buildGoals()
        buildPads()
        buildBall()
        buildLights()
    }

    private func wx(_ x: Double) -> Float { Float((x - SoccerC.w / 2) / 100) }
    private func wy(_ y: Double) -> Float { Float(y / 100) }
    private func at(_ p: V2, _ z: Float = 0) -> SCNVector3 { SCNVector3(wx(p.x), wy(p.y), z) }

    private func add(_ g: SCNGeometry, _ p: SCNVector3, _ m: SCNMaterial? = nil) -> SCNNode {
        if let m { g.materials = [m] }
        let n = SCNNode(geometry: g)
        n.position = p
        root.addChildNode(n)
        return n
    }

    // MARK: - Stadio intorno

    private func buildStadium() {
        // Terreno intorno al campo
        let ground = SCNPlane(width: 160, height: 80)
        let gm = Mat.pbr(UIColor(10, 12, 20), metal: 0.3, rough: 0.55)
        let gn = add(ground, SCNVector3(0, -0.46, -10), gm)
        gn.eulerAngles.x = -.pi / 2

        // Tribune piene di gente, inclinate dietro il campo
        let crowd = Self.crowdTexture()
        let stands = SCNPlane(width: 120, height: 30)
        let sm = Mat.flat(crowd, intensity: 0.5, repeatX: 6, repeatY: 2)
        sm.isDoubleSided = true
        let sn = add(stands, SCNVector3(0, 6.5, -16), sm)
        sn.eulerAngles.x = -0.55

        // Tetto dello stadio con i fari
        let roofBar = SCNBox(width: 120, height: 1.2, length: 3, chamferRadius: 0)
        _ = add(roofBar, SCNVector3(0, 15.5, -26), Mat.pbr(UIColor(16, 18, 28), metal: 0.6, rough: 0.4))
        for i in -6...6 {
            let lamp = SCNBox(width: 2.2, height: 0.9, length: 0.3, chamferRadius: 0.1)
            let ln = add(lamp, SCNVector3(Float(i) * 9, 14.7, -24.4), Mat.neon(UIColor(255, 250, 235), 5))
            ln.eulerAngles.x = 0.5
        }
        // Tabellone luminoso che scorre in fondo al campo
        let led = SCNPlane(width: CGFloat(SoccerC.w / 100), height: 0.42)
        ledMaterial = Mat.neon(.white, 1.6)
        let ledImage = Self.ledTexture()
        ledMaterial.emission.contents = ledImage
        ledMaterial.emission.wrapS = .repeat
        // Quante copie stanno sul tabellone senza schiacciare le lettere
        ledRepeats = max(1, (Float(led.width) / (Float(led.height) * Float(ledImage.size.width / ledImage.size.height))).rounded())
        _ = add(led, SCNVector3(0, 0.26, -Float(depth) / 2 + 0.05), ledMaterial)
    }

    // MARK: - Campo: pavimento, muri curvi e soffitto

    private func buildField() {
        let D = depth, T: CGFloat = 0.45
        let cut = Mat.pbr(UIColor(12, 14, 24), metal: 0.7, rough: 0.35)
        let turf = Self.turfMaterial()
        let panel = Self.panelMaterial()
        for wall in SoccerC.walls {
            let a = wall.a, b = wall.b
            let len = (b - a).len / 100
            let mid = (a + b) * 0.5
            let center = mid - wall.n * (Double(T) * 50)
            let box = SCNBox(width: CGFloat(len) + 0.08, height: T, length: D, chamferRadius: 0)
            let surface: SCNMaterial
            if wall.n.y > 0.99 && a.y < 1 {
                surface = turf.copy() as! SCNMaterial
                Mat.tile(surface.diffuse, Float(len / 4), 1)
            } else if mid.x < 0 || mid.x > SoccerC.w {
                surface = Self.netMaterial(mid.x < 0 ? 0 : 1, len: len)
            } else {
                surface = panel.copy() as! SCNMaterial
                let tint = mid.y > SoccerC.h - SoccerC.cornerR - 1 ? UIColor(120, 200, 255)
                    : Self.team(mid.x < SoccerC.w / 2 ? 0 : 1)
                surface.emission.contents = Self.hexTexture(tint)
                Mat.tile(surface.emission, Float(len / 1.6), Float(D / 1.6))
                Mat.tile(surface.diffuse, Float(len / 1.6), Float(D / 1.6))
            }
            box.materials = [cut, cut, cut, cut, surface, cut]
            let n = add(box, at(center))
            n.eulerAngles.z = Float(atan2(b.y - a.y, b.x - a.x))

            // Profili al neon davanti e dietro, lungo tutto il bordo del campo
            let color: UIColor
            if wall.n.y > 0.99 && a.y < 1 { color = UIColor(200, 230, 255) }
            else if mid.y > SoccerC.h - SoccerC.cornerR - 1 { color = UIColor(150, 210, 255) }
            else { color = Self.team(mid.x < SoccerC.w / 2 ? 0 : 1) }
            for side: Float in [-1, 1] {
                let strip = SCNBox(width: CGFloat(len) + 0.03, height: 0.07, length: 0.07, chamferRadius: 0.03)
                let s = add(strip, at(mid + wall.n * 3.5, side * Float(D / 2 - 0.035)), Mat.neon(color, 2.4))
                s.eulerAngles.z = n.eulerAngles.z
            }
        }

        // Righe sul pavimento: metà campo e linee di porta
        for (x, color) in [(SoccerC.w / 2, UIColor.white), (0.0, Self.blue), (SoccerC.w, Self.orange)] {
            _ = add(SCNBox(width: 0.09, height: 0.012, length: D, chamferRadius: 0), SCNVector3(wx(x), 0.006, 0), Mat.neon(color, 1.4))
        }
        // Luce colorata sul pavimento davanti alle porte
        for t in 0...1 {
            let decal = SCNPlane(width: 3.4, height: D)
            let m = Mat.flat(Self.fadeTexture(Self.team(t), leftToRight: t == 0), intensity: 0.8)
            m.blendMode = .add
            m.writesToDepthBuffer = false
            let x: Double = t == 0 ? 170 : SoccerC.w - 170
            let dn = add(decal, SCNVector3(wx(x), 0.008, 0), m)
            dn.eulerAngles.x = -.pi / 2
        }

        // Vetro sul fondo, con le righe del campo disegnate al neon
        let outline = UIBezierPath()
        let pts = SoccerC.walls.map { $0.a }
        outline.move(to: CGPoint(x: CGFloat(wx(pts[0].x)), y: CGFloat(wy(pts[0].y))))
        for p in pts.dropFirst() { outline.addLine(to: CGPoint(x: CGFloat(wx(p.x)), y: CGFloat(wy(p.y)))) }
        outline.close()
        let glass = SCNShape(path: outline, extrusionDepth: 0.02)
        _ = add(glass, SCNVector3(0, 0, -Float(D) / 2 + 0.02), Mat.glass(UIColor(10, 14, 32), alpha: 0.88))
        // Sul fondo: luce delle squadre verso le porte, un alone al centro e il nome del gioco
        func decal(_ img: UIImage, _ w: CGFloat, _ h: CGFloat, _ p: SCNVector3, tint: UIColor? = nil) {
            let m = Mat.flat(img)
            m.blendMode = .add
            m.writesToDepthBuffer = false
            if let tint { m.multiply.contents = tint }
            _ = add(SCNPlane(width: w, height: h), p, m)
        }
        let bz = -Float(D) / 2 + 0.04
        let fadeX = Float(SoccerC.w / 200) - 1.6
        decal(Self.fadeTexture(Self.blue, leftToRight: true), 3.2, 6, SCNVector3(-fadeX, 3, bz))
        decal(Self.fadeTexture(Self.orange, leftToRight: false), 3.2, 6, SCNVector3(fadeX, 3, bz))
        decal(Tex.glow, 7, 7, SCNVector3(0, wy(SoccerC.h / 2), bz), tint: UIColor(40, 80, 200))
        decal(Self.logoTexture(), 7, 1.1, SCNVector3(0, 7.25, bz))
        let z = -Float(D) / 2 + 0.06
        let lineM = Mat.neon(UIColor(170, 210, 255), 0.9)
        _ = add(SCNBox(width: 0.05, height: CGFloat(SoccerC.h / 100), length: 0.02, chamferRadius: 0),
                SCNVector3(0, wy(SoccerC.h / 2), z), lineM)
        let circle = SCNTorus(ringRadius: 1.5, pipeRadius: 0.025)
        let cn = add(circle, SCNVector3(0, wy(SoccerC.h / 2), z), lineM)
        cn.eulerAngles.x = .pi / 2
        for t in 0...1 {
            let m = Mat.neon(Self.team(t), 1.1)
            let gx: Double = t == 0 ? 0 : SoccerC.w
            let s: Double = t == 0 ? 1 : -1
            let boxW = 260.0, boxH = 470.0
            _ = add(SCNBox(width: 0.05, height: CGFloat(boxH / 100), length: 0.02, chamferRadius: 0),
                    SCNVector3(wx(gx + s * boxW), wy(boxH / 2), z), m)
            _ = add(SCNBox(width: CGFloat(boxW / 100), height: 0.05, length: 0.02, chamferRadius: 0),
                    SCNVector3(wx(gx + s * boxW / 2), wy(boxH), z), m)
        }
    }

    private func buildGoals() {
        let D = Float(depth)
        for t in 0...1 {
            let color = Self.team(t)
            let x: Double = t == 0 ? 0 : SoccerC.w
            let post = Mat.neon(color, 3)
            for side: Float in [-1, 1] {
                _ = add(SCNCylinder(radius: 0.08, height: CGFloat(SoccerC.goalH / 100)),
                        SCNVector3(wx(x), wy(SoccerC.goalH / 2), side * (D / 2 - 0.08)), post)
            }
            let bar = add(SCNCylinder(radius: 0.08, height: CGFloat(D)), SCNVector3(wx(x), wy(SoccerC.goalH), 0), post)
            bar.eulerAngles.x = .pi / 2
            // Luce dentro la porta
            let light = SCNLight()
            light.type = .omni
            light.color = color
            light.intensity = 900
            light.attenuationStartDistance = 0.5
            light.attenuationEndDistance = 5
            let ln = SCNNode()
            ln.light = light
            ln.position = SCNVector3(wx(t == 0 ? -SoccerC.goalD / 2 : SoccerC.w + SoccerC.goalD / 2), 1.6, 0.5)
            root.addChildNode(ln)
        }
    }

    private func buildPads() {
        for spot in SoccerC.pads {
            let r: CGFloat = spot.big ? 0.36 : 0.24
            let on = Mat.neon(UIColor(255, 170, 40), spot.big ? 2.6 : 1.8)
            let off = Mat.pbr(UIColor(40, 40, 46), metal: 0.5, rough: 0.5)
            let base = add(SCNCylinder(radius: r, height: 0.03), SCNVector3(wx(spot.x), 0.015, 0), on)
            var orb: SCNNode? = nil
            if spot.big {
                orb = add(SCNSphere(radius: 0.16), SCNVector3(wx(spot.x), 0.55, 0), Mat.neon(UIColor(255, 190, 60), 3.5))
            }
            pads.append(Pad(x: spot.x, base: base, orb: orb, on: on, off: off))
        }
    }

    private func buildBall() {
        let r = CGFloat(SoccerC.ballR / 100)
        let sphere = SCNSphere(radius: r)
        sphere.segmentCount = 64
        let m = Mat.pbr(.white, metal: 0.15, rough: 0.28)
        m.diffuse.contents = Self.ballTexture()
        m.emission.contents = Self.ballGlowTexture()
        m.emission.intensity = 1.6
        sphere.materials = [m]
        ballSpin.geometry = sphere
        ballSpin.castsShadow = true
        ball.addChildNode(ballSpin)
        ballTrail = FX.system(UIColor(140, 220, 255), size: 0.7, life: 0.3, speed: 0, rate: 0)
        ballTrail.emitterShape = SCNSphere(radius: r * 0.7)
        ballTrail.birthLocation = .volume
        ball.addParticleSystem(ballTrail)
        root.addChildNode(ball)

        let shadow = SCNPlane(width: 1.4, height: 1.4)
        let sm = Mat.flat(Tex.shadow)
        sm.writesToDepthBuffer = false
        shadow.materials = [sm]
        ballShadow.geometry = shadow
        ballShadow.eulerAngles.x = -.pi / 2
        root.addChildNode(ballShadow)
    }

    private func buildLights() {
        let amb = SCNLight()
        amb.type = .ambient
        amb.color = UIColor(80, 92, 130)
        amb.intensity = 380
        let an = SCNNode()
        an.light = amb
        root.addChildNode(an)

        let sun = SCNLight()
        sun.type = .directional
        sun.intensity = 1150
        sun.color = UIColor(255, 248, 235)
        sun.castsShadow = true
        sun.shadowMode = .deferred
        sun.shadowColor = UIColor(white: 0, alpha: 0.55)
        sun.shadowSampleCount = 12
        sun.shadowRadius = 4
        sun.shadowMapSize = CGSize(width: 2048, height: 2048)
        let sn = SCNNode()
        sn.light = sun
        sn.eulerAngles = SCNVector3(-Float.pi / 2 + 0.28, 0.12, 0)
        root.addChildNode(sn)

        // Luce dal davanti per far brillare macchine e palla
        let key = SCNLight()
        key.type = .directional
        key.intensity = 420
        key.color = UIColor(200, 215, 255)
        let kn = SCNNode()
        kn.light = key
        kn.eulerAngles = SCNVector3(-0.35, 0, 0)
        root.addChildNode(kn)
    }

    // MARK: - Macchine

    private func ensureCars(_ f: SoccerFrame) {
        guard cars.count != f.c.count else { return }
        cars.forEach { $0.root.removeFromParentNode(); $0.tag.removeFromParentNode() }
        cars = f.c.indices.map { i -> CarNode in
            let human = i < f.n
            let name = human ? (i < names.count ? names[i] : "G\(i + 1)") : SoccerC.botNames[(i - f.n) % SoccerC.botNames.count]
            let car = CarNode(team: SoccerC.team(i), name: name, me: i == seat)
            root.addChildNode(car.root)
            root.addChildNode(car.tag)
            return car
        }
    }

    // MARK: - Ogni immagine

    override func update(dt: Float) {
        clock += dt
        let fresh = frames.update(from: feed.buffer)
        guard let f = frames.cur else { return }
        ensureCars(f)
        if fresh { events(f) }
        let a = frames.alpha()
        let p = frames.prev

        // Palla
        var bp = V2(f.b[0], f.b[1])
        if let p, V2(p.b[0], p.b[1]).dist(bp) < 220 { bp = V2(p.b[0], p.b[1]) + (bp - V2(p.b[0], p.b[1])) * a }
        let bpos = at(bp)
        ball.position = bpos
        let dx = bpos.x - lastBallX
        if abs(dx) < 1.5 { ballRoll -= dx / Float(SoccerC.ballR / 100) }
        lastBallX = bpos.x
        ballSpin.eulerAngles = SCNVector3(ballRoll * 0.25, 0, ballRoll)
        let speed = hypot(f.b[2], f.b[3])
        ballTrail.birthRate = speed > 1100 ? CGFloat(min(160, (speed - 1100) / 6)) : 0
        let hgt = max(0, bpos.y - 0.52)
        ballShadow.position = SCNVector3(bpos.x, 0.012, 0)
        let k = 1 - min(1, hgt / 6) * 0.6
        ballShadow.scale = SCNVector3(k, k, k)
        ballShadow.opacity = CGFloat(0.85 * (1 - min(1, hgt / 7)))
        ballShadow.isHidden = f.g >= 0 && hgt > 3

        // Macchine
        var mine: SCNVector3? = nil
        var myBoost = false
        for (i, c) in f.c.enumerated() where i < cars.count {
            let car = cars[i]
            let flags = Int(c[5])
            let demo = flags & 4 != 0
            car.root.isHidden = demo
            car.tag.isHidden = demo
            if demo { car.flame.birthRate = 0; car.core.birthRate = 0; car.streak.birthRate = 0; continue }
            var pos = V2(c[0], c[1])
            var phi = c[2]
            if let p, i < p.c.count, Int(p.c[i][5]) & 4 == 0 {
                let pp = V2(p.c[i][0], p.c[i][1])
                if pp.dist(pos) < 160 {
                    pos = pp + (pos - pp) * a
                    phi = lerpAngle(p.c[i][2], c[2], a)
                }
            }
            let wp = at(pos)
            car.root.position = wp
            car.root.eulerAngles.z = Float(phi - .pi / 2)
            car.yaw = approach(car.yaw, c[3] > 0 ? 0 : .pi, rate: 16, dt: dt)
            car.body.eulerAngles.y = car.yaw
            // Ruote: girano con la strada fatta in avanti
            let nose = V2(sin(phi), -cos(phi)) * c[3]
            let moved = (pos - car.lastPos).dot(nose) / 100
            if abs(moved) < 1 { car.spin -= Float(moved) / 0.15 }
            car.lastPos = pos
            car.wheels.forEach { $0.eulerAngles.z = car.spin }
            let boosting = flags & 2 != 0
            car.flame.birthRate = boosting ? 260 : 0
            car.core.birthRate = boosting ? 200 : 0
            car.streak.birthRate = flags & 16 != 0 ? 90 : 0
            car.tag.position = SCNVector3(wp.x, wp.y + 0.82, 0.3)
            if i == seat { mine = wp; myBoost = boosting }
        }

        // Piattaforme del turbo
        for k in pads.indices where k < f.p.count {
            let lit = f.p[k] == 1
            if lit != pads[k].lit {
                pads[k].lit = lit
                pads[k].base.geometry?.materials = [lit ? pads[k].on : pads[k].off]
                pads[k].orb?.isHidden = !lit
            }
            if let orb = pads[k].orb {
                orb.position.y = 0.55 + 0.08 * sin(clock * 3 + Float(k))
                orb.eulerAngles.y = clock * 2
            }
        }

        // Tabellone che scorre
        ledMaterial.emission.contentsTransform = SCNMatrix4Mult(SCNMatrix4MakeScale(ledRepeats, 1, 1),
                                                                SCNMatrix4MakeTranslation(-(clock * 0.12).truncatingRemainder(dividingBy: 1), 0, 0))

        updateCamera(dt: dt, ball: bpos, me: mine, boosting: myBoost, kickoff: f.k > 0)
    }

    private func updateCamera(dt: Float, ball b: SCNVector3, me: SCNVector3?, boosting: Bool, kickoff: Bool) {
        var cx = b.x, cy = b.y, width: Float = 13
        if let me {
            cx = me.x * 0.55 + b.x * 0.45
            cy = me.y * 0.5 + b.y * 0.5
            width = max(13, abs(me.x - b.x) + 7.5, (abs(me.y - b.y) + 4) * aspect)
        }
        if kickoff { width = max(width, 15) }
        width = min(width, 20)
        camWidth = approach(camWidth, width, rate: 2.2, dt: dt)
        let hw = camWidth / 2, hh = hw / max(1.2, aspect)
        let limX = max(0, Float(SoccerC.w / 200 + SoccerC.goalD / 100) + 0.4 - hw)
        cx = clampf(cx, -limX, limX)
        let lo = hh - 0.7, hi = Float(SoccerC.h / 100) + 0.7 - hh
        cy = lo < hi ? clampf(cy, lo, hi) : Float(SoccerC.h / 200)
        camCenter.x = approach(camCenter.x, cx, rate: 5, dt: dt)
        camCenter.y = approach(camCenter.y, cy, rate: 4, dt: dt)
        fov = approach(fov, boosting ? 73 : 68, rate: 3, dt: dt)
        camera.camera?.fieldOfView = CGFloat(fov)
        let dist = hw / tan(68 * .pi / 360)
        let tilt: Float = 0.2
        camera.position = SCNVector3(camCenter.x, camCenter.y + dist * tilt, dist) + shakeOffset(dt: dt)
        camera.eulerAngles = SCNVector3(-atan(tilt), 0, 0)
    }

    // MARK: - Eventi: tocchi, gol, esplosioni

    private func events(_ f: SoccerFrame) {
        defer { last = f }
        guard let old = last else { return }
        announce(old.m, f.m)
        let bpos = at(V2(f.b[0], f.b[1]))
        if f.h > old.h {
            let speed = hypot(f.b[2], f.b[3])
            Sound.shared.play(speed > 1600 ? .bigKick : .kick, volume: Float(min(1, 0.45 + speed / 3000)))
            FX.spawn(FX.burst(UIColor(255, 240, 200), count: CGFloat(20 + min(60, speed / 30)), size: 0.1, life: 0.45,
                              speed: CGFloat(4 + speed / 400), stretch: 0.06), at: bpos, in: root, life: 1.2)
            if speed > 1600 { shake(0.08) }
            if let s = seat, s < f.c.count, at(V2(f.c[s][0], f.c[s][1])).distance(to: bpos) < 1.7 {
                onMain { Haptics.tap() }
            }
        }
        if f.g >= 0 && old.g < 0 { goal(f.g, ball: bpos) }
        for i in f.c.indices where i < old.c.count && i < cars.count {
            let was = Int(old.c[i][5]), now = Int(f.c[i][5])
            let pos = at(V2(f.c[i][0], f.c[i][1]))
            if now & 4 != 0 && was & 4 == 0 {
                explode(at(V2(old.c[i][0], old.c[i][1])), team: SoccerC.team(i))
                Sound.shared.play(.boom, volume: 0.8)
                if i == seat { onMain { Haptics.thump() } }
            }
            if now & 4 == 0 && was & 4 != 0 {
                FX.spawn(FX.burst(Self.team(SoccerC.team(i)), count: 60, size: 0.25, life: 0.6, speed: 3), at: pos, in: root, life: 1.5)
            }
            if was & 1 != 0 && now & 1 == 0 && now & 4 == 0 && f.k == 0 {
                FX.spawn(dust(), at: pos - SCNVector3(0, 0.2, 0), in: root, life: 1.2)
                if i == seat { Sound.shared.play(.jump) }
            }
            if i == seat && was & 2 == 0 && now & 2 != 0 { Sound.shared.play(.boost, volume: 0.6) }
        }
        for k in f.p.indices where k < old.p.count && old.p[k] == 1 && f.p[k] == 0 {
            let x = wx(pads[k].x)
            FX.spawn(FX.burst(UIColor(255, 190, 60), count: 40, size: 0.18, life: 0.5, speed: 3), at: SCNVector3(x, 0.4, 0), in: root, life: 1.2)
            Sound.shared.play(.pickup, volume: 0.45)
        }
    }

    private func goal(_ team: Int, ball: SCNVector3) {
        let color = Self.team(team)
        // Chi segna lo fa nella porta degli altri: l'Arancio segna a sinistra
        let gx = team == 1 ? wx(-SoccerC.goalD / 2) : wx(SoccerC.w + SoccerC.goalD / 2)
        let center = SCNVector3(gx, 1.5, 0)
        FX.spawn(FX.burst(color, count: 420, size: 0.55, life: 1.5, speed: 13, stretch: 0.02), at: ball, in: root)
        FX.spawn(FX.burst(.white, count: 160, size: 0.4, life: 0.8, speed: 8), at: ball, in: root)
        FX.spawn(FX.confetti([color, .white, UIColor(255, 214, 10)], count: 260), at: SCNVector3(gx * 0.85, 4.5, 0), in: root, life: 4)
        FX.flash(color, at: center + SCNVector3(0, 1, 2), in: root, intensity: 6000, range: 16)
        shockwave(at: ball, color: color)
        shake(0.45)
        Sound.shared.play(.goal)
        Sound.shared.play(.boom, volume: 0.7)
        onMain { Haptics.success() }
    }

    private func explode(_ p: SCNVector3, team: Int) {
        FX.spawn(FX.burst(UIColor(255, 150, 40), count: 200, size: 0.6, life: 0.9, speed: 6), at: p, in: root)
        FX.spawn(FX.burst(Self.team(team), count: 90, size: 0.35, life: 0.7, speed: 9, stretch: 0.04), at: p, in: root)
        let smoke = FX.burst(UIColor(60, 60, 70), count: 40, size: 1.0, life: 1.8, speed: 1.6, image: Tex.smoke, additive: false)
        smoke.acceleration = SCNVector3(0, 1.2, 0)
        FX.spawn(smoke, at: p, in: root, life: 3)
        FX.flash(UIColor(255, 160, 60), at: p + SCNVector3(0, 0.5, 1.5), in: root, intensity: 3500, range: 9)
        shake(0.3)
    }

    private func dust() -> SCNParticleSystem {
        let d = FX.burst(UIColor(200, 210, 230), count: 16, size: 0.35, life: 0.5, speed: 1.6, image: Tex.smoke, additive: false)
        d.particleColor = UIColor(200, 210, 230, 0.5)
        return d
    }

    private func shockwave(at p: SCNVector3, color: UIColor) {
        let plane = SCNPlane(width: 1, height: 1)
        let m = Mat.flat(Tex.ring)
        m.blendMode = .add
        m.multiply.contents = color
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        plane.materials = [m]
        let n = SCNNode(geometry: plane)
        n.position = p
        root.addChildNode(n)
        n.runAction(.sequence([
            .group([.scale(to: 14, duration: 0.6), .fadeOut(duration: 0.6)]),
            .removeFromParentNode(),
        ]))
    }

    // MARK: - Texture

    static func turfMaterial() -> SCNMaterial {
        let img = Tex.image(512, 256, opaque: true) { ctx, s in
            for i in 0..<2 {
                ctx.setFillColor((i == 0 ? UIColor(22, 92, 70) : UIColor(18, 78, 60)).cgColor)
                ctx.fill(CGRect(x: CGFloat(i) * s.width / 2, y: 0, width: s.width / 2, height: s.height))
            }
            var rng = SplitMix(state: 5)
            for _ in 0..<5000 {
                let x = CGFloat(rng.next() % 512), y = CGFloat(rng.next() % 256)
                ctx.setFillColor(UIColor(white: rng.next() % 2 == 0 ? 1 : 0, alpha: 0.06).cgColor)
                ctx.fill(CGRect(x: x, y: y, width: 2, height: 2))
            }
        }
        let m = Mat.pbr(.white, metal: 0, rough: 0.85)
        m.diffuse.contents = img
        return m
    }

    static func panelMaterial() -> SCNMaterial {
        let m = Mat.pbr(UIColor(22, 26, 40), metal: 0.75, rough: 0.32)
        m.emission.intensity = 0.55
        return m
    }

    static func hexTexture(_ color: UIColor) -> UIImage {
        Tex.image(256, 256) { ctx, s in
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(CGRect(origin: .zero, size: s))
            ctx.setStrokeColor(color.withAlphaComponent(0.55).cgColor)
            ctx.setLineWidth(3)
            let r: CGFloat = 32
            let h = r * sqrt(3)
            var row = 0
            var y: CGFloat = 0
            while y < s.height + h {
                var x: CGFloat = row % 2 == 0 ? 0 : r * 1.5
                while x < s.width + 2 * r {
                    let path = CGMutablePath()
                    for k in 0..<6 {
                        let a = CGFloat(k) * .pi / 3
                        let p = CGPoint(x: x + r * cos(a), y: y + r * sin(a))
                        if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    path.closeSubpath()
                    ctx.addPath(path)
                    x += r * 3
                }
                y += h / 2
                row += 1
            }
            ctx.strokePath()
        }
    }

    static func netMaterial(_ team: Int, len: Double) -> SCNMaterial {
        let color = Self.team(team)
        let img = Tex.image(128, 128) { ctx, s in
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(CGRect(origin: .zero, size: s))
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(3)
            for i in stride(from: CGFloat(0), through: s.width, by: 32) {
                ctx.move(to: CGPoint(x: i, y: 0)); ctx.addLine(to: CGPoint(x: i + 64, y: s.height))
                ctx.move(to: CGPoint(x: i, y: 0)); ctx.addLine(to: CGPoint(x: i - 64, y: s.height))
            }
            ctx.strokePath()
        }
        let m = Mat.pbr(UIColor(14, 16, 26), metal: 0.4, rough: 0.5)
        m.emission.contents = img
        m.emission.intensity = 1.3
        Mat.tile(m.emission, Float(max(1, len / 0.5)), 8)
        return m
    }

    static func fadeTexture(_ color: UIColor, leftToRight: Bool) -> UIImage {
        Tex.image(256, 16) { ctx, s in
            let a = CGPoint(x: leftToRight ? 0 : s.width, y: 0), b = CGPoint(x: leftToRight ? s.width : 0, y: 0)
            Tex.linear(ctx, [color.withAlphaComponent(0.55), color.withAlphaComponent(0)], from: a, to: b)
        }
    }

    static func crowdTexture() -> UIImage {
        Tex.image(1024, 512, opaque: true) { ctx, s in
            Tex.linear(ctx, [UIColor(10, 12, 26), UIColor(24, 28, 52)], from: .zero, to: CGPoint(x: 0, y: s.height))
            var rng = SplitMix(state: 11)
            let colors = [blue, orange, .white, UIColor(255, 214, 10), UIColor(230, 60, 90), UIColor(120, 200, 255)]
            var y: CGFloat = 10
            while y < s.height {
                var x: CGFloat = CGFloat(rng.next() % 6)
                while x < s.width {
                    if x.truncatingRemainder(dividingBy: 256) < 14 { x += 14; continue }   // scale tra i settori
                    if rng.next() % 9 != 0 {
                        let c = colors[Int(rng.next() % UInt64(colors.count))]
                        ctx.setFillColor(c.withAlphaComponent(0.55 + CGFloat(rng.next() % 40) / 100).cgColor)
                        ctx.fillEllipse(in: CGRect(x: x, y: y + CGFloat(rng.next() % 3), width: 6, height: 7))
                    }
                    x += 9
                }
                y += 14
            }
        }
    }

    static func logoTexture() -> UIImage {
        Tex.image(1024, 160) { ctx, s in
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 120, weight: .black),
                                                        .foregroundColor: UIColor(120, 170, 255, 0.35)]
            let str = NSAttributedString(string: "TURBO CALCIO", attributes: attrs)
            UIGraphicsPushContext(ctx)
            str.draw(at: CGPoint(x: (s.width - str.size().width) / 2, y: (s.height - str.size().height) / 2))
            UIGraphicsPopContext()
        }
    }

    /// Una sola copia della scritta, larga esattamente quanto il testo: ripetuta lungo il tabellone
    /// non lascia giunte a metà parola.
    static func ledTexture() -> UIImage {
        let text = "TURBO CALCIO  ★  GIOCHI IN VOLO  ★  "
        let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 40, weight: .black),
                                                    .foregroundColor: UIColor(255, 200, 80)]
        let str = NSAttributedString(string: text, attributes: attrs)
        let size = str.size()
        return Tex.image(Int(size.width.rounded(.up)), 64) { ctx, s in
            ctx.setFillColor(UIColor(4, 6, 14).cgColor)
            ctx.fill(CGRect(origin: .zero, size: s))
            UIGraphicsPushContext(ctx)
            str.draw(at: CGPoint(x: 0, y: (s.height - size.height) / 2))
            UIGraphicsPopContext()
        }
    }

    /// Palla da calcio del futuro: chiara, con pannelli scuri e cuciture luminose.
    static func ballTexture() -> UIImage {
        Tex.image(1024, 512, opaque: true) { ctx, s in
            Tex.linear(ctx, [UIColor(250, 252, 255), UIColor(210, 218, 232)], from: .zero, to: CGPoint(x: 0, y: s.height))
            ctx.setFillColor(UIColor(30, 36, 56).cgColor)
            for (lon, lat) in ballPanels {
                ctx.addPath(panelPath(lon: lon, lat: lat, size: s, radius: 0.19))
            }
            ctx.fillPath()
        }
    }

    static func ballGlowTexture() -> UIImage {
        Tex.image(1024, 512, opaque: true) { ctx, s in
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(CGRect(origin: .zero, size: s))
            ctx.setStrokeColor(UIColor(90, 210, 255).cgColor)
            ctx.setLineWidth(5)
            for (lon, lat) in ballPanels {
                ctx.addPath(panelPath(lon: lon, lat: lat, size: s, radius: 0.27))
            }
            ctx.strokePath()
        }
    }

    /// Centri dei 12 pentagoni (longitudine, latitudine in radianti), come i vertici di un icosaedro.
    private static let ballPanels: [(Double, Double)] = {
        var list: [(Double, Double)] = [(0, .pi / 2), (0, -.pi / 2)]
        let lat = atan(0.5)
        for k in 0..<5 {
            list.append((Double(k) * 2 * .pi / 5, lat))
            list.append((Double(k) * 2 * .pi / 5 + .pi / 5, -lat))
        }
        return list
    }()

    private static func panelPath(lon: Double, lat: Double, size s: CGSize, radius: Double) -> CGPath {
        let path = CGMutablePath()
        // Pentagono disegnato sulla sfera e proiettato sulla mappa (si ripete ai bordi della mappa)
        for shift in [-2 * Double.pi, 0, 2 * Double.pi] {
            var first = true
            for k in 0...5 {
                let a = Double(k) * 2 * .pi / 5
                var plat = lat + radius * cos(a)
                var plon = lon + shift + radius * sin(a) / max(0.25, cos(lat))
                if abs(lat) > 1.4 { plat = lat - (lat > 0 ? 1 : -1) * radius; plon = lon + shift + a }
                let p = CGPoint(x: (plon / (2 * .pi) + 0.5) * s.width, y: (0.5 - plat / .pi) * s.height)
                if first { path.move(to: p); first = false } else { path.addLine(to: p) }
            }
            path.closeSubpath()
        }
        return path
    }
}

extension SCNVector3 {
    func distance(to o: SCNVector3) -> Float { (self - o).length }
}

// MARK: - Una macchina

private final class CarNode {
    let root = SCNNode()       // posizione e inclinazione (angolo del tetto)
    let body = SCNNode()       // verso del muso: gira di mezzo giro quando si cambia direzione
    var wheels: [SCNNode] = []
    let flame: SCNParticleSystem
    let core: SCNParticleSystem
    let streak: SCNParticleSystem
    let tag: SCNNode
    var yaw: Float = 0
    var spin: Float = 0
    var lastPos = V2.zero

    init(team: Int, name: String, me: Bool) {
        let color = SoccerScene.team(team)
        let light = color.mixed(.white, 0.45)
        flame = FX.system(light, size: 0.28, life: 0.3, speed: 6, rate: 0, spread: 12)
        core = FX.system(UIColor(255, 245, 210), size: 0.16, life: 0.12, speed: 7, rate: 0, spread: 6)
        streak = FX.system(.white, size: 0.05, life: 0.35, speed: 2, rate: 0, spread: 4)
        tag = Tag3D.node(me ? "TU" : name, color: color.mixed(.black, 0.25), me: me, height: me ? 0.42 : 0.3, billboard: false)
        root.addChildNode(body)

        let paint = Mat.pbr(color, metal: 0.55, rough: 0.3)
        paint.clearCoat.contents = 1.0
        paint.clearCoatRoughness.contents = 0.06
        let dark = Mat.pbr(UIColor(18, 20, 28), metal: 0.6, rough: 0.35)
        let glass = Mat.pbr(UIColor(6, 8, 14), metal: 0.9, rough: 0.07)

        // Carrozzeria: il profilo visto di lato, estruso in larghezza
        let p = UIBezierPath()
        p.move(to: CGPoint(x: -0.62, y: -0.12))
        p.addLine(to: CGPoint(x: -0.67, y: 0.07))
        p.addLine(to: CGPoint(x: -0.52, y: 0.12))
        p.addQuadCurve(to: CGPoint(x: -0.12, y: 0.29), controlPoint: CGPoint(x: -0.34, y: 0.27))
        p.addLine(to: CGPoint(x: 0.08, y: 0.29))
        p.addQuadCurve(to: CGPoint(x: 0.36, y: 0.1), controlPoint: CGPoint(x: 0.26, y: 0.27))
        p.addQuadCurve(to: CGPoint(x: 0.69, y: 0.0), controlPoint: CGPoint(x: 0.58, y: 0.08))
        p.addLine(to: CGPoint(x: 0.69, y: -0.07))
        p.addQuadCurve(to: CGPoint(x: 0.6, y: -0.12), controlPoint: CGPoint(x: 0.69, y: -0.12))
        p.close()
        p.flatness = 0.004
        let shell = SCNShape(path: p, extrusionDepth: 0.74)
        shell.chamferRadius = 0.035
        shell.materials = [paint]
        let shellNode = SCNNode(geometry: shell)
        shellNode.castsShadow = true
        body.addChildNode(shellNode)

        // Finestrini scuri e lucidi
        let w = UIBezierPath()
        w.move(to: CGPoint(x: -0.45, y: 0.14))
        w.addQuadCurve(to: CGPoint(x: -0.13, y: 0.265), controlPoint: CGPoint(x: -0.31, y: 0.25))
        w.addLine(to: CGPoint(x: 0.07, y: 0.265))
        w.addQuadCurve(to: CGPoint(x: 0.31, y: 0.11), controlPoint: CGPoint(x: 0.22, y: 0.25))
        w.close()
        w.flatness = 0.004
        let win = SCNShape(path: w, extrusionDepth: 0.76)
        win.materials = [glass]
        body.addChildNode(SCNNode(geometry: win))

        // Alettone
        let wing = SCNNode(geometry: SCNBox(width: 0.2, height: 0.035, length: 0.8, chamferRadius: 0.01))
        wing.geometry?.materials = [dark]
        wing.position = SCNVector3(-0.6, 0.24, 0)
        body.addChildNode(wing)
        for z: Float in [-0.25, 0.25] {
            let strut = SCNNode(geometry: SCNBox(width: 0.04, height: 0.13, length: 0.03, chamferRadius: 0))
            strut.geometry?.materials = [dark]
            strut.position = SCNVector3(-0.56, 0.17, z)
            body.addChildNode(strut)
        }

        // Linea luminosa sulla fiancata, fari e luci di coda, luce sotto la macchina
        let stripe = SCNNode(geometry: SCNBox(width: 0.95, height: 0.025, length: 0.745, chamferRadius: 0))
        stripe.geometry?.materials = [Mat.neon(light, 1.8)]
        stripe.position = SCNVector3(0.02, -0.01, 0)
        body.addChildNode(stripe)
        for z: Float in [-0.24, 0.24] {
            let head = SCNNode(geometry: SCNBox(width: 0.03, height: 0.05, length: 0.16, chamferRadius: 0.01))
            head.geometry?.materials = [Mat.neon(UIColor(255, 255, 235), 4)]
            head.position = SCNVector3(0.685, -0.03, z)
            body.addChildNode(head)
            let tail = SCNNode(geometry: SCNBox(width: 0.03, height: 0.05, length: 0.18, chamferRadius: 0.01))
            tail.geometry?.materials = [Mat.neon(UIColor(255, 40, 60), 3)]
            tail.position = SCNVector3(-0.665, 0.03, z)
            body.addChildNode(tail)
        }
        let glow = SCNNode(geometry: SCNBox(width: 1.0, height: 0.015, length: 0.62, chamferRadius: 0))
        glow.geometry?.materials = [Mat.neon(color, 2.2)]
        glow.position = SCNVector3(0, -0.135, 0)
        body.addChildNode(glow)

        // Ruote con razze luminose (si vede che girano)
        let tire = Mat.pbr(UIColor(14, 14, 16), metal: 0, rough: 0.8)
        let rim = Mat.pbr(UIColor(190, 196, 210), metal: 0.95, rough: 0.2)
        for x: Float in [-0.42, 0.42] {
            for z: Float in [-0.37, 0.37] {
                let pivot = SCNNode()
                pivot.position = SCNVector3(x, -0.09, z)
                let t = SCNNode(geometry: SCNCylinder(radius: 0.15, height: 0.16))
                t.geometry?.materials = [tire]
                t.eulerAngles.x = .pi / 2
                pivot.addChildNode(t)
                let r = SCNNode(geometry: SCNCylinder(radius: 0.09, height: 0.17))
                r.geometry?.materials = [rim]
                r.eulerAngles.x = .pi / 2
                pivot.addChildNode(r)
                for a: Float in [0, .pi / 2] {
                    let spoke = SCNNode(geometry: SCNBox(width: 0.2, height: 0.025, length: 0.175, chamferRadius: 0))
                    spoke.geometry?.materials = [Mat.neon(light, 1.4)]
                    spoke.eulerAngles.z = a
                    pivot.addChildNode(spoke)
                }
                body.addChildNode(pivot)
                wheels.append(pivot)
            }
        }

        // Turbo: fiammata colorata, cuore bianco e scie quando va a velocità supersonica
        let exhaust = SCNNode()
        exhaust.position = SCNVector3(-0.7, -0.03, 0)
        body.addChildNode(exhaust)
        flame.emittingDirection = SCNVector3(-1, 0, 0)
        flame.emitterShape = SCNSphere(radius: 0.05)
        flame.birthLocation = .volume
        core.emittingDirection = SCNVector3(-1, 0, 0)
        exhaust.addParticleSystem(flame)
        exhaust.addParticleSystem(core)
        streak.emittingDirection = SCNVector3(-1, 0, 0)
        streak.emitterShape = SCNBox(width: 1.2, height: 0.4, length: 0.7, chamferRadius: 0)
        streak.birthLocation = .volume
        streak.stretchFactor = 0.12
        body.addParticleSystem(streak)
    }
}
