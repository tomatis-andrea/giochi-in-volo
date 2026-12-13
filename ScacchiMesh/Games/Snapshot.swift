import Foundation

// Stato della partita in corso, ricostruito rigiocando l'elenco delle mosse.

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
