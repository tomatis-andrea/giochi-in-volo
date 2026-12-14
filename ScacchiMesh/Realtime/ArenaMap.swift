import Foundation

// Mappa di Rissa in Arena: 32 × 20 tessere da 100 punti, simmetrica (ruotata di mezzo giro
// è uguale), così nessuna partenza è avvantaggiata.
// "." prato · "#" muro · "x" cassa (la rompono le super) · "*" cespuglio (ci si nasconde) · "~" acqua (non si passa, i colpi sì)

enum ArenaTile: Character {
    case floor = ".", wall = "#", crate = "x", bush = "*", water = "~"

    var blocksMove: Bool { self == .wall || self == .crate || self == .water }
    var blocksShots: Bool { self == .wall || self == .crate }
}

struct ArenaMap {
    static let cols = 32, rows = 20
    static let tile = 100.0
    static let w = Double(cols) * tile, h = Double(rows) * tile

    private static let topHalf = [
        "................................",
        "....***...........##.......***..",
        "....***..##.......##...xx..***..",
        "....***..##...........xx........",
        ".........##....***............##",
        "##.......##....***.....##.......",
        "...xx.........****.....##..***..",
        "***.......#............#...***..",
        "***.......#...~~~~..****...***..",
        "***...##.....x~~~~x.****..##....",
    ]
    static let layout: [String] = topHalf + topHalf.reversed().map { String($0.reversed()) }

    /// Partenze (centro della tessera), una per brawler.
    static let spawns: [V2] = {
        let top = [(2, 2), (15, 1), (29, 1)]
        let all = top + top.map { (cols - 1 - $0.0, rows - 1 - $0.1) }
        return all.map { V2((Double($0.0) + 0.5) * tile, (Double($0.1) + 0.5) * tile) }
    }()

    var tiles: [ArenaTile]
    private(set) var broken: [Int] = []

    init() {
        tiles = ArenaMap.layout.flatMap { row in row.map { ArenaTile(rawValue: $0) ?? .floor } }
    }

    func at(_ c: Int, _ r: Int) -> ArenaTile {
        guard c >= 0, r >= 0, c < ArenaMap.cols, r < ArenaMap.rows else { return .wall }
        return tiles[r * ArenaMap.cols + c]
    }

    func cell(_ p: V2) -> (Int, Int) { (Int(floor(p.x / ArenaMap.tile)), Int(floor(p.y / ArenaMap.tile))) }
    func at(_ p: V2) -> ArenaTile { let (c, r) = cell(p); return at(c, r) }
    static func center(_ c: Int, _ r: Int) -> V2 { V2((Double(c) + 0.5) * tile, (Double(r) + 0.5) * tile) }

    /// Rompe casse e cespugli (le super più forti): il prato resta.
    mutating func smash(_ c: Int, _ r: Int) -> Bool {
        guard c >= 0, r >= 0, c < ArenaMap.cols, r < ArenaMap.rows else { return false }
        let i = r * ArenaMap.cols + c
        guard tiles[i] == .crate || tiles[i] == .bush else { return false }
        tiles[i] = .floor
        broken.append(i)
        return true
    }

    /// Sposta un cerchio di raggio r evitando ciò che blocca il passaggio (prima in x, poi in y).
    func move(_ p: V2, by d: V2, r: Double) -> V2 {
        var q = p
        q.x += d.x
        q = pushOut(q, r: r)
        q.y += d.y
        q = pushOut(q, r: r)
        return q
    }

    func pushOut(_ p: V2, r: Double) -> V2 {
        var q = V2(clamp(p.x, r, ArenaMap.w - r), clamp(p.y, r, ArenaMap.h - r))
        let (c0, r0) = cell(q)
        for rr in (r0 - 1)...(r0 + 1) {
            for cc in (c0 - 1)...(c0 + 1) where at(cc, rr).blocksMove {
                let lo = V2(Double(cc) * ArenaMap.tile, Double(rr) * ArenaMap.tile)
                let near = V2(clamp(q.x, lo.x, lo.x + ArenaMap.tile), clamp(q.y, lo.y, lo.y + ArenaMap.tile))
                let d = q - near
                let dist = d.len
                if dist < r {
                    if dist > 1e-6 {
                        q += d * ((r - dist) / dist)
                    } else {
                        q = ArenaMap.center(cc, rr) + (q - ArenaMap.center(cc, rr)).normalized * (ArenaMap.tile / 2 + r)
                    }
                }
            }
        }
        return q
    }

    /// true se un colpo può andare in linea retta da a a b.
    func clearShot(_ a: V2, _ b: V2) -> Bool {
        let d = b - a
        let steps = max(1, Int(d.len / 25))
        for k in 1..<steps {
            if at(a + d * (Double(k) / Double(steps))).blocksShots { return false }
        }
        return true
    }

    /// Prossima tessera verso l'obiettivo (percorso più corto tra le tessere libere).
    func nextStep(from a: V2, to b: V2) -> V2? {
        let start = cell(a), goal = cell(b)
        if start == goal { return b }
        let n = ArenaMap.cols * ArenaMap.rows
        var prev = [Int](repeating: -1, count: n)
        let s = start.1 * ArenaMap.cols + start.0, g = goal.1 * ArenaMap.cols + goal.0
        guard s >= 0, s < n, g >= 0, g < n else { return nil }
        var queue = [s]
        prev[s] = s
        var head = 0
        while head < queue.count {
            let cur = queue[head]; head += 1
            if cur == g { break }
            let c = cur % ArenaMap.cols, r = cur / ArenaMap.cols
            for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nc = c + dc, nr = r + dr
                guard nc >= 0, nr >= 0, nc < ArenaMap.cols, nr < ArenaMap.rows else { continue }
                let ni = nr * ArenaMap.cols + nc
                if prev[ni] == -1 && (!at(nc, nr).blocksMove || ni == g) {
                    prev[ni] = cur
                    queue.append(ni)
                }
            }
        }
        guard prev[g] != -1 else { return nil }
        var cur = g
        while prev[cur] != s && prev[cur] != cur { cur = prev[cur] }
        return ArenaMap.center(cur % ArenaMap.cols, cur / ArenaMap.cols)
    }
}
