import Foundation

// Regole degli scacchi: mosse legali, scacco, scacco matto, stallo,
// arrocco, presa en passant e promozione.
// Le case vanno da 0 (a1) a 63 (h8): indice = traversa * 8 + colonna.

enum Side: String, Codable {
    case white, black
    var other: Side { self == .white ? .black : .white }
    var label: String { self == .white ? "Bianco" : "Nero" }
}

enum PieceKind: String, Codable, CaseIterable {
    case king = "k", queen = "q", rook = "r", bishop = "b", knight = "n", pawn = "p"
}

struct Piece: Equatable {
    let kind: PieceKind
    let side: Side

    // \u{FE0E} forza il disegno come testo: senza, iOS mostra il pedone nero come emoji.
    var symbol: String { glyph + "\u{FE0E}" }

    private var glyph: String {
        switch kind {
        case .king: return "♚"
        case .queen: return "♛"
        case .rook: return "♜"
        case .bishop: return "♝"
        case .knight: return "♞"
        case .pawn: return "♟"
        }
    }
}

struct Move: Equatable, Hashable {
    let from: Int
    let to: Int
    let promotion: PieceKind?

    init(from: Int, to: Int, promotion: PieceKind? = nil) {
        self.from = from
        self.to = to
        self.promotion = promotion
    }

    // Formato "e2e4" o "e7e8q"
    var uci: String {
        var s = Board.name(from) + Board.name(to)
        if let p = promotion { s += p.rawValue }
        return s
    }

    init?(uci: String) {
        let chars = Array(uci)
        guard chars.count == 4 || chars.count == 5,
              let f = Board.square(String(chars[0...1])),
              let t = Board.square(String(chars[2...3])) else { return nil }
        var promo: PieceKind? = nil
        if chars.count == 5 {
            guard let p = PieceKind(rawValue: String(chars[4])) else { return nil }
            promo = p
        }
        self.init(from: f, to: t, promotion: promo)
    }
}

enum Board {
    static func file(_ sq: Int) -> Int { sq % 8 }
    static func rank(_ sq: Int) -> Int { sq / 8 }

    static func at(_ file: Int, _ rank: Int) -> Int? {
        guard file >= 0, file < 8, rank >= 0, rank < 8 else { return nil }
        return rank * 8 + file
    }

    static func name(_ sq: Int) -> String {
        let files = Array("abcdefgh")
        return "\(files[file(sq)])\(rank(sq) + 1)"
    }

    static func square(_ name: String) -> Int? {
        let chars = Array(name)
        guard chars.count == 2,
              let f = Array("abcdefgh").firstIndex(of: chars[0]),
              let r = Int(String(chars[1])), r >= 1, r <= 8 else { return nil }
        return at(f, r - 1)
    }
}

enum GameResult: Equatable {
    case ongoing
    case check
    case checkmate(winner: Side)
    case stalemate
}

struct Position {
    var board: [Piece?]
    var turn: Side = .white
    var castling: Set<Character> = ["K", "Q", "k", "q"]
    var epSquare: Int? = nil

    static func start() -> Position {
        var b = [Piece?](repeating: nil, count: 64)
        let back: [PieceKind] = [.rook, .knight, .bishop, .queen, .king, .bishop, .knight, .rook]
        for f in 0..<8 {
            b[f] = Piece(kind: back[f], side: .white)
            b[8 + f] = Piece(kind: .pawn, side: .white)
            b[48 + f] = Piece(kind: .pawn, side: .black)
            b[56 + f] = Piece(kind: back[f], side: .black)
        }
        return Position(board: b)
    }

    // Posizione da notazione FEN (usata dai test).
    init?(fen: String) {
        let parts = fen.split(separator: " ").map(String.init)
        guard parts.count >= 2 else { return nil }
        var b = [Piece?](repeating: nil, count: 64)
        var rank = 7, file = 0
        for ch in parts[0] {
            if ch == "/" {
                rank -= 1
                file = 0
            } else if let n = ch.wholeNumberValue {
                file += n
            } else {
                guard let kind = PieceKind(rawValue: String(ch).lowercased()),
                      let sq = Board.at(file, rank) else { return nil }
                b[sq] = Piece(kind: kind, side: ch.isUppercase ? .white : .black)
                file += 1
            }
        }
        board = b
        turn = parts[1] == "b" ? .black : .white
        castling = parts.count > 2 && parts[2] != "-" ? Set(parts[2]) : []
        epSquare = parts.count > 3 ? Board.square(parts[3]) : nil
    }

