import Foundation

// Turbo Calcio: il motore che gira sul telefono host. Campo visto di lato: si guida sul pavimento,
// si salta, si fa il doppio salto o la capriola, col turbo si vola e, andando abbastanza forte,
// si guida anche sui muri e sul soffitto. Le macchine che vanno a velocità supersonica fanno
// esplodere gli avversari che toccano.
// Coordinate con la y verso l'alto e l'origine in basso a sinistra del campo (porte escluse).

enum SoccerC {
    static let w = 2400.0, h = 840.0            // campo
    static let goalH = 260.0, goalD = 170.0     // porte: altezza e profondità
    static let cornerR = 230.0                  // curve in alto
    static let ballR = 52.0
    static let carHalf = 38.0                   // la macchina è una capsula: segmento centrale ± carHalf…
    static let carR = 24.0                      // …e raggio carR (lunga 124, alta 48)
    static let gravity = 1900.0, ballGravity = 1250.0
    static let driveAccel = 1800.0, maxDrive = 1000.0, brake = 2800.0, coast = 420.0
    static let boostAccel = 2700.0, boostUse = 33.0, maxSpeed = 1850.0, supersonic = 1450.0
    static let jump = 830.0, doubleJump = 560.0, flipImpulse = 780.0, flipTime = 0.5, airJumpWindow = 1.4
    static let airTurn = 7.5                    // rotazione in aria, radianti al secondo
    static let ballMax = 2600.0, ballDrag = 0.62, ballBounce = 0.62
    static let matchTime = 120.0, kickoffTime = 3.0, goalPause = 3.2, demoTime = 2.4
    static let substeps = 4
    static let botNames = ["Razzo", "Turbina", "Pistone", "Marmitta"]

    struct Wall { let a: V2, b: V2, n: V2 }

    /// Bordo del campo come poligono chiuso in senso antiorario (n = normale verso l'interno).
    static let walls: [Wall] = {
        var pts: [V2] = [V2(-goalD, goalH), V2(-goalD, 0), V2(w + goalD, 0), V2(w + goalD, goalH), V2(w, goalH), V2(w, h - cornerR)]
        for i in 1...10 {
            let a = Double(i) / 10 * .pi / 2
            pts.append(V2(w - cornerR + cornerR * cos(a), h - cornerR + cornerR * sin(a)))
        }
        pts.append(V2(cornerR, h))
        for i in 1...10 {
            let a = .pi / 2 + Double(i) / 10 * .pi / 2
            pts.append(V2(cornerR + cornerR * cos(a), h - cornerR + cornerR * sin(a)))
        }
        pts.append(V2(0, goalH))
        return pts.indices.map { i in
            let a = pts[i], b = pts[(i + 1) % pts.count]
            return Wall(a: a, b: b, n: (b - a).normalized.perp)
        }
    }()

    struct PadSpot { let x: Double; let big: Bool }
    static let pads = [PadSpot(x: 300, big: true), PadSpot(x: w - 300, big: true),
                       PadSpot(x: w / 2 - 330, big: false), PadSpot(x: w / 2 + 330, big: false)]

    /// Squadra del posto: 0 Blu (difende la porta di sinistra), 1 Arancio.
    static func team(_ seat: Int) -> Int { seat % 2 }
}

struct SoccerFrame: Codable {
    var c: [[Double]]   // macchine: x, y, angolo del tetto, verso del muso (1/-1), turbo, stato (bit: 1 a terra, 2 turbo, 4 distrutta, 8 capriola, 16 supersonica)
    var b: [Double]     // palla: x, y, vx, vy
    var p: [Int]        // piattaforme del turbo: 1 pronta, 0 già presa
    var s: [Int]        // punteggio Blu, Arancio
    var t: Double       // tempo che resta
    var k: Double       // conto alla rovescia del calcio d'inizio (0 = si gioca)
    var g: Int          // squadra che ha appena segnato, -1 se nessuna (festa in corso)
    var h: Int          // tocchi forti alla palla (per suoni ed effetti)
    var n: Int          // persone in campo (le altre macchine le guida il computer)
    var m: String?
    var o: Bool
    var ot: Bool
}

