import XCTest
@testable import ScacchiMesh

final class ChessTests: XCTestCase {
    private func perft(_ p: Position, _ depth: Int) -> Int {
        if depth == 0 { return 1 }
        return p.legalMoves().reduce(0) { $0 + perft(p.applying($1), depth - 1) }
    }

    private func check(_ fen: String, _ expected: [Int], file: StaticString = #filePath, line: UInt = #line) {
        guard let p = Position(fen: fen) else { return XCTFail("FEN non valida", file: file, line: line) }
        for (i, e) in expected.enumerated() {
            XCTAssertEqual(perft(p, i + 1), e, "profondità \(i + 1) di \(fen)", file: file, line: line)
        }
    }

    // Valori di riferimento: https://www.chessprogramming.org/Perft_Results
    func testPerftStart() { check("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -", [20, 400, 8902]) }
    func testPerftKiwipete() { check("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq -", [48, 2039]) }
    func testPerftEndgame() { check("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - -", [14, 191, 2812]) }
    func testPerftPromotions() { check("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq -", [6, 264, 9467]) }
    func testPerftPosition5() { check("rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ -", [44, 1486]) }

    func testStartMatchesFen() {
        let a = Position.start(), b = Position(fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -")!
        XCTAssertEqual(a.board, b.board)
        XCTAssertEqual(a.castling, b.castling)
    }

    func testFoolsMate() {
        let p = Position.replay(["f2f3", "e7e5", "g2g4", "d8h4"])
        XCTAssertEqual(p?.result, .checkmate(winner: .black))
    }

    func testStalemate() {
        let p = Position(fen: "7k/5Q2/6K1/8/8/8/8/8 b - -")!
        XCTAssertEqual(p.result, .stalemate)
    }

    func testCheck() {
        let p = Position.replay(["e2e4", "f7f6", "d1h5"])
        XCTAssertEqual(p?.result, .check)
    }

    func testReplayRejectsIllegal() {
        XCTAssertNil(Position.replay(["e2e5"]))
        XCTAssertNil(Position.replay(["e7e5"]))  // muove il nero per primo
        XCTAssertNil(Position.replay(["zz"]))
    }

    func testCastlingAndEnPassant() {
        // Arrocco corto del bianco
        let c = Position.replay(["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "e1g1"])!
        XCTAssertEqual(c.board[6], Piece(kind: .king, side: .white))
        XCTAssertEqual(c.board[5], Piece(kind: .rook, side: .white))
        // En passant: il pedone nero in d5 viene tolto
        let e = Position.replay(["e2e4", "a7a6", "e4e5", "d7d5", "e5d6"])!
        XCTAssertNil(e.board[Board.square("d5")!])
        XCTAssertEqual(e.board[Board.square("d6")!], Piece(kind: .pawn, side: .white))
    }

    func testPromotionUci() {
        XCTAssertEqual(Move(uci: "e7e8q"), Move(from: 52, to: 60, promotion: .queen))
        XCTAssertEqual(Move(from: 52, to: 60, promotion: .knight).uci, "e7e8n")
    }

    func testGlyphIsTextNotEmoji() {
        XCTAssertEqual(Piece(kind: .pawn, side: .black).symbol.unicodeScalars.last, "\u{FE0E}")
    }
}

final class GameStateTests: XCTestCase {
    func testNewerByRev() {
        var a = GameState(); a.rev = 3
        var b = a; b.rev = 4
        XCTAssertTrue(b.isNewer(than: a))
        XCTAssertFalse(a.isNewer(than: b))
    }

    func testTieBreakIsDeterministic() {
        var a = GameState(); a.rev = 2; a.moves = ["e2e4"]
        var b = a; b.moves = ["d2d4"]
        XCTAssertNotEqual(a.isNewer(than: b), b.isNewer(than: a))
    }

    func testCodableRoundTrip() throws {
        var s = GameState(); s.moves = ["e2e4", "e7e5"]; s.players = ["Andrea", "Luca"]; s.kind = .yacht; s.rev = 7
        let back = try JSONDecoder().decode(GameState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }
}
