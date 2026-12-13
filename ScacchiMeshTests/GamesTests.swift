import XCTest
@testable import ScacchiMesh

final class Connect4Tests: XCTestCase {
    private func play(_ moves: [Int]) -> Connect4 {
        var g = Connect4()
        for m in moves { XCTAssertTrue(g.apply("\(m)"), "mossa \(m)") }
        return g
    }

    func testVerticalWin() {
        let g = play([0, 1, 0, 1, 0, 1, 0])
        XCTAssertEqual(g.winner, 0)
        XCTAssertNil(g.currentPlayer)
        XCTAssertEqual(g.winLine.count, 4)
    }

    func testHorizontalAndDiagonalWin() {
        XCTAssertEqual(play([0, 0, 1, 1, 2, 2, 3]).winner, 0)
        // Diagonale del giocatore 1
        XCTAssertEqual(play([0, 1, 1, 2, 3, 2, 2, 3, 3, 6, 3]).winner, 0)
        XCTAssertEqual(play([6, 0, 1, 1, 2, 2, 3, 2, 3, 3, 5, 3]).winner, 1)
    }

    func testFullColumnAndAfterWinRejected() {
        var g = Connect4()
        for _ in 0..<6 { XCTAssertTrue(g.apply("3")) }
        XCTAssertFalse(g.apply("3"))
        XCTAssertFalse(g.apply("9"))
        var w = play([0, 1, 0, 1, 0, 1, 0])
        XCTAssertFalse(w.apply("5"))
    }
}

final class CheckersTests: XCTestCase {
    func testOpeningHasSevenMoves() {
        let g = Checkers()
        XCTAssertEqual(g.legalMoves().count, 7)
        XCTAssertEqual(g.board.compactMap { $0 }.count, 24)
    }

    func testCaptureIsMandatoryAndRemovesPiece() {
        var g = Checkers()
        g.board = [CheckersPiece?](repeating: nil, count: 64)
        g.board[2 * 8 + 2] = CheckersPiece(player: 0, king: false)   // c3
        g.board[3 * 8 + 3] = CheckersPiece(player: 1, king: false)   // d4
        g.board[0] = CheckersPiece(player: 0, king: false)           // a1, potrebbe muovere
        g.board[7 * 8 + 7] = CheckersPiece(player: 1, king: false)
        let moves = g.legalMoves()
        XCTAssertEqual(moves, [[18, 36]])          // solo la presa
        XCTAssertTrue(g.apply("18-36"))
        XCTAssertNil(g.board[27])
        XCTAssertEqual(g.board[36]?.player, 0)
    }

    func testMultiJumpAndCrowning() {
        var g = Checkers()
        g.board = [CheckersPiece?](repeating: nil, count: 64)
        g.board[2 * 8 + 0] = CheckersPiece(player: 0, king: false)   // a3
        g.board[3 * 8 + 1] = CheckersPiece(player: 1, king: false)   // b4
        g.board[5 * 8 + 3] = CheckersPiece(player: 1, king: false)   // d6
        g.board[7 * 8 + 1] = CheckersPiece(player: 1, king: false)   // b8 (resta al nero una mossa?)
        let moves = g.legalMoves()
        XCTAssertEqual(moves, [[16, 34, 52]])
        XCTAssertTrue(g.apply("16-34-52"))
        XCTAssertNil(g.board[25])
        XCTAssertNil(g.board[43])
        XCTAssertEqual(g.board[52]?.king, false)   // e7: non ancora in fondo
    }

    func testCrownedWhenReachingLastRow() {
        var g = Checkers()
        g.board = [CheckersPiece?](repeating: nil, count: 64)
        g.board[6 * 8 + 2] = CheckersPiece(player: 0, king: false)
        g.board[0 * 8 + 6] = CheckersPiece(player: 1, king: false)
        XCTAssertTrue(g.apply("50-59"))
        XCTAssertEqual(g.board[59]?.king, true)
    }

    func testNoMovesLoses() {
        var g = Checkers()
        g.board = [CheckersPiece?](repeating: nil, count: 64)
        g.board[2 * 8 + 2] = CheckersPiece(player: 0, king: false)
        g.board[3 * 8 + 3] = CheckersPiece(player: 1, king: false)
        XCTAssertTrue(g.apply("18-36"))   // mangia l'ultimo pezzo
        XCTAssertEqual(g.winner, 0)
        XCTAssertNil(g.currentPlayer)
    }

    func testIllegalRejected() {
        var g = Checkers()
        XCTAssertFalse(g.apply("0-9"))     // casella occupata dalla propria pedina
        XCTAssertFalse(g.apply("40-33"))   // pezzo dell'avversario
        XCTAssertFalse(g.apply("x"))
    }
}

final class DotsTests: XCTestCase {
    func testBoxGivesPointAndExtraTurn() {
        var g = Dots(players: 3)
        XCTAssertEqual(g.n, 5)
        XCTAssertTrue(g.apply("h:0:0")); XCTAssertEqual(g.turn, 1)
        XCTAssertTrue(g.apply("h:1:0")); XCTAssertEqual(g.turn, 2)
        XCTAssertTrue(g.apply("v:0:0")); XCTAssertEqual(g.turn, 0)
        XCTAssertTrue(g.apply("v:0:1"))
        XCTAssertEqual(g.scores, [1, 0, 0])
        XCTAssertEqual(g.turn, 0)          // ha chiuso: rigioca
        XCTAssertEqual(g.boxes[0], 0)
        XCTAssertFalse(g.apply("v:0:1"))   // linea già tracciata
        XCTAssertFalse(g.apply("h:9:0"))
    }

