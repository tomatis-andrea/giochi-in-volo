import Foundation

// Serpentoni: il motore che gira sul telefono host.
// Arena rotonda nello spazio. Ognuno guida un serpente: mangia le palline luminose per allungarsi,
// se la testa tocca il corpo di un altro è fuori e diventa cibo. I serpenti del computer
// riempiono l'arena, così è divertente anche in due (o da soli).

enum SnakeC {
    static let radius = 1500.0
    static let total = 8            // serpenti nell'arena (persone + computer)
    static let foodSlots = 540
    static let regularFood = 360    // i primi posti sono il cibo normale, gli altri quello lasciato dai serpenti
    static let speed = 150.0
    static let boostSpeed = 290.0
    static let turnRate = 4.2
    static let startLength = 10.0
    static let matchTime = 180.0
    static let spacing = 6.0
    static let respawnTime = 3.0
    static let botNames = ["Pitone", "Vipera", "Cobra", "Biscia", "Anaconda", "Mamba", "Boa", "Aspide"]

    /// Lunghezza del corpo in punti dell'arena.
    static func bodyLength(_ length: Double) -> Double { 70 + length * 1.6 }
    /// Spessore del corpo: cresce piano piano.
    static func width(_ length: Double) -> Double { 18 + min(26, (max(0, length)).squareRoot() * 1.1) }

    static func name(_ i: Int, humans: Int, names: [String]) -> String {
        if i < humans { return playerName(names, i) }
        return botNames[(i - humans) % botNames.count]
    }

    static func wrap(_ a: Double) -> Double {
        var d = a.truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
        return d
    }
}

struct SnakeFrame: Codable {
    var s: [[Double]]     // serpenti: x, y, angolo, lunghezza, vivo, turbo, nascita (cambia quando rinasce), KO, record
    var f: [[Int]]        // palline: posto, x, y, valore (0 = mangiata)
    var t: Double
    var m: String?
    var o: Bool
}

final class SnakeEngine: RealtimeEngine {
    struct Pt { var x: Double; var y: Double }

    struct Snake {
        var x: Double
        var y: Double
        var angle: Double
        var target: Double
        var length = SnakeC.startLength
        var path: [Pt] = []          // punti del corpo, dal collo alla coda
        var alive = true
        var respawn = 0.0
        var boost = false
        var gen = 0
        var kills = 0
        var best = SnakeC.startLength
        var dropTimer = 0.0
        var botTimer = 0.0
        var steerSide = 1.0
        var bot: Bool
    }

    struct Food { var x: Double; var y: Double; var v: Int }

    let humans: Int
    var names: [String] = []
    /// Posti guidati dal computer anche se seduti (anteprime e video automatici).
    var autopilot: Set<Int> = [] {
        didSet { for i in snakes.indices { snakes[i].bot = i >= humans || autopilot.contains(i) } }
    }
    private(set) var snakes: [Snake] = []
    private(set) var food: [Food] = []
    private var changed: [Int: Int] = [:]   // posto → scena in cui è cambiato
    private var frameNo = 0
    private var dropCursor = SnakeC.regularFood
    private var rng: SplitMix
    private(set) var time = SnakeC.matchTime
    private var msg: String? = "Mangia e cresci!"
    private var msgTimer = 2.0
    private var over = false

    init(players: Int, seed: UInt64) {
        humans = max(1, min(6, players))
        rng = SplitMix(state: seed &+ 99)
        let n = max(SnakeC.total, humans)
        for i in 0..<n {
            // In cerchio, tutti nello stesso verso: all'inizio nessuno è addosso a un altro.
            let a = Double(i) / Double(n) * 2 * Double.pi
            let r = SnakeC.radius * 0.45
            let heading = SnakeC.wrap(a + Double.pi / 2)
            var s = Snake(x: cos(a) * r, y: sin(a) * r, angle: heading, target: heading, bot: i >= humans)
            SnakeEngine.layTail(&s)
            snakes.append(s)
        }
        food = Array(repeating: Food(x: 0, y: 0, v: 0), count: SnakeC.foodSlots)
        for i in 0..<SnakeC.regularFood { placeRegular(i) }
    }

    var isOver: Bool { over }
    var wantsFrame: Bool { true }

    // MARK: Aiuti per i test

