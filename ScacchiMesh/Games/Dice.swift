import Foundation

// Dadi (5 dadi, 13 caselle, 2–6 giocatori)

enum DiceCategory: Int, CaseIterable {
    case ones, twos, threes, fours, fives, sixes, threeKind, fourKind, fullHouse, smallStraight, largeStraight, fiveKind, chance

    var name: String {
        switch self {
        case .ones: return "Uno"
        case .twos: return "Due"
        case .threes: return "Tre"
        case .fours: return "Quattro"
        case .fives: return "Cinque"
        case .sixes: return "Sei"
        case .threeKind: return "Tris"
        case .fourKind: return "Poker"
        case .fullHouse: return "Full (25)"
        case .smallStraight: return "Scala da 4 (30)"
        case .largeStraight: return "Scala da 5 (40)"
        case .fiveKind: return "Cinque uguali (50)"
        case .chance: return "Libera"
        }
    }

    func score(_ dice: [Int]) -> Int {
        var counts = [Int](repeating: 0, count: 7)
        for d in dice { counts[d] += 1 }
        let sum = dice.reduce(0, +)
        let set = Set(dice)
        switch self {
        case .ones, .twos, .threes, .fours, .fives, .sixes:
            let face = rawValue + 1
            return counts[face] * face
        case .threeKind: return counts.max()! >= 3 ? sum : 0
        case .fourKind: return counts.max()! >= 4 ? sum : 0
        case .fullHouse:
            let nonZero = counts.filter { $0 > 0 }.sorted()
            return nonZero == [2, 3] ? 25 : 0
        case .smallStraight:
            let runs: [Set<Int>] = [[1, 2, 3, 4], [2, 3, 4, 5], [3, 4, 5, 6]]
            return runs.contains { $0.isSubset(of: set) } ? 30 : 0
        case .largeStraight:
            return (set == [1, 2, 3, 4, 5] || set == [2, 3, 4, 5, 6]) ? 40 : 0
        case .fiveKind: return counts.max()! == 5 ? 50 : 0
        case .chance: return sum
        }
    }
}

struct DiceGame {
    let players: Int
    let seed: UInt64
    var scores: [[Int?]]
    var dice = [1, 1, 1, 1, 1]
    var held = [false, false, false, false, false]
    var rollsThisTurn = 0
    var totalRolls = 0
    var turn = 0

    init(players: Int, seed: UInt64) {
        let count = max(2, players)
        self.players = count
        self.seed = seed
        scores = [[Int?]](repeating: [Int?](repeating: nil, count: DiceCategory.allCases.count), count: count)
    }

    var isOver: Bool { !scores.contains { $0.contains { $0 == nil } } }
    var currentPlayer: Int? { isOver ? nil : turn }

    func upper(_ p: Int) -> Int { (0..<6).reduce(0) { $0 + (scores[p][$1] ?? 0) } }
    func bonus(_ p: Int) -> Int { upper(p) >= 63 ? 35 : 0 }
    func total(_ p: Int) -> Int { scores[p].reduce(0) { $0 + ($1 ?? 0) } + bonus(p) }

    // Mosse: "r" + 5 cifre (1 = dado tenuto), per esempio "r01001"; "s:N" per segnare la casella N.
    mutating func apply(_ m: String) -> Bool {
        guard !isOver else { return false }
        if m.hasPrefix("r") {
            let mask = Array(m.dropFirst())
            guard mask.count == 5, rollsThisTurn < 3 else { return false }
            let keep = rollsThisTurn == 0 ? [false, false, false, false, false] : mask.map { $0 == "1" }
            // Stesso seme e stesso numero di tiro su ogni telefono = stessi dadi per tutti.
            var rng = SplitMix(state: seed &+ UInt64(totalRolls) &* 0x2545F4914F6CDD1D)
            for i in 0..<5 {
                let value = Int(rng.next() % 6) + 1
                if !keep[i] { dice[i] = value }
            }
            held = keep
            rollsThisTurn += 1
            totalRolls += 1
            return true
        }
        if m.hasPrefix("s:") {
            guard rollsThisTurn > 0, let k = Int(m.dropFirst(2)), let cat = DiceCategory(rawValue: k),
                  scores[turn][k] == nil else { return false }
            scores[turn][k] = cat.score(dice)
            rollsThisTurn = 0
            held = [false, false, false, false, false]
            turn = (turn + 1) % players
            return true
        }
        return false
    }
}
