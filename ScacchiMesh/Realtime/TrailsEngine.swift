import Foundation

// Scie di luce: il motore che gira sul telefono host. Moto di luce su una griglia: ognuna lascia
// un muro luminoso dietro di sé. Si gira con uno swipe (su, giù, destra, sinistra), il turbo dà
// uno scatto di velocità che poi si ricarica. Chi tocca una scia o il bordo è fuori; l'ultimo
// rimasto vince il round, chi arriva a 3 round vince la partita. Le moto libere le guida il computer.
// Coordinate in celle, con la y verso il basso.

enum TrailsC {
    static let cols = 64, rows = 36
    static let speed = 11.0, boostSpeed = 19.0          // celle al secondo
    static let boostTime = 1.2, boostRecharge = 5.0
    static let winsNeeded = 3
    static let total = 4
    static let countdown = 3.0, roundPause = 3.0
    static let botNames = ["Lampo", "Neon", "Saetta", "Volt"]

    /// Partenze: due da sinistra verso destra, due da destra verso sinistra.
    static let starts = [(6, 9, 1, 0), (57, 26, -1, 0), (6, 26, 1, 0), (57, 9, -1, 0)]
}

struct TrailsFrame: Codable {
    var r: [[Double]]   // moto: x, y (con il pezzo di cella già fatto), dx, dy, viva, carica del turbo (0-1), turbo acceso
    var c: [[Int]]      // scie: per ogni moto gli angoli [x0, y0, x1, y1, …]; dopo l'ultimo angolo si arriva alla moto
    var w: [Int]        // round vinti
    var k: Double       // conto alla rovescia prima del via
    var id: Int         // numero del round
    var n: Int          // persone (le altre moto le guida il computer)
    var rw: Int?        // chi ha vinto l'ultimo round
    var m: String?
    var o: Bool
}

final class TrailsEngine: RealtimeEngine {
    struct Rider {
        var x: Int, y: Int, dx: Int, dy: Int
        var progress = 0.0
        var alive = true
        var queue: [(Int, Int)] = []
        var corners: [(Int, Int)] = []
        var boost = 0.0                 // tempo di turbo che resta
        var charge = 1.0                // 1 = turbo pronto
    }

    let humans: Int
    var grid: [Int8]
    var riders: [Rider] = []
    var wins: [Int]
    var countdown = TrailsC.countdown
    var pause = 0.0
    var round = 1
    var winnerOfRound: Int?
    var message: String?
    var autopilot: Set<Int> = []
    var names: [String] = []
    private(set) var over = false
    private var swipes = PressCounter()
    private var boosts = PressCounter()
    private var rng: SplitMix

    var isOver: Bool { over }
    var wantsFrame: Bool { true }

    init(players: Int, seed: UInt64 = 1) {
        humans = max(1, min(TrailsC.total, players))
        rng = SplitMix(state: seed | 1)
        grid = [Int8](repeating: -1, count: TrailsC.cols * TrailsC.rows)
        wins = [Int](repeating: 0, count: TrailsC.total)
        resetRound()
    }

    func isBot(_ i: Int) -> Bool { i >= humans || autopilot.contains(i) }

    func name(_ i: Int) -> String {
        i < humans ? playerName(names, i) : TrailsC.botNames[(i - humans) % TrailsC.botNames.count]
    }

    func resetRound() {
        grid = [Int8](repeating: -1, count: TrailsC.cols * TrailsC.rows)
        riders = (0..<TrailsC.total).map { i in
            let s = TrailsC.starts[i]
            var r = Rider(x: s.0, y: s.1, dx: s.2, dy: s.3)
            r.corners = [(s.0, s.1)]
            return r
        }
        for (i, r) in riders.enumerated() { grid[r.y * TrailsC.cols + r.x] = Int8(i) }
        countdown = TrailsC.countdown
        winnerOfRound = nil
    }

    func occupied(_ x: Int, _ y: Int) -> Bool {
        x < 0 || y < 0 || x >= TrailsC.cols || y >= TrailsC.rows || grid[y * TrailsC.cols + x] >= 0
    }

    // MARK: Passo

    func step(dt: Double, inputs: [Int: RTInput]) {
        guard !over else { return }
        for i in riders.indices where !isBot(i) {
            let inp = inputs[i] ?? RTInput(p: i)
            if swipes.pressed(i, inp.na) { queueTurn(i, inp.stick) }
            if boosts.pressed(i, inp.nb) { startBoost(i) }
        }
        if pause > 0 {
            pause -= dt
            if pause <= 0 {
                if wins.contains(where: { $0 >= TrailsC.winsNeeded }) {
                    over = true
                    return
                }
                round += 1
                message = nil
                resetRound()
            }
            return
        }
        if countdown > 0 {
            countdown = max(0, countdown - dt)
            message = countdown > 0 ? "\(Int(countdown.rounded(.up)))" : "VIA!"
            return
        }
        if message == "VIA!" { viaShown += dt; if viaShown > 0.7 { message = nil; viaShown = 0 } }

        for i in riders.indices where riders[i].alive {
            if riders[i].boost > 0 {
                riders[i].boost = max(0, riders[i].boost - dt)
            } else if riders[i].charge < 1 {
                riders[i].charge = min(1, riders[i].charge + dt / TrailsC.boostRecharge)
            }
            let speed = riders[i].boost > 0 ? TrailsC.boostSpeed : TrailsC.speed
            riders[i].progress += speed * dt
        }
        // Le moto avanzano di una cella alla volta, sempre nello stesso ordine: niente sorpassi impossibili
        var moved = true
        while moved {
            moved = false
            var next: [Int: (Int, Int)] = [:]
            for i in riders.indices where riders[i].alive && riders[i].progress >= 1 {
                if isBot(i) { think(i) }
                turnIfQueued(i)
                next[i] = (riders[i].x + riders[i].dx, riders[i].y + riders[i].dy)
            }
            if next.isEmpty { break }
            var dead = Set<Int>()
            for (i, p) in next {
                if occupied(p.0, p.1) { dead.insert(i) }
                for (j, q) in next where j != i && q == p { dead.insert(i) }   // scontro frontale
            }
            for (i, p) in next {
                riders[i].progress -= 1
                moved = true
                if dead.contains(i) {
                    riders[i].alive = false
                    riders[i].progress = 0
                } else {
                    riders[i].x = p.0
                    riders[i].y = p.1
                    grid[p.1 * TrailsC.cols + p.0] = Int8(i)
                }
            }
        }
        let alive = riders.indices.filter { riders[$0].alive }
        if alive.count <= 1 {
            if let w = alive.first {
                wins[w] += 1
                winnerOfRound = w
                message = "Round a \(name(w))!"
            } else {
                winnerOfRound = nil
                message = "Tutti fuori!"
            }
            pause = TrailsC.roundPause
        }
    }

