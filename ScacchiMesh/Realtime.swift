import Foundation

// Giochi in tempo reale: il telefono del primo giocatore seduto ("host") fa girare la partita
// 30 volte al secondo e manda a tutti la scena; gli altri mandano solo il joystick e i pulsanti.

struct RTInput: Codable, Equatable {
    var p: Int          // posto del giocatore
    var x: Float        // joystick, da -1 a 1 (y verso il basso)
    var y: Float
    var a: Bool         // pulsante principale
    var b: Bool         // pulsante secondario
}

struct RTPacket: Codable {
    var g: String       // gameId: i pacchetti di partite vecchie si ignorano
    var s: Int          // numero progressivo delle scene (millisecondi), per scartare quelle vecchie
    var i: RTInput?
    var f: Data?
}

protocol RealtimeEngine: AnyObject {
    func step(dt: Double, inputs: [Int: RTInput])
    func frameData() -> Data
    var isOver: Bool { get }
    var wantsFrame: Bool { get }
    func result(names: [String]) -> String
}

func makeEngine(_ kind: GameKind, players: Int, seed: UInt64) -> RealtimeEngine? {
    switch kind {
    case .soccer: return SoccerEngine(players: players)
    case .arena: return ArenaEngine(players: players, seed: seed)
    case .trails: return TrailsEngine(players: players)
    case .snake: return SnakeEngine(players: players, seed: seed)
    default: return nil
    }
}

private func r1(_ v: Double) -> Double { (v * 10).rounded() / 10 }

private func name(_ names: [String], _ i: Int) -> String { i < names.count ? names[i] : "Giocatore \(i + 1)" }

private func encode<T: Encodable>(_ v: T) -> Data { (try? JSONEncoder().encode(v)) ?? Data() }

// MARK: - Turbo Calcio

enum SoccerC {
    static let w = 600.0, h = 900.0, goalW = 200.0, carR = 22.0, ballR = 18.0, matchTime = 120.0
}

struct SoccerFrame: Codable {
    var c: [[Double]]     // macchine: x, y, angolo, turbo
    var b: [Double]       // palla: x, y
    var s: [Int]          // punteggio [blu, arancio]
    var t: Double         // secondi rimasti
    var m: String?        // messaggio grande al centro
    var o: Bool           // finita
    var ot: Bool          // golden gol
}

final class SoccerEngine: RealtimeEngine {
    struct Car {
        var x: Double
        var y: Double
        var a: Double
        var vx = 0.0
        var vy = 0.0
        var boost = 100.0
    }

    let players: Int
    var cars: [Car] = []
    var bx = SoccerC.w / 2, by = SoccerC.h / 2, bvx = 0.0, bvy = 0.0
    var score = [0, 0]
    var time = SoccerC.matchTime
    var overtime = false
    var pause = 2.0
    var msg: String? = "Pronti… via!"
    var over = false

    init(players: Int) {
        self.players = max(2, min(4, players))
        kickoff()
    }

    static func team(_ i: Int) -> Int { i % 2 }   // 0 = blu (difende in basso), 1 = arancio

    func kickoff() {
        cars = (0..<players).map { i in
            let t = SoccerEngine.team(i)
            let slot = i / 2
            let teamSize = t == 0 ? (players + 1) / 2 : players / 2
            let x = teamSize == 1 ? SoccerC.w / 2 : (slot == 0 ? SoccerC.w * 0.3 : SoccerC.w * 0.7)
            let y = t == 0 ? SoccerC.h * 0.8 : SoccerC.h * 0.2
            return Car(x: x, y: y, a: t == 0 ? -Double.pi / 2 : Double.pi / 2)
        }
        bx = SoccerC.w / 2; by = SoccerC.h / 2; bvx = 0; bvy = 0
    }

    var isOver: Bool { over }
    var wantsFrame: Bool { true }

    func step(dt: Double, inputs: [Int: RTInput]) {
        if over { return }
        if pause > 0 {
            pause -= dt
            if pause <= 0 { msg = nil }
            return
        }
        if !overtime {
            time -= dt
            if time <= 0 {
                time = 0
                if score[0] != score[1] { finish(); return }
                overtime = true
                msg = "Golden gol!"
                pause = 1.5
                kickoff()
                return
            }
        }
        for i in cars.indices { drive(i, inputs[i], dt) }
        for i in cars.indices { for j in cars.indices where j > i { collideCars(i, j) } }
        moveBall(dt)
    }

