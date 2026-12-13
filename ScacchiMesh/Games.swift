import Foundation

// Tutti i giochi funzionano allo stesso modo: la partita è un elenco di mosse (testi)
// e ogni telefono ricostruisce lo stato rigiocandole. Così basta sincronizzare l'elenco.

enum GameKind: String, Codable, CaseIterable, Identifiable {
    case chess, connect4, checkers, dots, yacht, soccer, arena, trails, snake

    var id: String { rawValue }

    var isRealtime: Bool { self == .soccer || self == .arena || self == .trails || self == .snake }

    var title: String {
        switch self {
        case .chess: return "Scacchi"
        case .connect4: return "Quattro in fila"
        case .checkers: return "Dama"
        case .dots: return "Punti e quadratini"
        case .yacht: return "Dadi"
        case .soccer: return "Turbo Calcio"
        case .arena: return "Rissa in Arena"
        case .trails: return "Scie di luce"
        case .snake: return "Serpentoni"
        }
    }

    var icon: String {
        switch self {
        case .chess: return "crown"
        case .connect4: return "circle.grid.3x3.fill"
        case .checkers: return "circle.circle"
        case .dots: return "square.grid.3x3"
        case .yacht: return "dice"
        case .soccer: return "car.fill"
        case .arena: return "bolt.shield.fill"
        case .trails: return "scribble.variable"
        case .snake: return "lizard.fill"
        }
    }

    var minPlayers: Int { self == .snake ? 1 : 2 }   // ai Serpentoni si gioca anche da soli contro il computer

    var maxPlayers: Int {
        switch self {
        case .chess, .connect4, .checkers: return 2
        case .dots: return 4
        case .yacht: return 6
        case .soccer, .arena, .trails: return 4
        case .snake: return 6
        }
    }

    var playersLabel: String {
        minPlayers == maxPlayers ? "\(minPlayers) giocatori" : "\(minPlayers)–\(maxPlayers) giocatori"
    }

    var rules: String {
        switch self {
        case .chess: return "Regole classiche. Il primo seduto ha il bianco."
        case .connect4: return "Tocca una colonna per far cadere il gettone. Vince chi mette 4 gettoni in fila (orizzontale, verticale o diagonale)."
        case .checkers: return "Le pedine vanno in diagonale in avanti, la dama anche indietro di una casa. Mangiare è obbligatorio, anche più pezzi di fila. Perde chi resta senza mosse."
        case .dots: return "A turno si traccia una linea. Chi chiude un quadratino prende il punto e gioca ancora. Vince chi ha più quadratini."
        case .yacht: return "Fino a 3 tiri per turno: tocca i dadi da tenere, poi scegli una casella del punteggio. Bonus di 35 punti con almeno 63 nelle caselle da 1 a 6."
        case .soccer: return "Macchine e un pallone gigante. Col joystick guidi (la macchina va dove punti), tieni premuto «Turbo» per accelerare. In 2 è 1 contro 1, in 4 è 2 contro 2 (Blu contro Arancio). Partita da 2 minuti; in parità, golden gol."
        case .arena: return "Tutti contro tutti. Joystick per muoverti, «Attacca» spara verso il nemico più vicino (3 colpi che si ricaricano). Colpendo carichi il «Super»: una raffica in tutte le direzioni. Nasconditi dietro i muri. Vince chi fa 10 KO o ne ha di più dopo 2 minuti."
        case .snake: return "Guidi il tuo serpente col joystick: va dove punti. Mangia le palline luminose per allungarti. Se la tua testa tocca il corpo di un altro sei fuori e diventi cibo; occhio anche al bordo. Tieni premuto «Turbo» per scattare (costa un po' di lunghezza). Rinasci dopo 3 secondi. I serpenti del computer riempiono l'arena. Vince chi arriva più lungo in 3 minuti."
        case .trails: return "Ognuno lascia una scia di luce. Col joystick giri (su, giù, destra, sinistra). Chi tocca una scia o il bordo è fuori; l'ultimo rimasto vince il round. Vince chi arriva a 3 round."
        }
    }
}