    func place(_ i: Int, x: Double, y: Double, angle: Double, length: Double? = nil) {
        snakes[i].x = x
        snakes[i].y = y
        snakes[i].angle = angle
        snakes[i].target = angle
        if let length { snakes[i].length = length }
        SnakeEngine.layTail(&snakes[i])
    }

    func putFood(_ slot: Int, x: Double, y: Double, v: Int) {
        food[slot] = Food(x: x, y: y, v: v)
        changed[slot] = frameNo
    }

    func clearFood() {
        for k in food.indices { food[k].v = 0 }
    }

    // MARK: Passo della simulazione

    func step(dt: Double, inputs: [Int: RTInput]) {
        if over { return }
        frameNo += 1
        if msgTimer > 0 { msgTimer -= dt; if msgTimer <= 0 { msg = nil } }
        time -= dt
        if time <= 0 {
            time = 0
            over = true
            msg = "Fine!"
            return
        }
        for i in snakes.indices {
            if !snakes[i].alive {
                snakes[i].respawn -= dt
                if snakes[i].respawn <= 0 { respawnSnake(i) }
                continue
            }
            if snakes[i].bot {
                think(i, dt)
            } else if let inp = inputs[i] {
                let ix = Double(inp.x), iy = Double(inp.y)
                if hypot(ix, iy) > 0.25 { snakes[i].target = atan2(iy, ix) }   // joystick lasciato: continua dritto
                snakes[i].boost = inp.b || inp.a
            }
            move(i, dt)
        }
        eat()
        collide()
        for i in snakes.indices { snakes[i].best = max(snakes[i].best, snakes[i].length) }
    }

    private func rand() -> Double { Double(rng.next() % 1_000_000) / 1_000_000 }

    private static func layTail(_ s: inout Snake) {
        s.path = []
        let len = SnakeC.bodyLength(s.length)
        var d = SnakeC.spacing
        while d <= len {
            s.path.append(Pt(x: s.x - cos(s.angle) * d, y: s.y - sin(s.angle) * d))
            d += SnakeC.spacing
        }
    }

    private func placeRegular(_ k: Int) {
        let r = (SnakeC.radius - 50) * rand().squareRoot()
        let a = rand() * 2 * Double.pi
        food[k] = Food(x: cos(a) * r, y: sin(a) * r, v: 1 + Int(rng.next() % 3))
        changed[k] = frameNo
    }

    private func dropFood(_ x: Double, _ y: Double, _ v: Int) {
        guard hypot(x, y) < SnakeC.radius - 20 else { return }
        let n = SnakeC.foodSlots - SnakeC.regularFood
        for step in 0..<n {
            let k = SnakeC.regularFood + (dropCursor - SnakeC.regularFood + step) % n
            if food[k].v == 0 {
                food[k] = Food(x: x, y: y, v: v)
                changed[k] = frameNo
                dropCursor = k + 1 >= SnakeC.foodSlots ? SnakeC.regularFood : k + 1
                return
            }
        }
    }

    private func move(_ i: Int, _ dt: Double) {
        var s = snakes[i]
        let boosting = s.boost && s.length > SnakeC.startLength + 3
        let diff = SnakeC.wrap(s.target - s.angle)
        let maxTurn = SnakeC.turnRate * dt / (1 + s.length / 500) * (boosting ? 0.85 : 1)
        s.angle = SnakeC.wrap(s.angle + max(-maxTurn, min(maxTurn, diff)))
        let v = boosting ? SnakeC.boostSpeed : SnakeC.speed
        s.x += cos(s.angle) * v * dt
        s.y += sin(s.angle) * v * dt
        if boosting {
            // Il turbo costa: il serpente si accorcia e lascia palline dietro di sé.
            s.length -= 6 * dt
            s.dropTimer += dt
            if s.dropTimer > 0.2, let tail = s.path.last {
                s.dropTimer = 0
                dropFood(tail.x, tail.y, 1)
            }
        }
        if let first = s.path.first {
            if hypot(s.x - first.x, s.y - first.y) >= SnakeC.spacing { s.path.insert(Pt(x: s.x, y: s.y), at: 0) }
        } else {
            s.path.insert(Pt(x: s.x, y: s.y), at: 0)
        }
        let maxLen = SnakeC.bodyLength(s.length)
        var acc = hypot(s.x - s.path[0].x, s.y - s.path[0].y)
        var keep = 1
        while keep < s.path.count {
            acc += hypot(s.path[keep].x - s.path[keep - 1].x, s.path[keep].y - s.path[keep - 1].y)
            if acc > maxLen { break }
            keep += 1
        }
        if keep < s.path.count { s.path.removeSubrange(keep...) }
        snakes[i] = s
    }