    private func drive(_ i: Int, _ input: RTInput?, _ dt: Double) {
        var c = cars[i]
        let ix = Double(input?.x ?? 0), iy = Double(input?.y ?? 0)
        let m = min(1, hypot(ix, iy))
        let boosting = (input?.b ?? false) && c.boost > 1
        if m > 0.15 {
            var d = atan2(iy, ix) - c.a
            while d > Double.pi { d -= 2 * Double.pi }
            while d < -Double.pi { d += 2 * Double.pi }
            let turn = 6.0 * dt
            c.a += max(-turn, min(turn, d))
        }
        let throttle = boosting ? 1.0 : (m > 0.15 ? m : 0)
        let acc = (boosting ? 1500.0 : 800.0) * throttle
        c.vx += cos(c.a) * acc * dt
        c.vy += sin(c.a) * acc * dt
        c.boost = boosting ? max(0, c.boost - 45 * dt) : min(100, c.boost + 12 * dt)

        // Aderenza: la macchina va dove punta, non scivola di lato.
        let fx = cos(c.a), fy = sin(c.a)
        let fwd = (c.vx * fx + c.vy * fy) * exp(-1.2 * dt)
        let side = (-c.vx * fy + c.vy * fx) * exp(-7 * dt)
        c.vx = fwd * fx - side * fy
        c.vy = fwd * fy + side * fx
        let maxS = boosting ? 680.0 : 430.0
        let sp = hypot(c.vx, c.vy)
        if sp > maxS {
            let k = max(maxS / sp, exp(-3 * dt))
            c.vx *= k; c.vy *= k
        }
        c.x += c.vx * dt
        c.y += c.vy * dt
        let r = SoccerC.carR
        if c.x < r { c.x = r; c.vx = abs(c.vx) * 0.3 }
        if c.x > SoccerC.w - r { c.x = SoccerC.w - r; c.vx = -abs(c.vx) * 0.3 }
        if c.y < r { c.y = r; c.vy = abs(c.vy) * 0.3 }
        if c.y > SoccerC.h - r { c.y = SoccerC.h - r; c.vy = -abs(c.vy) * 0.3 }
        cars[i] = c
    }

    private func collideCars(_ i: Int, _ j: Int) {
        let dx = cars[j].x - cars[i].x, dy = cars[j].y - cars[i].y
        let dist = hypot(dx, dy), minD = 2 * SoccerC.carR
        guard dist < minD, dist > 0.001 else { return }
        let nx = dx / dist, ny = dy / dist
        let push = (minD - dist) / 2
        cars[i].x -= nx * push; cars[i].y -= ny * push
        cars[j].x += nx * push; cars[j].y += ny * push
        let rel = (cars[i].vx - cars[j].vx) * nx + (cars[i].vy - cars[j].vy) * ny
        if rel > 0 {
            cars[i].vx -= nx * rel; cars[i].vy -= ny * rel
            cars[j].vx += nx * rel; cars[j].vy += ny * rel
        }
    }

    private func moveBall(_ dt: Double) {
        bvx *= exp(-0.45 * dt)
        bvy *= exp(-0.45 * dt)
        bx += bvx * dt
        by += bvy * dt
        for i in cars.indices { hitBall(i) }
        let sp = hypot(bvx, bvy)
        if sp > 1100 { bvx *= 1100 / sp; bvy *= 1100 / sp }

        let r = SoccerC.ballR
        let left = SoccerC.w / 2 - SoccerC.goalW / 2, right = SoccerC.w / 2 + SoccerC.goalW / 2
        let inMouth = bx > left && bx < right
        if bx < r { bx = r; bvx = abs(bvx) * 0.85 }
        if bx > SoccerC.w - r { bx = SoccerC.w - r; bvx = -abs(bvx) * 0.85 }
        if by < r {
            if inMouth {
                bx = min(max(bx, left + r), right - r)
                if by < -r { goal(0); return }
            } else { by = r; bvy = abs(bvy) * 0.85 }
        }
        if by > SoccerC.h - r {
            if inMouth {
                bx = min(max(bx, left + r), right - r)
                if by > SoccerC.h + r { goal(1); return }
            } else { by = SoccerC.h - r; bvy = -abs(bvy) * 0.85 }
        }
    }