final class SoccerEngine: RealtimeEngine {
    struct Car {
        var team: Int
        var p: V2
        var v = V2.zero
        var phi = Double.pi / 2      // angolo del tetto: π/2 = dritta sul pavimento
        var face: Double             // 1: il muso è a destra del tetto, -1 a sinistra
        var omega = 0.0
        var boost = 34.0
        var grounded = true
        var groundN = V2(0, 1)
        var hasAirJump = false
        var airJumpLeft = 0.0
        var flip = 0.0
        var flipSpin = 0.0
        var demo = 0.0
        var boosting = false
        var upsideDown = 0.0
        var contactN = V2(0, 1)      // ultima superficie toccata
        var sinceContact = 1.0       // secondi dall'ultimo contatto

        var up: V2 { V2.dir(phi) }
        var nose: V2 { let u = up; return V2(u.y, -u.x) * face }
        var core: (V2, V2) { let d = nose * SoccerC.carHalf; return (p - d, p + d) }
        var supersonic: Bool { v.len > SoccerC.supersonic }
    }

    struct Command { var stick = V2.zero; var boost = false; var jump = false }

    let humans: Int
    var cars: [Car] = []
    var ball = V2(SoccerC.w / 2, SoccerC.ballR)
    var ballV = V2.zero
    var score = [0, 0]
    var time = SoccerC.matchTime
    var kickoff = SoccerC.kickoffTime
    var goalTimer = 0.0
    var goalTeam = -1
    var overtime = false
    var touches = 0
    var lastTouch = [-1, -1]          // ultimo a toccare la palla per ogni squadra (per dire chi ha segnato)
    var lastToucher = -1
    var padCooldown = [Double](repeating: 0, count: SoccerC.pads.count)
    var message: String?
    private(set) var over = false
    var autopilot: Set<Int> = []
    private var jumps = PressCounter()
    private var rng: SplitMix
    private var botReaction: [Double]
    private var botStart: [Double]
    private var botStuck: [Double]
    private var botDefend: [Bool]
    private var botHop: [Bool]
    var names: [String] = []

    var isOver: Bool { over }
    var wantsFrame: Bool { true }

    init(players: Int, seed: UInt64 = 1) {
        humans = max(1, min(4, players))
        rng = SplitMix(state: seed | 1)
        let total = humans <= 2 ? 2 : 4
        botReaction = Array(repeating: 0, count: total)
        botStart = Array(repeating: 0, count: total)
        botStuck = Array(repeating: 0, count: total)
        botDefend = Array(repeating: false, count: total)
        botHop = Array(repeating: false, count: total)
        for i in 0..<total {
            cars.append(Car(team: SoccerC.team(i), p: .zero, face: 1))
        }
        resetKickoff()
    }

    func isBot(_ i: Int) -> Bool { i >= humans || autopilot.contains(i) }

    // MARK: Calcio d'inizio

    func resetKickoff() {
        let w = SoccerC.w
        for i in cars.indices {
            let side: Double = cars[i].team == 0 ? -1 : 1
            let lane = Double(i / 2)
            cars[i].p = V2(w / 2 + side * (440 + lane * 300), SoccerC.carR + 2)
            cars[i].v = .zero
            cars[i].phi = .pi / 2
            cars[i].face = -side
            cars[i].omega = 0
            cars[i].grounded = true
            cars[i].groundN = V2(0, 1)
            cars[i].flip = 0
            cars[i].demo = 0
            cars[i].boost = max(cars[i].boost, 34)
            cars[i].hasAirJump = false
        }
        ball = V2(w / 2, SoccerC.ballR + 120)
        ballV = .zero
        // Il computer non parte sempre nello stesso istante: ogni calcio d'inizio è diverso
        for i in botStart.indices { botStart[i] = rng.range(0, 0.35) }
        kickoff = SoccerC.kickoffTime
        goalTimer = 0
        goalTeam = -1
        message = nil
    }

    // MARK: Passo

