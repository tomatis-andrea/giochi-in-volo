import Foundation

// Stato della partita condiviso tra tutti i telefoni.
// Ogni modifica aumenta `rev`; vince sempre lo stato con `rev` più alto,
// e chi riceve uno stato più nuovo lo ritrasmette (così passa da un telefono all'altro).
struct GameState: Codable, Equatable {
    var gameId: String = UUID().uuidString
    var rev: Int = 0
    var kind: GameKind = .chess
    var players: [String] = []     // in ordine di turno (negli scacchi il primo ha il bianco)
    var moves: [String] = []

    // Spareggio deterministico se due stati hanno lo stesso rev.
    var tieKey: String {
        [gameId, kind.rawValue, players.joined(separator: ","), moves.joined(separator: ",")].joined(separator: "|")
    }

    var snapshot: Snapshot? {
        Snapshot.build(kind: kind, players: players.count, seed: stableSeed(gameId), moves: moves)
    }

    func isNewer(than other: GameState) -> Bool {
        if rev != other.rev { return rev > other.rev }
        return tieKey > other.tieKey
    }
}