    private func hitBall(_ i: Int) {
        let c = cars[i]
        let dx = bx - c.x, dy = by - c.y
        let dist = hypot(dx, dy), minD = SoccerC.carR + SoccerC.ballR
        guard dist < minD, dist > 0.001 else { return }
        let nx = dx / dist, ny = dy / dist
        bx = c.x + nx * minD
        by = c.y + ny * minD
        let rel = (c.vx - bvx) * nx + (c.vy - bvy) * ny
        if rel > 0 {
            let j = rel * 1.6 + 60
            bvx += nx * j; bvy += ny * j
            cars[i].vx -= nx * rel * 0.25
            cars[i].vy -= ny * rel * 0.25
        }
    }

    // team = squadra che segna (0 = blu segna in alto)
    func goal(_ team: Int) {
        score[team] += 1
        msg = team == 0 ? "GOL dei Blu!" : "GOL degli Arancio!"
        if overtime { finish(); return }
        pause = 2.5
        kickoff()
    }

    private func finish() {
        over = true
        if score[0] == score[1] { msg = "Pareggio!" } else { msg = score[0] > score[1] ? "Vincono i Blu!" : "Vincono gli Arancio!" }
    }

    func frameData() -> Data {
        encode(SoccerFrame(c: cars.map { [r1($0.x), r1($0.y), (($0.a * 100).rounded() / 100), r1($0.boost)] },
                           b: [r1(bx), r1(by)], s: score, t: r1(time), m: msg, o: over, ot: overtime))
    }

    func result(names: [String]) -> String {
        func team(_ t: Int) -> String {
            (0..<players).filter { SoccerEngine.team($0) == t }.map { name(names, $0) }.joined(separator: " e ")
        }
        let line = "Blu \(score[0]) – \(score[1]) Arancio"
        if score[0] == score[1] { return "Pareggio! \(line)" }
        let w = score[0] > score[1] ? 0 : 1
        return "Vince \(team(w))! \(line)"
    }
}

// MARK: - Rissa in Arena

struct ArenaRect {
    let x: Double, y: Double, w: Double, h: Double
    func contains(_ px: Double, _ py: Double) -> Bool { px >= x && px <= x + w && py >= y && py <= y + h }
}

enum ArenaC {
    static let w = 600.0, h = 900.0, r = 20.0, speed = 230.0
    static let bulletSpeed = 650.0, range = 430.0, damage = 25.0, matchTime = 120.0, koToWin = 10
    static let blocks: [ArenaRect] = [
        ArenaRect(x: 90, y: 180, w: 140, h: 36), ArenaRect(x: 370, y: 180, w: 140, h: 36),
        ArenaRect(x: 250, y: 400, w: 100, h: 100),
        ArenaRect(x: 0, y: 432, w: 110, h: 36), ArenaRect(x: 490, y: 432, w: 110, h: 36),
        ArenaRect(x: 90, y: 684, w: 140, h: 36), ArenaRect(x: 370, y: 684, w: 140, h: 36),
    ]
    static let spawns: [(Double, Double)] = [(60, 840), (540, 60), (540, 840), (60, 60)]
}

struct ArenaFrame: Codable {
    var p: [[Double]]     // x, y, vita, vivo(1/0), colpi, super, KO, direzione
    var b: [[Double]]     // proiettili: x, y, proprietario, velocità x, velocità y
    var t: Double
    var m: String?
    var o: Bool
}

final class ArenaEngine: RealtimeEngine {
    struct Fighter {
        var x: Double, y: Double
        var hp = 100.0
        var alive = true
        var respawn = 0.0
        var ammo = 3.0
        var superCharge = 0.0
        var kos = 0
        var face = 0.0
        var sinceHit = 10.0
        var prevA = false
        var prevB = false
    }

    struct Bullet {
        var x: Double, y: Double, vx: Double, vy: Double
        var owner: Int
        var left: Double
        var damage: Double
    }

    let players: Int
    var fighters: [Fighter]
    var bullets: [Bullet] = []
    var time = ArenaC.matchTime
    var msg: String? = "Combattete!"
    var msgTimer = 1.5
    var over = false

    init(players: Int, seed: UInt64) {
        self.players = max(2, min(4, players))
        fighters = (0..<self.players).map { i in
            let s = ArenaC.spawns[i]
            return Fighter(x: s.0, y: s.1, face: s.1 > 450 ? -Double.pi / 2 : Double.pi / 2)
        }
    }

    var isOver: Bool { over }
    var wantsFrame: Bool { true }