    func step(dt: Double, inputs: [Int: RTInput]) {
        guard !over else { return }
        for k in padCooldown.indices where padCooldown[k] > 0 { padCooldown[k] = max(0, padCooldown[k] - dt) }

        if kickoff > 0 {
            kickoff = max(0, kickoff - dt)
            message = kickoff > 0 ? "\(Int(kickoff.rounded(.up)))" : "VIA!"
            return
        }
        if message == "VIA!" && goalTimer == 0 {
            viaShown += dt
            if viaShown > 0.8 { message = nil; viaShown = 0 }
        }

        var commands: [Command] = []
        for i in cars.indices {
            if isBot(i) {
                commands.append(think(i, dt: dt))
            } else {
                let inp = inputs[i] ?? RTInput(p: i)
                commands.append(Command(stick: inp.stickUp.clamped(1), boost: inp.a, jump: jumps.pressed(i, inp.nb)))
            }
        }

        let h = dt / Double(SoccerC.substeps)
        for sub in 0..<SoccerC.substeps {
            for i in cars.indices {
                var cmd = commands[i]
                if sub > 0 { cmd.jump = false }
                driveCar(i, cmd, h)
            }
            collideCars()
            if goalTimer == 0 {
                moveBall(h)
                for i in cars.indices where cars[i].demo == 0 { hitBall(i) }
                ballWalls()         // una macchina non può schiacciare la palla dentro una parete
            }
        }
        takePads()

        if goalTimer > 0 {
            goalTimer -= dt
            if goalTimer <= 0 {
                goalTimer = 0
                if over { return }
                resetKickoff()
            }
            return
        }
        checkGoal()
        if goalTimer > 0 { return }

        if !overtime {
            time = max(0, time - dt)
            if time == 0 {
                if score[0] != score[1] { finish() } else { overtime = true; message = "Golden gol!" }
            }
        } else if message == "Golden gol!" {
            viaShown += dt
            if viaShown > 2 { message = nil; viaShown = 0 }
        }
    }

    private var viaShown = 0.0

    private func finish() {
        over = true
        message = score[0] > score[1] ? "Vince Blu!" : "Vince Arancio!"
    }

    // MARK: Macchine

    private func driveCar(_ i: Int, _ cmd: Command, _ dt: Double) {
        var c = cars[i]
        if c.demo > 0 {
            c.demo = max(0, c.demo - dt)
            if c.demo == 0 { respawn(&c) }
            cars[i] = c
            return
        }
        c.boosting = false

        if cmd.jump {
            if c.grounded {
                c.v += c.groundN * SoccerC.jump
                c.p += c.groundN * 3
                c.grounded = false
                c.hasAirJump = true
                c.airJumpLeft = SoccerC.airJumpWindow
            } else if c.hasAirJump && c.airJumpLeft > 0 {
                c.hasAirJump = false
                if cmd.stick.len > 0.4 {
                    let d = cmd.stick.normalized
                    c.v = V2(c.v.x * 0.7, max(c.v.y, 0) * 0.4) + d * SoccerC.flipImpulse
                    if d.y < 0.3 { c.v.y = max(c.v.y, 160) }
                    c.flip = SoccerC.flipTime
                    let forward = d.x * c.nose.x >= -0.1
                    c.flipSpin = (forward ? -c.face : c.face) * 2 * .pi / SoccerC.flipTime
                } else {
                    c.v += c.up * SoccerC.doubleJump
                }
            }
        }

        if c.grounded {
            let n = c.groundN
            var f = V2(n.y, -n.x) * c.face
            var vt = c.v.dot(f)
            let vn = c.v.dot(n)
            let push = cmd.stick.dot(f)
            if push > 0.25 {
                if vt < SoccerC.maxDrive { vt = min(SoccerC.maxDrive, vt + SoccerC.driveAccel * push * dt) }
            } else if push < -0.25 {
                if vt > 120 {
                    vt -= SoccerC.brake * dt
                } else {
                    // Si gira: il muso passa dall'altra parte
                    c.face = -c.face
                    f = -f
                    vt = -vt + SoccerC.driveAccel * -push * dt
                }
            } else {
                vt -= (vt > 0 ? 1 : -1) * min(abs(vt), SoccerC.coast * dt)
            }
            c.v = f * vt + n * vn
            // Sui muri e sul soffitto si resta attaccati solo andando abbastanza forte
            if n.y < 0.6 {
                if abs(vt) > 260 {
                    c.v -= n * ((max(0, -n.y) * SoccerC.gravity + 420) * dt)
                } else {
                    c.v += n * (200 * dt)
                }
            }
        } else if c.flip > 0 {
            c.flip = max(0, c.flip - dt)
            c.phi += c.flipSpin * dt
            if c.flip == 0 { c.omega = 0 }
        } else if c.sinceContact < 0.08 {
            // Appoggiata male (di muso, di coda o di lato): si rimette sulle ruote
            c.airJumpLeft -= dt
            c.omega = 0
            c.phi += clamp(angleDiff(c.contactN.angle, c.phi), -14 * dt, 14 * dt)
        } else {
            c.airJumpLeft -= dt
            if cmd.stick.len > 0.3 {
                let diff = angleDiff(cmd.stick.angle, c.nose.angle)
                c.omega = clamp(diff * 10, -SoccerC.airTurn, SoccerC.airTurn)
            } else {
                c.omega *= pow(0.05, dt)
            }
            c.phi += c.omega * dt
        }
        c.phi = c.phi.truncatingRemainder(dividingBy: 2 * .pi)

        if cmd.boost && c.boost > 0 {
            c.v += c.nose * (SoccerC.boostAccel * dt)
            c.boost = max(0, c.boost - SoccerC.boostUse * dt)
            c.boosting = true
        }

        c.v.y -= SoccerC.gravity * dt
        c.v = c.v.clamped(SoccerC.maxSpeed)
        c.p += c.v * dt
        c.sinceContact += dt
        collideArena(&c, dt)
        cars[i] = c
    }

