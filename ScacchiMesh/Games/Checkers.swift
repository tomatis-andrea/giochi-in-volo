import Foundation

// Dama (regole semplici: presa obbligatoria, prese multiple, dama di una casa)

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