// Seme uguale su tutti i telefoni (hashValue di Swift cambia a ogni avvio: non va bene).
func stableSeed(_ s: String) -> UInt64 {
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 {
        h ^= UInt64(b)
        h = h &* 0x100000001b3
    }
    return h
}

struct SplitMix {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

// MARK: - Quattro in fila

struct Connect4 {
    static let cols = 7
    static let rows = 6
    var grid = [Int?](repeating: nil, count: 42)   // indice = riga * 7 + colonna, riga 0 in basso
    var turn = 0
    var winner: Int? = nil
    var winLine: [Int] = []

    var isDraw: Bool { winner == nil && !grid.contains { $0 == nil } }
    var currentPlayer: Int? { (winner != nil || isDraw) ? nil : turn }

    func dropRow(_ c: Int) -> Int? {
        (0..<Connect4.rows).first { grid[$0 * Connect4.cols + c] == nil }
    }

    mutating func apply(_ m: String) -> Bool {
        guard currentPlayer != nil, let c = Int(m), c >= 0, c < Connect4.cols, let r = dropRow(c) else { return false }
        grid[r * Connect4.cols + c] = turn
        checkWin(r, c)
        turn = 1 - turn
        return true
    }

    private mutating func checkWin(_ r: Int, _ c: Int) {
        for (dr, dc) in [(0, 1), (1, 0), (1, 1), (1, -1)] {
            var line = [r * Connect4.cols + c]
            for sign in [1, -1] {
                var rr = r + dr * sign, cc = c + dc * sign
                while rr >= 0, rr < Connect4.rows, cc >= 0, cc < Connect4.cols, grid[rr * Connect4.cols + cc] == turn {
                    line.append(rr * Connect4.cols + cc)
                    rr += dr * sign
                    cc += dc * sign
                }
            }
            if line.count >= 4 {
                winner = turn
                winLine = line
                return
            }
        }
    }
}

// MARK: - Dama (regole semplici: presa obbligatoria, prese multiple, dama di una casa)

struct CheckersPiece: Equatable {
    let player: Int
    var king: Bool
}

struct Checkers {
    // indice = riga * 8 + colonna, riga 0 in basso (lato del giocatore 0)
    var board = [CheckersPiece?](repeating: nil, count: 64)
    var turn = 0
    var winner: Int? = nil

    init() {
        for r in 0..<8 {
            for c in 0..<8 where (r + c) % 2 == 0 {
                if r < 3 { board[r * 8 + c] = CheckersPiece(player: 0, king: false) }
                if r > 4 { board[r * 8 + c] = CheckersPiece(player: 1, king: false) }
            }
        }
    }

    var currentPlayer: Int? { winner == nil ? turn : nil }

    static func at(_ r: Int, _ c: Int) -> Int? {
        (r >= 0 && r < 8 && c >= 0 && c < 8) ? r * 8 + c : nil
    }

    private func dirs(_ p: CheckersPiece) -> [(Int, Int)] {
        if p.king { return [(1, 1), (1, -1), (-1, 1), (-1, -1)] }
        return p.player == 0 ? [(1, 1), (1, -1)] : [(-1, 1), (-1, -1)]
    }

    private func lastRow(_ player: Int) -> Int { player == 0 ? 7 : 0 }

    // Mosse legali come percorsi di case: [partenza, arrivo] o [partenza, salto1, salto2, …]
    func legalMoves() -> [[Int]] {
        var captures: [[Int]] = []
        var simple: [[Int]] = []
        for sq in 0..<64 {
            guard let p = board[sq], p.player == turn else { continue }
            jumps(from: sq, piece: p, board: board, path: [sq], into: &captures)
            for (dr, dc) in dirs(p) {
                if let t = Checkers.at(sq / 8 + dr, sq % 8 + dc), board[t] == nil {
                    simple.append([sq, t])
                }
            }
        }
        return captures.isEmpty ? simple : captures
    }

