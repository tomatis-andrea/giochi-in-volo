import Foundation

// Scie di luce: il motore che gira sul telefono host.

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
        return encodeFrame(TrailsFrame(g: g, h: riders.map { [$0.x, $0.y, $0.alive ? 1 : 0] }, w: wins, m: msg, o: over, rw: winnerOfRound))
    }

    func result(names: [String]) -> String {
        let top = wins.max() ?? 0
        let list = wins.indices.map { "\(playerName(names, $0)) \(wins[$0])" }.joined(separator: " · ")
        if let w = wins.firstIndex(of: top), wins.filter({ $0 == top }).count == 1 { return "Vince \(playerName(names, w))! Round: \(list)" }
        return "Pareggio! Round: \(list)"
    }
}