    private func eat() {
        for i in snakes.indices where snakes[i].alive {
            let sx = snakes[i].x, sy = snakes[i].y
            let reach = SnakeC.width(snakes[i].length) / 2 + 14
            for k in food.indices where food[k].v > 0 {
                let dx = food[k].x - sx, dy = food[k].y - sy
                let r = reach + Double(food[k].v)
                if abs(dx) > r || abs(dy) > r || dx * dx + dy * dy > r * r { continue }
                snakes[i].length += Double(food[k].v)
                if k < SnakeC.regularFood {
                    placeRegular(k)
                } else {
                    food[k].v = 0
                    changed[k] = frameNo
                }
            }
        }
    }

    private func collide() {
        var deaths: [(victim: Int, killer: Int?)] = []
        for i in snakes.indices where snakes[i].alive {
            let a = snakes[i]
            let wa = SnakeC.width(a.length)
            if hypot(a.x, a.y) > SnakeC.radius - wa / 2 {
                deaths.append((victim: i, killer: nil))
                continue
            }
            var killer: Int? = nil
            for j in snakes.indices where j != i && snakes[j].alive {
                let b = snakes[j]
                let hit = (wa + SnakeC.width(b.length)) * 0.5 * 0.8
                let headGap = hypot(a.x - b.x, a.y - b.y)
                if headGap > SnakeC.bodyLength(b.length) + hit + 10 { continue }
                if headGap < hit { killer = j; break }    // testa contro testa: escono tutti e due
                for p in b.path where abs(p.x - a.x) < hit && abs(p.y - a.y) < hit {
                    if hypot(p.x - a.x, p.y - a.y) < hit { killer = j; break }
                }
                if killer != nil { break }
            }
            if let killer { deaths.append((victim: i, killer: killer)) }
        }
        for d in deaths { kill(d.victim, by: d.killer) }
    }

    private func kill(_ i: Int, by killer: Int?) {
        guard snakes[i].alive else { return }
        let s = snakes[i]
        snakes[i].alive = false
        snakes[i].respawn = SnakeC.respawnTime
        snakes[i].boost = false
        // Diventa cibo lungo tutto il corpo
        let pts = [Pt(x: s.x, y: s.y)] + s.path
        let total = max(8.0, s.length * 0.7)
        let n = max(1, (pts.count + 1) / 2)
        let each = max(2, min(12, Int((total / Double(n)).rounded())))
        for (k, p) in pts.enumerated() where k % 2 == 0 {
            dropFood(p.x + (rand() - 0.5) * 14, p.y + (rand() - 0.5) * 14, each)
        }
        snakes[i].path = []
        if let k = killer, k != i { snakes[k].kills += 1 }
    }

    private func respawnSnake(_ i: Int) {
        var best = (x: 0.0, y: 0.0, gap: -1.0)
        for _ in 0..<24 {
            let r = SnakeC.radius * 0.8 * rand().squareRoot()
            let a = rand() * 2 * Double.pi
            let x = cos(a) * r, y = sin(a) * r
            var nearest = Double.greatestFiniteMagnitude
            for (j, o) in snakes.enumerated() where j != i && o.alive {
                nearest = min(nearest, hypot(o.x - x, o.y - y))
                for p in o.path where abs(p.x - x) < 250 && abs(p.y - y) < 250 {
                    nearest = min(nearest, hypot(p.x - x, p.y - y))
                }
            }
            if nearest > best.gap { best = (x: x, y: y, gap: nearest) }
            if nearest > 450 { break }
        }
        var s = snakes[i]
        s.x = best.x
        s.y = best.y
        s.angle = SnakeC.wrap(atan2(-s.y, -s.x) + (rand() - 0.5))   // più o meno verso il centro
        s.target = s.angle
        s.length = SnakeC.startLength
        s.alive = true
        s.boost = false
        s.gen += 1
        SnakeEngine.layTail(&s)
        snakes[i] = s
    }