    static func blocked(_ x: Double, _ y: Double) -> Bool {
        x < 0 || y < 0 || x > ArenaC.w || y > ArenaC.h || ArenaC.blocks.contains { $0.contains(x, y) }
    }

    // Spinge un cerchio fuori dai blocchi e dentro l'arena.
    static func resolve(_ x: inout Double, _ y: inout Double, _ r: Double) {
        x = min(max(x, r), ArenaC.w - r)
        y = min(max(y, r), ArenaC.h - r)
        for b in ArenaC.blocks {
            let cx = min(max(x, b.x), b.x + b.w), cy = min(max(y, b.y), b.y + b.h)
            let dx = x - cx, dy = y - cy
            let d = hypot(dx, dy)
            if d < r {
                if d > 0.001 {
                    x = cx + dx / d * r
                    y = cy + dy / d * r
                } else {
                    // centro dentro il blocco: esce dal lato più vicino
                    let opts = [(x - b.x, -1.0, 0.0), (b.x + b.w - x, 1.0, 0.0), (y - b.y, 0.0, -1.0), (b.y + b.h - y, 0.0, 1.0)]
                    let best = opts.min { $0.0 < $1.0 }!
                    x += best.1 * (best.0 + r)
                    y += best.2 * (best.0 + r)
                }
            }
        }
    }

    func step(dt: Double, inputs: [Int: RTInput]) {
        if over { return }
        if msgTimer > 0 { msgTimer -= dt; if msgTimer <= 0 { msg = nil } }
        time -= dt
        if time <= 0 { time = 0; finish(); return }

        for i in fighters.indices {
            var f = fighters[i]
            let input = inputs[i]
            if !f.alive {
                f.respawn -= dt
                if f.respawn <= 0 {
                    let s = ArenaC.spawns[i]
                    f.x = s.0; f.y = s.1; f.hp = 100; f.alive = true; f.ammo = 3; f.sinceHit = 10
                }
                f.prevA = input?.a ?? false
                f.prevB = input?.b ?? false
                fighters[i] = f
                continue
            }
            let ix = Double(input?.x ?? 0), iy = Double(input?.y ?? 0)
            let m = min(1, hypot(ix, iy))
            if m > 0.12 {
                let a = atan2(iy, ix)
                f.face = a
                f.x += cos(a) * ArenaC.speed * m * dt
                f.y += sin(a) * ArenaC.speed * m * dt
                ArenaEngine.resolve(&f.x, &f.y, ArenaC.r)
            }
            f.ammo = min(3, f.ammo + 0.9 * dt)
            f.sinceHit += dt
            if f.sinceHit > 3 && f.hp < 100 { f.hp = min(100, f.hp + 20 * dt) }

            let a = input?.a ?? false, b = input?.b ?? false
            if a && !f.prevA && f.ammo >= 1 {
                f.ammo -= 1
                let aim = aimAngle(i, f)
                f.face = aim
                for spread in [-0.07, 0.0, 0.07] {
                    bullets.append(Bullet(x: f.x + cos(aim + spread) * 24, y: f.y + sin(aim + spread) * 24,
                                          vx: cos(aim + spread) * ArenaC.bulletSpeed, vy: sin(aim + spread) * ArenaC.bulletSpeed,
                                          owner: i, left: ArenaC.range, damage: ArenaC.damage / 2))
                }
            }
            if b && !f.prevB && f.superCharge >= 100 {
                f.superCharge = 0
                for k in 0..<12 {
                    let ang = Double(k) / 12 * 2 * Double.pi
                    bullets.append(Bullet(x: f.x, y: f.y, vx: cos(ang) * ArenaC.bulletSpeed * 0.8, vy: sin(ang) * ArenaC.bulletSpeed * 0.8,
                                          owner: i, left: ArenaC.range * 0.8, damage: 30))
                }
            }
            f.prevA = a
            f.prevB = b
            fighters[i] = f
        }
        moveBullets(dt)
    }

    // Mira automatica: il nemico vivo più vicino a portata, altrimenti dove guardi.
    private func aimAngle(_ i: Int, _ f: Fighter) -> Double {
        var best: (Double, Double)? = nil
        for (j, o) in fighters.enumerated() where j != i && o.alive {
            let d = hypot(o.x - f.x, o.y - f.y)
            if d < ArenaC.range + 40, best == nil || d < best!.0 { best = (d, atan2(o.y - f.y, o.x - f.x)) }
        }
        return best?.1 ?? f.face
    }