    init(board: [Piece?]) {
        self.board = board
    }

    // Ricostruisce la posizione da un elenco di mosse; nil se una mossa non è legale.
    static func replay(_ moves: [String]) -> Position? {
        var p = Position.start()
        for uci in moves {
            guard let m = Move(uci: uci), p.legalMoves().contains(m) else { return nil }
            p = p.applying(m)
        }
        return p
    }

    func kingSquare(_ side: Side) -> Int? {
        board.firstIndex { $0 == Piece(kind: .king, side: side) }
    }

    func inCheck(_ side: Side) -> Bool {
        guard let k = kingSquare(side) else { return false }
        return isAttacked(k, by: side.other)
    }

    static let knightSteps = [(1, 2), (2, 1), (-1, 2), (-2, 1), (1, -2), (2, -1), (-1, -2), (-2, -1)]
    static let kingSteps = [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)]
    static let rookDirs = [(1, 0), (-1, 0), (0, 1), (0, -1)]
    static let bishopDirs = [(1, 1), (1, -1), (-1, 1), (-1, -1)]

    func isAttacked(_ sq: Int, by side: Side) -> Bool {
        let f = Board.file(sq), r = Board.rank(sq)

        // Pedoni: un pedone bianco attacca in diagonale verso l'alto,
        // quindi sta una traversa sotto la casa attaccata.
        let pawnRank = side == .white ? r - 1 : r + 1
        for df in [-1, 1] {
            if let s = Board.at(f + df, pawnRank), board[s] == Piece(kind: .pawn, side: side) { return true }
        }
        for (df, dr) in Position.knightSteps {
            if let s = Board.at(f + df, r + dr), board[s] == Piece(kind: .knight, side: side) { return true }
        }
        for (df, dr) in Position.kingSteps {
            if let s = Board.at(f + df, r + dr), board[s] == Piece(kind: .king, side: side) { return true }
        }
        if slidingAttack(f, r, Position.rookDirs, [.rook, .queen], side) { return true }
        if slidingAttack(f, r, Position.bishopDirs, [.bishop, .queen], side) { return true }
        return false
    }

    private func slidingAttack(_ f: Int, _ r: Int, _ dirs: [(Int, Int)], _ kinds: [PieceKind], _ side: Side) -> Bool {
        for (df, dr) in dirs {
            var cf = f + df, cr = r + dr
            while let s = Board.at(cf, cr) {
                if let p = board[s] {
                    if p.side == side && kinds.contains(p.kind) { return true }
                    break
                }
                cf += df
                cr += dr
            }
        }
        return false
    }

    func pseudoMoves() -> [Move] {
        var moves: [Move] = []
        for sq in 0..<64 {
            guard let p = board[sq], p.side == turn else { continue }
            let f = Board.file(sq), r = Board.rank(sq)
            switch p.kind {
            case .pawn:
                let dir = turn == .white ? 1 : -1
                let startRank = turn == .white ? 1 : 6
                let lastRank = turn == .white ? 7 : 0
                func add(_ to: Int) {
                    if Board.rank(to) == lastRank {
                        for k in [PieceKind.queen, .rook, .bishop, .knight] {
                            moves.append(Move(from: sq, to: to, promotion: k))
                        }
                    } else {
                        moves.append(Move(from: sq, to: to))
                    }
                }
                if let one = Board.at(f, r + dir), board[one] == nil {
                    add(one)
                    if r == startRank, let two = Board.at(f, r + 2 * dir), board[two] == nil {
                        moves.append(Move(from: sq, to: two))
                    }
                }
                for df in [-1, 1] {
                    guard let t = Board.at(f + df, r + dir) else { continue }
                    if let target = board[t], target.side != turn {
                        add(t)
                    } else if t == epSquare {
                        moves.append(Move(from: sq, to: t))
                    }
                }
            case .knight:
                for (df, dr) in Position.knightSteps {
                    if let t = Board.at(f + df, r + dr), board[t]?.side != turn {
                        moves.append(Move(from: sq, to: t))
                    }
                }
            case .king:
                for (df, dr) in Position.kingSteps {
                    if let t = Board.at(f + df, r + dr), board[t]?.side != turn {
                        moves.append(Move(from: sq, to: t))
                    }
                }
                moves += castlingMoves()
            case .rook, .bishop, .queen:
                var dirs: [(Int, Int)] = []
                if p.kind != .bishop { dirs += Position.rookDirs }
                if p.kind != .rook { dirs += Position.bishopDirs }
                for (df, dr) in dirs {
                    var cf = f + df, cr = r + dr
                    while let t = Board.at(cf, cr) {
                        if let target = board[t] {
                            if target.side != turn { moves.append(Move(from: sq, to: t)) }
                            break
                        }
                        moves.append(Move(from: sq, to: t))
                        cf += df
                        cr += dr
                    }
                }
            }
        }
        return moves
    }

    private func castlingMoves() -> [Move] {
        let white = turn == .white
        let base = white ? 0 : 56
        let king = base + 4
        let enemy = turn.other
        guard board[king] == Piece(kind: .king, side: turn), !isAttacked(king, by: enemy) else { return [] }
        var moves: [Move] = []
        let rook = Piece(kind: .rook, side: turn)
        // Arrocco corto
        if castling.contains(white ? "K" : "k"),
           board[base + 7] == rook,
           board[base + 5] == nil, board[base + 6] == nil,
           !isAttacked(base + 5, by: enemy), !isAttacked(base + 6, by: enemy) {
            moves.append(Move(from: king, to: base + 6))
        }
        // Arrocco lungo
        if castling.contains(white ? "Q" : "q"),
           board[base] == rook,
           board[base + 1] == nil, board[base + 2] == nil, board[base + 3] == nil,
           !isAttacked(base + 3, by: enemy), !isAttacked(base + 2, by: enemy) {
            moves.append(Move(from: king, to: base + 2))
        }
        return moves
    }

    func applying(_ m: Move) -> Position {
        var p = self
        guard let piece = p.board[m.from] else { return p }

        // En passant: il pedone mangiato sta accanto, non sulla casa d'arrivo.
        if piece.kind == .pawn, m.to == epSquare, Board.file(m.from) != Board.file(m.to), p.board[m.to] == nil {
            if let captured = Board.at(Board.file(m.to), Board.rank(m.from)) { p.board[captured] = nil }
        }
        // Arrocco: sposta anche la torre.
        if piece.kind == .king, abs(Board.file(m.to) - Board.file(m.from)) == 2 {
            let base = Board.rank(m.from) * 8
            if Board.file(m.to) == 6 {
                p.board[base + 5] = p.board[base + 7]
                p.board[base + 7] = nil
            } else {
                p.board[base + 3] = p.board[base]
                p.board[base] = nil
            }
        }

        p.board[m.to] = m.promotion.map { Piece(kind: $0, side: piece.side) } ?? piece
        p.board[m.from] = nil

        if piece.kind == .king {
            if piece.side == .white { p.castling.subtract(["K", "Q"]) } else { p.castling.subtract(["k", "q"]) }
        }
        for sq in [m.from, m.to] {
            switch sq {
            case 0: p.castling.remove("Q")
            case 7: p.castling.remove("K")
            case 56: p.castling.remove("q")
            case 63: p.castling.remove("k")
            default: break
            }
        }

        if piece.kind == .pawn, abs(Board.rank(m.to) - Board.rank(m.from)) == 2 {
            p.epSquare = (m.from + m.to) / 2
        } else {
            p.epSquare = nil
        }
        p.turn = turn.other
        return p
    }

    func legalMoves() -> [Move] {
        pseudoMoves().filter { !applying($0).inCheck(turn) }
    }

    var result: GameResult {
        let check = inCheck(turn)
        if legalMoves().isEmpty {
            return check ? .checkmate(winner: turn.other) : .stalemate
        }
        return check ? .check : .ongoing
    }
}