    private func respawn(_ c: inout Car) {
        let side: Double = c.team == 0 ? -1 : 1
        c.p = V2(SoccerC.w / 2 + side * 760, SoccerC.carR + 2)
        c.v = .zero
        c.phi = .pi / 2
        c.face = -side
        c.grounded = true
        c.groundN = V2(0, 1)
        c.boost = 34
        c.flip = 0
    }

    /// Urti con il bordo: la macchina si appoggia sempre sulle ruote alla superficie che tocca.
    private func collideArena(_ c: inout Car, _ dt: Double) {
        var wheels = V2.zero
        var roofDown = false
        for _ in 0..<2 {
            for w in SoccerC.walls {
                let (a, b) = c.core
                let (onCar, onWall) = closestBetweenSegments(a, b, w.a, w.b)
                let d = onCar - onWall
                let dist = d.len
                guard dist < SoccerC.carR else { continue }
                var n = dist > 1e-6 ? d / dist : w.n
                var depth = SoccerC.carR - dist
                if n.dot(w.n) < 0 { n = w.n; depth = SoccerC.carR + dist }
                c.p += n * depth
                let vn = c.v.dot(n)
                if vn < 0 { c.v -= n * (vn * 1.02) }
                c.contactN = n
                c.sinceContact = 0
                let align = n.dot(c.up)
                if align > 0.5 { wheels += n }
                if align < -0.6 { roofDown = true }
                // Toccando una superficie il tetto si gira verso l'interno: si atterra sulle ruote
                if c.flip == 0 {
                    let diff = angleDiff(n.angle, c.phi)
                    c.phi += clamp(diff, -12 * dt, 12 * dt)
                }
            }
        }
        if wheels.len > 0.1 && c.flip == 0 {
            c.grounded = true
            c.groundN = wheels.normalized
            c.hasAirJump = false
            c.omega = 0
        } else if c.grounded {
            // Un attimo di tolleranza: una cunetta non fa perdere il contatto, un salto sì
            let probe = c.p - c.groundN * (SoccerC.carR + 8)
            let near = SoccerC.walls.contains { closestOnSegment($0.a, $0.b, probe).dist(probe) < 9 }
            if !near || c.v.dot(c.groundN) > 200 { c.grounded = false }
        }
        c.upsideDown = roofDown ? c.upsideDown + dt : 0
        if c.upsideDown > 0.35 {
            // Ribaltata: un saltello e si raddrizza da sola
            c.v += V2(0, 420)
            c.phi = .pi / 2
            c.omega = 0
            c.upsideDown = 0
        }
    }