    private var viaShown = 0.0

    private func queueTurn(_ i: Int, _ dir: V2) {
        guard dir.len > 0.3 else { return }
        let d = abs(dir.x) > abs(dir.y) ? (dir.x > 0 ? 1 : -1, 0) : (0, dir.y > 0 ? 1 : -1)
        let last = riders[i].queue.last ?? (riders[i].dx, riders[i].dy)
        // Niente inversione e niente svolte doppie nella stessa direzione
        if d == last || (d.0 == -last.0 && d.1 == -last.1) { return }
        if riders[i].queue.count < 2 { riders[i].queue.append(d) }
    }

    private func turnIfQueued(_ i: Int) {
        guard !riders[i].queue.isEmpty else { return }
        let d = riders[i].queue.removeFirst()
        riders[i].dx = d.0
        riders[i].dy = d.1
        riders[i].corners.append((riders[i].x, riders[i].y))
    }

    private func startBoost(_ i: Int) {
        guard riders[i].alive, riders[i].charge >= 1, countdown == 0, pause == 0 else { return }
        riders[i].charge = 0
        riders[i].boost = TrailsC.boostTime
    }

    // MARK: Computer

    /// Il computer guarda dritto, a sinistra e a destra e sceglie dove resta più spazio libero;
    /// ogni tanto va verso un avversario per tagliargli la strada e usa il turbo quando ha strada.
    private func think(_ i: Int) {
        let r = riders[i]
        guard r.queue.isEmpty else { return }
        let options = [(r.dx, r.dy), (r.dy, -r.dx), (-r.dy, r.dx)]
        var best = options[0]
        var bestScore = -1.0
        for (k, o) in options.enumerated() {
            let nx = r.x + o.0, ny = r.y + o.1
            if occupied(nx, ny) { continue }
            var score = Double(space(from: (nx, ny), limit: 260))
            // Un po' di spazio davanti conta: niente svolte nervose
            var ahead = 0
            var ax = nx, ay = ny
            while ahead < 12 && !occupied(ax + o.0, ay + o.1) { ax += o.0; ay += o.1; ahead += 1 }
            score += Double(ahead) * 3
            if k == 0 { score += 8 }
            score += rng.range(0, 6)
            if score > bestScore { bestScore = score; best = o }
        }
        if best != (r.dx, r.dy) { riders[i].queue = [best] }
        if r.charge >= 1 && bestScore > 200 && rng.unit() < 0.02 { startBoost(i) }
    }

    /// Celle libere raggiungibili (fino a un limite): misura quanto spazio resta da una parte.
    private func space(from start: (Int, Int), limit: Int) -> Int {
        var seen = Set<Int>([start.1 * TrailsC.cols + start.0])
        var queue = [start]
        var head = 0
        while head < queue.count && seen.count < limit {
            let (x, y) = queue[head]; head += 1
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = x + dx, ny = y + dy
                let k = ny * TrailsC.cols + nx
                if !occupied(nx, ny) && !seen.contains(k) {
                    seen.insert(k)
                    queue.append((nx, ny))
                }
            }
        }
        return seen.count
    }

    // MARK: Scena e risultato

    func frameData() -> Data {
        let r = riders.map { x -> [Double] in
            let p = x.alive ? min(1, x.progress) : 0
            return [round2(Double(x.x) + Double(x.dx) * p), round2(Double(x.y) + Double(x.dy) * p), Double(x.dx), Double(x.dy),
                    x.alive ? 1 : 0, round2(x.charge), x.boost > 0 ? 1 : 0]
        }
        let c = riders.map { x in x.corners.flatMap { [$0.0, $0.1] } + [x.x, x.y] }
        return encodeFrame(TrailsFrame(r: r, c: c, w: wins, k: round1(countdown), id: round, n: humans, rw: winnerOfRound, m: message, o: over))
    }

    func result(names: [String]) -> String {
        self.names = names
        let top = wins.max() ?? 0
        let list = wins.indices.map { "\(name($0)) \(wins[$0])" }.joined(separator: " · ")
        if let w = wins.firstIndex(of: top), wins.filter({ $0 == top }).count == 1 { return "Vince \(name(w))! Round: \(list)" }
        return "Pareggio! Round: \(list)"
    }
}