    private func moveBullets(_ dt: Double) {
        var keep: [Bullet] = []
        for var b in bullets {
            b.x += b.vx * dt
            b.y += b.vy * dt
            b.left -= hypot(b.vx, b.vy) * dt
            if b.left <= 0 || ArenaEngine.blocked(b.x, b.y) { continue }
            var hit = false
            for j in fighters.indices where j != b.owner && fighters[j].alive {
                if hypot(fighters[j].x - b.x, fighters[j].y - b.y) < ArenaC.r + 6 {
                    hit = true
                    fighters[j].hp -= b.damage
                    fighters[j].sinceHit = 0
                    fighters[b.owner].superCharge = min(100, fighters[b.owner].superCharge + 10)
                    if fighters[j].hp <= 0 {
                        fighters[j].alive = false
                        fighters[j].respawn = 3
                        fighters[b.owner].kos += 1
                        if fighters[b.owner].kos >= ArenaC.koToWin { finish() }
                    }
                    break
                }
            }
            if !hit { keep.append(b) }
        }
        bullets = keep
    }

    private func finish() {
        over = true
        msg = "Fine!"
        msgTimer = 0
    }

    func frameData() -> Data {
        encode(ArenaFrame(
            p: fighters.map { [r1($0.x), r1($0.y), r1($0.hp), $0.alive ? 1 : 0, r1($0.ammo), r1($0.superCharge), Double($0.kos), (($0.face * 100).rounded() / 100)] },
            b: bullets.map { [r1($0.x), r1($0.y), Double($0.owner), r1($0.vx), r1($0.vy)] },
            t: r1(time), m: msg, o: over))
    }

    func result(names: [String]) -> String {
        let top = fighters.map(\.kos).max() ?? 0
        let winners = fighters.indices.filter { fighters[$0].kos == top }
        let list = fighters.indices.map { "\(name(names, $0)) \(fighters[$0].kos)" }.joined(separator: " · ")
        if winners.count == 1 { return "Vince \(name(names, winners[0]))! KO: \(list)" }
        return "Pareggio! KO: \(list)"
    }
}

// MARK: - Scie di luce

enum TrailsC {
    static let cols = 30, rows = 45, tick = 0.11, winsNeeded = 3
}

struct TrailsFrame: Codable {
    var g: String         // griglia: "." vuota, "0"…"3" scia del giocatore
    var h: [[Int]]        // teste: x, y, vivo
    var w: [Int]          // round vinti
    var m: String?
    var o: Bool
    var rw: Int? = nil    // chi ha vinto l'ultimo round (il nome lo mette lo schermo)
}

final class TrailsEngine: RealtimeEngine {
    struct Rider {
        var x: Int, y: Int, dx: Int, dy: Int
        var alive = true
        var wantX: Int
        var wantY: Int
    }

    let players: Int
    var grid: [Int8]
    var riders: [Rider] = []
    var wins: [Int]
    var acc = 0.0
    var pause = 2.0
    var msg: String? = "Pronti…"
    var over = false
    private var dirty = true
    private var sinceFrame = 0

    init(players: Int) {
        self.players = max(2, min(4, players))
        grid = [Int8](repeating: -1, count: TrailsC.cols * TrailsC.rows)
        wins = [Int](repeating: 0, count: self.players)
        resetRound()
    }

    func resetRound() {
        grid = [Int8](repeating: -1, count: TrailsC.cols * TrailsC.rows)
        let c = TrailsC.cols, r = TrailsC.rows
        let starts = [(4, r - 5, 0, -1), (c - 5, 4, 0, 1), (4, 4, 1, 0), (c - 5, r - 5, -1, 0)]
        riders = (0..<players).map { i in
            let s = starts[i]
            return Rider(x: s.0, y: s.1, dx: s.2, dy: s.3, wantX: s.2, wantY: s.3)
        }
        for (i, rd) in riders.enumerated() { grid[rd.y * c + rd.x] = Int8(i) }
        acc = 0
        dirty = true
    }

    var isOver: Bool { over }

    var wantsFrame: Bool {
        sinceFrame += 1
        if dirty || sinceFrame >= 15 {
            dirty = false
            sinceFrame = 0
            return true
        }
        return false
    }