    private func jumps(from sq: Int, piece: CheckersPiece, board b: [CheckersPiece?], path: [Int], into out: inout [[Int]]) {
        var found = false
        for (dr, dc) in dirs(piece) {
            guard let mid = Checkers.at(sq / 8 + dr, sq % 8 + dc),
                  let land = Checkers.at(sq / 8 + 2 * dr, sq % 8 + 2 * dc),
                  let victim = b[mid], victim.player != piece.player, b[land] == nil else { continue }
            found = true
            var nb = b
            nb[mid] = nil
            nb[sq] = nil
            var moved = piece
            let crowned = !piece.king && land / 8 == lastRow(piece.player)
            if crowned { moved.king = true }
            nb[land] = moved
            if crowned {
                out.append(path + [land])   // chi diventa dama si ferma
            } else {
                jumps(from: land, piece: moved, board: nb, path: path + [land], into: &out)
            }
        }
        if !found && path.count > 1 { out.append(path) }
    }

    static func encode(_ path: [Int]) -> String { path.map(String.init).joined(separator: "-") }

    mutating func apply(_ m: String) -> Bool {
        guard winner == nil else { return false }
        let path = m.split(separator: "-").compactMap { Int($0) }
        guard path.count >= 2, legalMoves().contains(path), var piece = board[path[0]] else { return false }
        board[path[0]] = nil
        for i in 1..<path.count {
            let a = path[i - 1], b = path[i]
            if abs(a / 8 - b / 8) == 2 {
                board[(a + b) / 2] = nil
            }
        }
        let end = path[path.count - 1]
        if end / 8 == lastRow(piece.player) { piece.king = true }
        board[end] = piece
        turn = 1 - turn
        if legalMoves().isEmpty { winner = 1 - turn }
        return true
    }
}

// MARK: - Punti e quadratini (2–4 giocatori)

struct Dots {
    let n: Int          // quadratini per lato
    let players: Int
    var h: [Int?]       // linee orizzontali: (n+1) righe × n
    var v: [Int?]       // linee verticali: n righe × (n+1)
    var boxes: [Int?]
    var turn = 0
    var scores: [Int]
    var lastLine: String? = nil

    init(players: Int) {
        let count = max(2, players)
        let size = count <= 2 ? 4 : 5
        self.players = count
        n = size
        h = [Int?](repeating: nil, count: (size + 1) * size)
        v = [Int?](repeating: nil, count: size * (size + 1))
        boxes = [Int?](repeating: nil, count: size * size)
        scores = [Int](repeating: 0, count: count)
    }

    var isOver: Bool { !boxes.contains { $0 == nil } }
    var currentPlayer: Int? { isOver ? nil : turn }

    private func complete(_ r: Int, _ c: Int) -> Bool {
        h[r * n + c] != nil && h[(r + 1) * n + c] != nil && v[r * (n + 1) + c] != nil && v[r * (n + 1) + c + 1] != nil
    }

    // Mossa: "h:riga:colonna" oppure "v:riga:colonna"
    mutating func apply(_ m: String) -> Bool {
        guard !isOver else { return false }
        let parts = m.split(separator: ":")
        guard parts.count == 3, let r = Int(parts[1]), let c = Int(parts[2]) else { return false }
        var candidates: [(Int, Int)] = []
        if parts[0] == "h" {
            guard r >= 0, r <= n, c >= 0, c < n, h[r * n + c] == nil else { return false }
            h[r * n + c] = turn
            if r > 0 { candidates.append((r - 1, c)) }
            if r < n { candidates.append((r, c)) }
        } else if parts[0] == "v" {
            guard r >= 0, r < n, c >= 0, c <= n, v[r * (n + 1) + c] == nil else { return false }
            v[r * (n + 1) + c] = turn
            if c > 0 { candidates.append((r, c - 1)) }
            if c < n { candidates.append((r, c)) }
        } else {
            return false
        }
        lastLine = m
        var scored = false
        for (br, bc) in candidates where boxes[br * n + bc] == nil && complete(br, bc) {
            boxes[br * n + bc] = turn
            scores[turn] += 1
            scored = true
        }
        if !scored { turn = (turn + 1) % players }
        return true
    }
}

// MARK: - Dadi (5 dadi, 13 caselle, 2–6 giocatori)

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

// MARK: - Stato ricostruito della partita in corso

enum Snapshot {
    case chess(Position)
    case connect4(Connect4)
    case checkers(Checkers)
    case dots(Dots)
    case dice(DiceGame)
    case realtime(started: Bool, result: String?)