    private func collideCars() {
        for i in cars.indices where cars[i].demo == 0 {
            for j in cars.indices where j > i && cars[j].demo == 0 {
                let (a1, b1) = cars[i].core, (a2, b2) = cars[j].core
                let (pi, pj) = closestBetweenSegments(a1, b1, a2, b2)
                let d = pi - pj
                let dist = d.len
                let minD = SoccerC.carR * 2
                guard dist < minD else { continue }
                let n = dist > 1e-6 ? d / dist : V2(0, 1)
                let overlap = minD - dist
                cars[i].p += n * (overlap / 2)
                cars[j].p -= n * (overlap / 2)
                let vn = (cars[i].v - cars[j].v).dot(n)
                guard vn < 0 else { continue }
                // Distruzione: chi arriva a velocità supersonica contro un avversario lo fa esplodere
                if cars[i].team != cars[j].team {
                    let iHits = cars[i].v.dot(-n), jHits = cars[j].v.dot(n)
                    if cars[i].supersonic && cars[i].boosting && iHits > 1300 && iHits > jHits + 400 { demolish(j); continue }
                    if cars[j].supersonic && cars[j].boosting && jHits > 1300 && jHits > iHits + 400 { demolish(i); continue }
                }
                let imp = -(1 + 0.35) * vn / 2
                cars[i].v += n * imp
                cars[j].v -= n * imp
            }
        }
    }

    private func demolish(_ i: Int) {
        cars[i].demo = SoccerC.demoTime
        cars[i].v = .zero
        cars[i].boosting = false
        demolitions += 1
    }

    var demolitions = 0

    // MARK: Palla

    private func moveBall(_ dt: Double) {
        ballV.y -= SoccerC.ballGravity * dt
        // Un po' d'aria: i tiri lunghi perdono forza e chi difende fa in tempo a rientrare
        ballV = ballV * pow(SoccerC.ballDrag, dt)
        ballV = ballV.clamped(SoccerC.ballMax)
        ball += ballV * dt
        // Due passate: negli angoli (traversa e fondo della porta) la seconda spinta non annulla la prima
        let first = ballWalls(), second = ballWalls()
        let rolling = first || second
        if rolling { ballV = ballV * pow(0.55, dt) }
    }

    /// Tiene la palla dentro il campo e la fa rimbalzare sulle pareti; vero se sta rotolando.
    @discardableResult
    private func ballWalls() -> Bool {
        var rolling = false
        for w in SoccerC.walls {
            let q = closestOnSegment(w.a, w.b, ball)
            let d = ball - q
            let dist = d.len
            guard dist < SoccerC.ballR else { continue }
            var n = dist > 1e-6 ? d / dist : w.n
            if n.dot(w.n) < 0 { n = w.n }
            ball += n * (SoccerC.ballR - dist)
            let vn = ballV.dot(n)
            if vn < 0 {
                let tangent = ballV - n * vn
                if vn < -120 {
                    ballV = tangent * 0.93 - n * (vn * SoccerC.ballBounce)
                } else {
                    ballV = tangent
                    rolling = true
                }
            }
        }
        return rolling
    }

    private func hitBall(_ i: Int) {
        let c = cars[i]
        let (a, b) = c.core
        let q = closestOnSegment(a, b, ball)
        let d = ball - q
        let dist = d.len
        let minD = SoccerC.carR + SoccerC.ballR
        guard dist < minD else { return }
        let n = dist > 1e-6 ? d / dist : c.up
        ball = q + n * minD
        let vn = (ballV - c.v).dot(n)
        guard vn < 0 else { return }
        let j = -(1 + 0.35) * vn
        var bonus = (70 + 0.25 * max(0, c.v.dot(n))) * min(1, -vn / 300)
        if c.flip > 0 { bonus *= 1.7 }
        ballV += n * (j + bonus)
        cars[i].v -= n * (j * 0.05)
        if -vn > 150 { touches += 1 }
        lastTouch[c.team] = i
        lastToucher = i
    }

    private func checkGoal() {
        var team = -1
        if ball.x + SoccerC.ballR < 0 { team = 1 }                    // porta di sinistra: segna Arancio
        if ball.x - SoccerC.ballR > SoccerC.w { team = 0 }            // porta di destra: segna Blu
        guard team >= 0 else { return }
        score[team] += 1
        goalTeam = team
        goalTimer = SoccerC.goalPause
        let scorer = lastTouch[team]
        if lastToucher >= 0 && cars[lastToucher].team != team {
            message = "Autogol!"
        } else {
            message = "GOL di \(scorer >= 0 ? carName(scorer) : (team == 0 ? "Blu" : "Arancio"))!"
        }
        if overtime { over = true }
    }

    private func takePads() {
        for (k, pad) in SoccerC.pads.enumerated() where padCooldown[k] == 0 {
            for i in cars.indices where cars[i].demo == 0 && cars[i].boost < 100 {
                if abs(cars[i].p.x - pad.x) < 70 && cars[i].p.y < 110 {
                    cars[i].boost = min(100, cars[i].boost + (pad.big ? 100 : 25))
                    padCooldown[k] = pad.big ? 10 : 4
                    break
                }
            }
        }
    }