    // MARK: Serpenti del computer

    private func think(_ i: Int, _ dt: Double) {
        var s = snakes[i]
        s.botTimer -= dt
        if s.botTimer <= 0 {
            s.botTimer = 0.3 + rand() * 0.4
            var bestScore = 0.0
            var aim: Double? = nil
            var bigClose = false
            for f in food where f.v > 0 {
                let dx = f.x - s.x, dy = f.y - s.y
                if abs(dx) > 450 || abs(dy) > 450 { continue }
                let d = max(20, hypot(dx, dy))
                let score = Double(f.v) / d
                if score > bestScore {
                    bestScore = score
                    aim = atan2(dy, dx)
                    bigClose = f.v >= 4 && d < 260
                }
            }
            if let aim {
                s.target = aim
            } else if rand() < 0.3 {
                s.target = SnakeC.wrap(s.angle + (rand() - 0.5) * 2)
            }
            s.boost = bigClose && s.length > 25 && rand() < 0.6
        }
        let w = SnakeC.width(s.length)
        let look = 70 + w * 1.5
        if hypot(s.x, s.y) > SnakeC.radius - 220 {
            s.target = atan2(-s.y, -s.x)
        } else if danger(i, s.x + cos(s.angle) * look, s.y + sin(s.angle) * look, w) {
            let left = s.angle - 1.1, right = s.angle + 1.1
            let leftFree = !danger(i, s.x + cos(left) * look, s.y + sin(left) * look, w)
            let rightFree = !danger(i, s.x + cos(right) * look, s.y + sin(right) * look, w)
            if leftFree && !rightFree { s.steerSide = -1 } else if rightFree && !leftFree { s.steerSide = 1 }
            s.target = SnakeC.wrap(s.angle + 1.4 * s.steerSide)
            s.boost = false
        }
        snakes[i] = s
    }

    private func danger(_ i: Int, _ x: Double, _ y: Double, _ w: Double) -> Bool {
        if hypot(x, y) > SnakeC.radius - w { return true }
        for (j, o) in snakes.enumerated() where j != i && o.alive {
            let r = (w + SnakeC.width(o.length)) * 0.5 + 10
            let gap = hypot(o.x - x, o.y - y)
            if gap < r + 10 { return true }
            if gap > SnakeC.bodyLength(o.length) + r { continue }
            for p in o.path where abs(p.x - x) < r && abs(p.y - y) < r { return true }
        }
        return false
    }

    // MARK: Scena per gli altri telefoni

    func frameData() -> Data {
        // Le palline cambiate partono per mezzo secondo di fila (qualche scena può perdersi);
        // in più, a rotazione, un decimo dei posti per scena: in un terzo di secondo sono ripassati tutti.
        let window = SnakeC.foodSlots / 10
        let start = (frameNo * window) % SnakeC.foodSlots
        var sent = Set<Int>()
        for k in 0..<window { sent.insert((start + k) % SnakeC.foodSlots) }
        changed = changed.filter { frameNo - $0.value <= 15 }
        for idx in changed.keys { sent.insert(idx) }
        let f = sent.sorted().map { k in [k, Int(food[k].x.rounded()), Int(food[k].y.rounded()), food[k].v] }
        let s = snakes.map { sn -> [Double] in
            let boosting = sn.alive && sn.boost && sn.length > SnakeC.startLength + 3
            return [round1(sn.x), round1(sn.y), (sn.angle * 100).rounded() / 100, round1(sn.length),
                    sn.alive ? 1 : 0, boosting ? 1 : 0, Double(sn.gen), Double(sn.kills), round1(sn.best)]
        }
        return encodeFrame(SnakeFrame(s: s, f: f, t: round1(time), m: msg, o: over))
    }

    func result(names: [String]) -> String {
        let order = snakes.indices.sorted { snakes[$0].best > snakes[$1].best }
        func nm(_ i: Int) -> String { SnakeC.name(i, humans: humans, names: names) }
        let top = order.prefix(4).map { "\(nm($0)) \(Int(snakes[$0].best))" }.joined(separator: " · ")
        var text = "Vince \(nm(order[0]))!"
        if let h = order.first(where: { $0 < humans }), h != order[0] { text += " Tra voi il migliore è \(nm(h))." }
        return text + " Record: " + top
    }
}