    func step(dt: Double, inputs: [Int: RTInput]) {
        if over { return }
        // Direzione voluta dal joystick (si applica al prossimo passo; vietata l'inversione).
        for i in riders.indices {
            guard let inp = inputs[i] else { continue }
            let ix = Double(inp.x), iy = Double(inp.y)
            var nx = 0, ny = 0
            if abs(ix) > abs(iy), abs(ix) > 0.4 { nx = ix > 0 ? 1 : -1 } else if abs(iy) > 0.4 { ny = iy > 0 ? 1 : -1 }
            if nx != 0 || ny != 0, !(nx == -riders[i].dx && ny == -riders[i].dy) {
                riders[i].wantX = nx
                riders[i].wantY = ny
            }
        }
        if pause > 0 {
            pause -= dt
            if pause <= 0 {
                if wins.contains(where: { $0 >= TrailsC.winsNeeded }) { over = true; return }
                msg = nil
                resetRound()
            }
            return
        }
        acc += dt
        while acc >= TrailsC.tick && pause <= 0 {
            acc -= TrailsC.tick
            advance()
        }
    }

    func advance() {
        let c = TrailsC.cols, r = TrailsC.rows
        var next: [Int: (Int, Int)] = [:]
        for i in riders.indices where riders[i].alive {
            riders[i].dx = riders[i].wantX
            riders[i].dy = riders[i].wantY
            next[i] = (riders[i].x + riders[i].dx, riders[i].y + riders[i].dy)
        }
        var dead = Set<Int>()
        for (i, p) in next {
            if p.0 < 0 || p.1 < 0 || p.0 >= c || p.1 >= r || grid[p.1 * c + p.0] >= 0 { dead.insert(i) }
            for (j, q) in next where j != i && q == p { dead.insert(i) }   // scontro frontale
        }
        for (i, p) in next {
            if dead.contains(i) {
                riders[i].alive = false
            } else {
                riders[i].x = p.0
                riders[i].y = p.1
                grid[p.1 * c + p.0] = Int8(i)
            }
        }
        dirty = true
        let alive = riders.indices.filter { riders[$0].alive }
        if alive.count <= 1 {
            if let w = alive.first {
                wins[w] += 1
                msg = "ROUND"
                winnerOfRound = w
            } else {
                msg = "Tutti fuori!"
                winnerOfRound = nil
            }
            pause = 2.5
        }
    }

    var winnerOfRound: Int? = nil

    func frameData() -> Data {
        let g = String(grid.map { $0 < 0 ? Character(".") : Character(String($0)) })
        return encode(TrailsFrame(g: g, h: riders.map { [$0.x, $0.y, $0.alive ? 1 : 0] }, w: wins, m: msg, o: over, rw: winnerOfRound))
    }

    func result(names: [String]) -> String {
        let top = wins.max() ?? 0
        let list = wins.indices.map { "\(name(names, $0)) \(wins[$0])" }.joined(separator: " · ")
        if let w = wins.firstIndex(of: top), wins.filter({ $0 == top }).count == 1 { return "Vince \(name(names, w))! Round: \(list)" }
        return "Pareggio! Round: \(list)"
    }
}

// MARK: - Motore sul telefono host

final class RealtimeHost {
    private(set) var engine: RealtimeEngine?
    private var inputs: [Int: RTInput] = [:]
    private var timer: Timer?
    private weak var mesh: Mesh?
    private var gameId = ""

    func start(mesh: Mesh) {
        guard engine == nil || gameId != mesh.state.gameId else { return }
        stop()
        guard let e = makeEngine(mesh.state.kind, players: mesh.state.players.count, seed: stableSeed(mesh.state.gameId)) else { return }
        self.mesh = mesh
        engine = e
        gameId = mesh.state.gameId
        inputs = [:]
        mesh.onInput = { [weak self] i in self?.inputs[i.p] = i }
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        engine = nil
        mesh?.onInput = nil
    }

    private func tick() {
        guard let e = engine, let mesh else { return }
        guard mesh.state.gameId == gameId, mesh.isRealtimeRunning else { stop(); return }
        e.step(dt: 1.0 / 30, inputs: inputs)
        if e.wantsFrame || e.isOver { mesh.sendFrame(e.frameData()) }
        if e.isOver {
            let text = e.result(names: mesh.state.players)
            // Lascia vedere la scena finale per un attimo, poi registra il risultato per tutti.
            timer?.invalidate()
            timer = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                self?.mesh?.finishRealtime(text)
                self?.engine = nil
            }
        }
    }
}