    // MARK: Computer

    /// Guida del computer. In due contro due uno va sulla palla e l'altro resta a difendere la porta
    /// (si scambiano quando il difensore è messo meglio). Chi va sulla palla si mette dietro e la spinge
    /// verso la porta avversaria; se è dalla parte sbagliata non la spinge verso la propria porta:
    /// rientra e, se la palla è a terra sulla strada, la scavalca con un salto.
    private func think(_ i: Int, dt: Double) -> Command {
        let c = cars[i]
        guard c.demo == 0 else { return Command() }
        if botStart[i] > 0 { botStart[i] -= dt; return Command() }
        let attack: Double = c.team == 0 ? 1 : -1
        let ownGoalX = c.team == 0 ? 0.0 : SoccerC.w
        let toBall = ball - c.p
        let behind = (ball.x - c.p.x) * attack > -20
        let ballFromGoal = (ball.x - ownGoalX) * attack
        let incoming = ballV.x * attack < -250
        updateRole(i)

        var target: V2
        var hurry = false
        if botDefend[i] {
            // Tra la palla e la porta: più indietro quando la palla è vicina
            let depth = min(430, max(100, ballFromGoal * 0.3))
            target = V2(ownGoalX + attack * depth, SoccerC.carR)
            // La palla è davanti e a portata: esce a spazzarla
            if behind && abs(toBall.x) < 340 && ballFromGoal < 1000 {
                target = V2(ball.x - attack * 40, ball.y)
                hurry = true
            }
        } else if behind {
            target = V2(ball.x - attack * 60, ball.y)
            hurry = true
        } else {
            // Dalla parte sbagliata: rientra verso la propria porta
            target = V2(ownGoalX + attack * 160, SoccerC.carR)
            hurry = incoming || ballFromGoal < 800
        }
        let dx = target.x - c.p.x
        botReaction[i] -= dt
        var cmd = Command()
        if c.grounded {
            let n = c.groundN
            if n.y > 0.6 {
                if abs(dx) < 45 && !hurry {
                    // Fermo in posizione, col muso verso il campo
                    cmd.stick = V2(c.face * attack < 0 ? attack * 0.3 : 0, 0)
                } else {
                    cmd.stick = V2(max(-1, min(1, dx / 110)), 0)
                }
            } else {
                // Su un muro o sul soffitto: torna giù
                cmd.stick = V2(0, -1)
                if n.y < -0.6 { cmd.stick = V2(dx > 0 ? 1 : -1, 0) }
            }
            // Turbo per le distanze lunghe e per rincorrere una palla che va verso la propria porta
            let chasingBack = incoming && dx * attack < 0 && abs(dx) > 120
            // (mai mentre si frena per girarsi: il turbo spinge sempre in avanti)
            let facingTarget = c.face * dx > 0 && n.y > 0.6
            cmd.boost = c.boost > 15 && facingTarget && (abs(dx) > 450 && (behind || hurry) || chasingBack)
            // Palla bassa sulla strada del rientro: salto per passarle sopra invece di spingerla in porta
            let approach = max(0, (c.v.x - ballV.x) * (toBall.x >= 0 ? 1 : -1))
            let inTheWay = !behind && toBall.x * dx > 0 && ball.y < 200 && approach > 250 && abs(toBall.x) < 110 + approach * 0.3
            // Si salta solo se la palla passa sopra il muso: più in basso la si prende andando dritti
            // …e solo se la si raggiunge: saltare dietro a una palla che scappa lascia la porta vuota
            let closing = abs(toBall.x) < 60 || (c.v.x - ballV.x) * (toBall.x >= 0 ? 1 : -1) > -150
            let above = toBall.y > 95 && toBall.y < 330 && abs(toBall.x) < 150 + abs(ballV.x) * 0.15 && closing
            // Bloccato contro qualcuno: salta per liberarsi
            botStuck[i] = abs(c.v.x) < 120 && abs(dx) > 120 ? botStuck[i] + dt : 0
            if (inTheWay || (above && behind) || botStuck[i] > 0.7) && botReaction[i] <= 0 {
                cmd.jump = true
                botHop[i] = inTheWay
                botReaction[i] = 0.7 + rng.range(0, 0.5)
                botStuck[i] = 0
            }
        } else if botHop[i] {
            // Scavalcando la palla: secondo salto quando ci si passa sopra, muso dritto
            if c.hasAirJump && abs(toBall.x) < 110 && toBall.y > -70 { cmd.jump = true }
        } else {
            // In aria punta il muso alla palla; capriola per colpirla quando è vicina
            cmd.stick = toBall.normalized
            cmd.boost = behind && toBall.len < 500 && toBall.y > 0 && c.boost > 10
            if c.hasAirJump && c.airJumpLeft < SoccerC.airJumpWindow - 0.18 && toBall.len < 210 && behind {
                cmd.jump = true
                cmd.stick = V2(attack, toBall.y > 40 ? 0.6 : 0).normalized
            }
        }
        if c.grounded && !cmd.jump { botHop[i] = false }
        return cmd
    }