    func testDoubleBoxAndGameOver() {
        var g = Dots(players: 2)
        XCTAssertEqual(g.n, 4)
        var count = 0
        for r in 0...4 { for c in 0..<4 { XCTAssertTrue(g.apply("h:\(r):\(c)")); count += 1 } }
        for r in 0..<4 { for c in 0...4 { XCTAssertTrue(g.apply("v:\(r):\(c)")); count += 1 } }
        XCTAssertEqual(count, 40)
        XCTAssertTrue(g.isOver)
        XCTAssertEqual(g.scores.reduce(0, +), 16)
        XCTAssertNil(g.currentPlayer)
    }
}

final class DiceTests: XCTestCase {
    func testScoring() {
        XCTAssertEqual(DiceCategory.threes.score([3, 3, 1, 3, 6]), 9)
        XCTAssertEqual(DiceCategory.threeKind.score([3, 3, 1, 3, 6]), 16)
        XCTAssertEqual(DiceCategory.fourKind.score([3, 3, 1, 3, 6]), 0)
        XCTAssertEqual(DiceCategory.fullHouse.score([2, 2, 5, 5, 5]), 25)
        XCTAssertEqual(DiceCategory.fullHouse.score([5, 5, 5, 5, 5]), 0)
        XCTAssertEqual(DiceCategory.smallStraight.score([1, 2, 3, 4, 6]), 30)
        XCTAssertEqual(DiceCategory.smallStraight.score([1, 2, 3, 5, 6]), 0)
        XCTAssertEqual(DiceCategory.largeStraight.score([2, 3, 4, 5, 6]), 40)
        XCTAssertEqual(DiceCategory.fiveKind.score([4, 4, 4, 4, 4]), 50)
        XCTAssertEqual(DiceCategory.chance.score([1, 2, 3, 4, 6]), 16)
    }

    func testSameDiceOnEveryPhoneAndHolding() {
        var a = DiceGame(players: 3, seed: stableSeed("partita-1"))
        var b = DiceGame(players: 3, seed: stableSeed("partita-1"))
        XCTAssertTrue(a.apply("r00000")); XCTAssertTrue(b.apply("r00000"))
        XCTAssertEqual(a.dice, b.dice)
        XCTAssertTrue(a.dice.allSatisfy { (1...6).contains($0) })
        let kept = a.dice[0]
        XCTAssertTrue(a.apply("r10000"))
        XCTAssertEqual(a.dice[0], kept)          // il dado tenuto non cambia
        XCTAssertTrue(a.apply("r10000"))
        XCTAssertFalse(a.apply("r00000"))        // massimo 3 tiri
        XCTAssertTrue(a.apply("s:12"))
        XCTAssertEqual(a.turn, 1)
        XCTAssertFalse(a.apply("s:0"))           // prima bisogna tirare
    }

    func testDifferentGamesDifferentDice() {
        var seen = Set<[Int]>()
        for i in 0..<10 {
            var g = DiceGame(players: 2, seed: stableSeed("g\(i)"))
            _ = g.apply("r00000")
            seen.insert(g.dice)
        }
        XCTAssertGreaterThan(seen.count, 5)
    }

    func testFullGameEndsWithWinner() {
        var g = DiceGame(players: 2, seed: stableSeed("intera"))
        for _ in 0..<13 {
            for _ in 0..<2 {
                XCTAssertTrue(g.apply("r00000"))
                let free = g.scores[g.turn].firstIndex { $0 == nil }!
                XCTAssertTrue(g.apply("s:\(free)"))
            }
        }
        XCTAssertTrue(g.isOver)
        XCTAssertNil(g.currentPlayer)
        XCTAssertFalse(g.apply("r00000"))
        let snap = Snapshot.dice(g)
        XCTAssertTrue(snap.status(names: ["A", "B"]).contains("punti"))
    }

    func testUpperBonus() {
        var g = DiceGame(players: 2, seed: 1)
        g.scores[0] = [3, 6, 9, 12, 15, 18, nil, nil, nil, nil, nil, nil, nil]
        XCTAssertEqual(g.bonus(0), 35)
        XCTAssertEqual(g.total(0), 63 + 35)
    }
}

final class SnapshotTests: XCTestCase {
    func testInvalidMovesRejected() {
        XCTAssertNil(Snapshot.build(kind: .connect4, players: 2, seed: 0, moves: ["7"]))
        XCTAssertNil(Snapshot.build(kind: .checkers, players: 2, seed: 0, moves: ["0-1"]))
        XCTAssertNil(Snapshot.build(kind: .dots, players: 3, seed: 0, moves: ["h:0:0", "h:0:0"]))
        XCTAssertNil(Snapshot.build(kind: .yacht, players: 2, seed: 0, moves: ["s:0"]))
        XCTAssertNotNil(Snapshot.build(kind: .chess, players: 2, seed: 0, moves: ["e2e4"]))
    }

    func testCurrentPlayerRotates() {
        let s = Snapshot.build(kind: .dots, players: 4, seed: 0, moves: ["h:0:0", "h:0:1", "h:0:2"])
        XCTAssertEqual(s?.currentPlayer, 3)
        let c = Snapshot.build(kind: .chess, players: 2, seed: 0, moves: ["e2e4"])
        XCTAssertEqual(c?.currentPlayer, 1)
    }

    func testStableSeedIsStable() {
        XCTAssertEqual(stableSeed("abc"), stableSeed("abc"))
        XCTAssertNotEqual(stableSeed("abc"), stableSeed("abd"))
        XCTAssertEqual(stableSeed(""), 0xcbf29ce484222325)
    }
}