    static func build(kind: GameKind, players: Int, seed: UInt64, moves: [String]) -> Snapshot? {
        let count = max(players, kind.minPlayers)
        switch kind {
        case .chess:
            return Position.replay(moves).map { .chess($0) }
        case .connect4:
            var g = Connect4()
            for m in moves { guard g.apply(m) else { return nil } }
            return .connect4(g)
        case .checkers:
            var g = Checkers()
            for m in moves { guard g.apply(m) else { return nil } }
            return .checkers(g)
        case .dots:
            var g = Dots(players: count)
            for m in moves { guard g.apply(m) else { return nil } }
            return .dots(g)
        case .yacht:
            var g = DiceGame(players: count, seed: seed)
            for m in moves { guard g.apply(m) else { return nil } }
            return .dice(g)
        case .soccer, .arena, .trails, .snake:
            // Mosse possibili: nessuna (in attesa), ["start"] (in corso), ["start", "end:<risultato>"]
            if moves.isEmpty { return .realtime(started: false, result: nil) }
            if moves == ["start"] { return .realtime(started: true, result: nil) }
            if moves.count == 2, moves[0] == "start", moves[1].hasPrefix("end:") {
                return .realtime(started: true, result: String(moves[1].dropFirst(4)))
            }
            return nil
        }
    }

    // Indice di chi deve muovere; nil se la partita è finita.
    var currentPlayer: Int? {
        switch self {
        case .chess(let p):
            switch p.result {
            case .checkmate, .stalemate: return nil
            default: return p.turn == .white ? 0 : 1
            }
        case .connect4(let g): return g.currentPlayer
        case .checkers(let g): return g.currentPlayer
        case .dots(let g): return g.currentPlayer
        case .dice(let g): return g.currentPlayer
        case .realtime: return nil
        }
    }

    func status(names: [String]) -> String {
        func name(_ i: Int) -> String { i < names.count ? names[i] : "Giocatore \(i + 1)" }
        func bestOf(_ scores: [Int]) -> String {
            let top = scores.max() ?? 0
            let winners = scores.indices.filter { scores[$0] == top }
            if winners.count == 1 { return "Vince \(name(winners[0])) con \(top) punti!" }
            return "Pareggio tra " + winners.map(name).joined(separator: " e ") + " (\(top) punti)."
        }
        switch self {
        case .chess(let p):
            switch p.result {
            case .checkmate(let w): return "Scacco matto! Vince \(name(w == .white ? 0 : 1))."
            case .stalemate: return "Stallo: patta."
            case .check: return "Scacco! Tocca a \(name(p.turn == .white ? 0 : 1))."
            case .ongoing: return "Tocca a \(name(p.turn == .white ? 0 : 1)) (\(p.turn.label.lowercased()))."
            }
        case .connect4(let g):
            if let w = g.winner { return "Quattro in fila! Vince \(name(w))." }
            if g.isDraw { return "Griglia piena: pareggio." }
            return "Tocca a \(name(g.turn))."
        case .checkers(let g):
            if let w = g.winner { return "Vince \(name(w))!" }
            return "Tocca a \(name(g.turn))."
        case .dots(let g):
            if g.isOver { return bestOf(g.scores) }
            return "Tocca a \(name(g.turn))."
        case .dice(let g):
            if g.isOver { return bestOf((0..<g.players).map { g.total($0) }) }
            let rollsLeft = 3 - g.rollsThisTurn
            return "Tocca a \(name(g.turn)) · tiri rimasti: \(rollsLeft)"
        case .realtime(let started, let result):
            if let result { return result }
            return started ? "Partita in corso" : "Sedetevi, poi toccate «Inizia la partita»."
        }
    }
}