    /// Chi della squadra va sulla palla: quello più vicino dalla parte giusta. Un po' di isteresi
    /// evita che i due si scambino il posto a ogni passo.
    private func updateRole(_ i: Int) {
        let team = cars[i].team
        // Quanto ci mette una macchina ad arrivare sulla palla dalla parte giusta (in unità di campo)
        func cost(_ k: Int) -> Double {
            let p = cars[k].p
            let dir: Double = cars[k].team == 0 ? 1 : -1
            let wrongSide = (ball.x - p.x) * dir < -20
            return abs(ball.x - p.x) + abs(ball.y - p.y) * 0.4 + (wrongSide ? 600 : 0)
        }
        guard let mate = cars.indices.first(where: { $0 != i && cars[$0].team == team }), cars[mate].demo == 0 else {
            // Da solo: se l'avversario arriva prima sulla palla, inutile andargli incontro; torna in porta
            let rival = cars.indices.filter { cars[$0].team != team && cars[$0].demo == 0 }.map(cost).min()
            guard let rival else { botDefend[i] = false; return }
            botDefend[i] = cost(i) > rival + (botDefend[i] ? 80 : 260)
            return
        }
        let mine = cost(i), theirs = cost(mate)
        if isBot(mate) {
            if botDefend[i] == botDefend[mate] { botDefend[i] = mine > theirs || (mine == theirs && i > mate); return }
            if botDefend[i] && mine + 150 < theirs { botDefend[i] = false; botDefend[mate] = true }
            if !botDefend[i] && mine > theirs + 150 { botDefend[i] = true; botDefend[mate] = false }
        } else {
            // Con una persona in squadra il computer copre quello che lei lascia scoperto
            botDefend[i] = mine > theirs + (botDefend[i] ? -150 : 150)
        }
    }

    // MARK: Scena e risultato

    func carName(_ i: Int) -> String {
        if i < humans { return playerName(names, i) }
        return SoccerC.botNames[(i - humans) % SoccerC.botNames.count]
    }


    func frameData() -> Data {
        let c = cars.map { car -> [Double] in
            var flags = 0
            if car.grounded { flags |= 1 }
            if car.boosting { flags |= 2 }
            if car.demo > 0 { flags |= 4 }
            if car.flip > 0 { flags |= 8 }
            if car.supersonic { flags |= 16 }
            return [round1(car.p.x), round1(car.p.y), round2(car.phi), car.face, round1(car.boost), Double(flags)]
        }
        return encodeFrame(SoccerFrame(c: c, b: [round1(ball.x), round1(ball.y), round1(ballV.x), round1(ballV.y)],
                                       p: padCooldown.map { $0 == 0 ? 1 : 0 }, s: score, t: round1(time), k: round1(kickoff),
                                       g: goalTimer > 0 ? goalTeam : -1, h: touches, n: humans, m: message, o: over, ot: overtime))
    }

    func result(names: [String]) -> String {
        self.names = names
        let team = { (t: Int) in
            self.cars.indices.filter { self.cars[$0].team == t }.map { self.carName($0) }.joined(separator: " e ")
        }
        if score[0] == score[1] { return "Pareggio \(score[0]) a \(score[1])" }
        let w = score[0] > score[1] ? 0 : 1
        return "Vince \(team(w)) \(max(score[0], score[1])) a \(min(score[0], score[1]))"
    }
}
