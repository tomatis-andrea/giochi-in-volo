import XCTest
@testable import ScacchiMesh

/// Scie di luce: swipe, scie, turbo, round e computer.
final class TrailsTests: XCTestCase {
    private let dt = 1.0 / 30

    /// Quattro persone che non toccano niente: vanno dritte (così si prova una moto alla volta).
    private func engine() -> TrailsEngine {
        let e = TrailsEngine(players: 4, seed: 2)
        e.countdown = 0
        return e
    }

    private func run(_ e: TrailsEngine, _ seconds: Double, _ inputs: [Int: RTInput] = [:]) {
        for _ in 0..<Int(seconds * 30) { e.step(dt: dt, inputs: inputs) }
    }

    func testComputerFillsTheTrack() {
        let e = TrailsEngine(players: 1)
        XCTAssertEqual(e.riders.count, TrailsC.total)
        XCTAssertTrue(e.isBot(1) && e.isBot(3))
        XCTAssertFalse(e.isBot(0))
        XCTAssertEqual(e.name(1), TrailsC.botNames[0])
        XCTAssertEqual(Set(e.riders.map { "\($0.x),\($0.y)" }).count, TrailsC.total)
    }

    func testCountdownThenRideAndLeaveTrail() {
        let e = TrailsEngine(players: 4)
        let x0 = e.riders[0].x
        run(e, 1)
        XCTAssertEqual(e.riders[0].x, x0, "fermi durante il conto alla rovescia")
        run(e, 3)
        XCTAssertGreaterThan(e.riders[0].x, x0 + 5)
        XCTAssertEqual(e.grid[e.riders[0].y * TrailsC.cols + x0 + 1], 0, "dietro resta la scia")
    }

    func testSwipeTurnsButNeverReverses() {
        let e = engine()
        e.step(dt: dt, inputs: [0: RTInput(p: 0, x: 0, y: -1, na: 1)])
        run(e, 0.3, [0: RTInput(p: 0, x: 0, y: -1, na: 1)])
        XCTAssertEqual(e.riders[0].dy, -1, "swipe in su: gira")
        XCTAssertEqual(e.riders[0].dx, 0)
        e.step(dt: dt, inputs: [0: RTInput(p: 0, x: 0, y: 1, na: 2)])
        run(e, 0.3, [0: RTInput(p: 0, x: 0, y: 1, na: 2)])
        XCTAssertEqual(e.riders[0].dy, -1, "l'inversione non vale")
        XCTAssertTrue(e.riders[0].alive)
    }

    func testTwoQuickSwipesMakeAUTurn() {
        let e = engine()
        let y0 = e.riders[0].y
        e.step(dt: dt, inputs: [0: RTInput(p: 0, x: 0, y: 1, na: 1)])
        e.step(dt: dt, inputs: [0: RTInput(p: 0, x: -1, y: 0, na: 2)])
        run(e, 0.4, [0: RTInput(p: 0, x: -1, y: 0, na: 2)])
        XCTAssertEqual(e.riders[0].dx, -1, "giù e poi a sinistra: inversione a U")
        XCTAssertEqual(e.riders[0].y, y0 + 1)
        XCTAssertGreaterThan(e.riders[0].corners.count, 2)
    }

    func testBorderKillsAndLastOneWinsTheRound() {
        let e = engine()
        // Restano la 0, che sta per sbattere contro il bordo, e la 2, che ha strada libera
        e.riders[1].alive = false
        e.riders[3].alive = false
        e.riders[0].x = TrailsC.cols - 3
        run(e, 0.5)
        XCTAssertFalse(e.riders[0].alive, "il bordo è fatale")
        XCTAssertEqual(e.wins[2], 1, "l'ultima moto rimasta vince il round")
        XCTAssertEqual(e.winnerOfRound, 2)
        XCTAssertEqual(e.message, "Round a Giocatore 3!")
        XCTAssertGreaterThan(e.pause, 0)
    }

    func testBoostIsFasterThenRecharges() {
        let e = engine()
        let x0 = e.riders[0].x, x2 = e.riders[2].x
        e.step(dt: dt, inputs: [0: RTInput(p: 0, nb: 1)])
        run(e, 1, [0: RTInput(p: 0, nb: 1)])
        XCTAssertGreaterThan(e.riders[0].x - x0, e.riders[2].x - x2 + 4, "col turbo si va più veloci")
        XCTAssertEqual(e.riders[0].charge, 0)
        e.step(dt: dt, inputs: [0: RTInput(p: 0, nb: 2)])
        XCTAssertEqual(e.riders[0].boost, 0, accuracy: 0.3, "scarico: niente secondo turbo")
    }

    func testMatchEndsAtThreeRounds() {
        let f = engine()
        f.wins = [2, 0, 0, 0]
        f.riders[1].alive = false
        f.riders[2].alive = false
        f.riders[3].x = 3
        f.riders[3].dx = -1
        run(f, TrailsC.roundPause + 1)
        XCTAssertTrue(f.isOver)
        XCTAssertTrue(f.result(names: ["Andrea", "Luca", "Marco", "Sara"]).contains("Andrea"))
    }

    func testComputerRidersAvoidCrashing() {
        var lengths: [Double] = []
        for seed in 1...4 {
            let e = TrailsEngine(players: 1, seed: UInt64(seed))
            e.autopilot = [0]
            e.countdown = 0
            var t = 0.0
            while e.pause == 0 && t < 120 { e.step(dt: dt, inputs: [:]); t += dt }
            lengths.append(t)
        }
        let avg = lengths.reduce(0, +) / Double(lengths.count)
        XCTAssertGreaterThan(avg, 12, "il computer sa stare in pista: round lunghi \(lengths)")
    }

    func testFrameDecodes() throws {
        let e = engine()
        run(e, 1, [0: RTInput(p: 0, x: 0, y: 1, na: 1)])
        let data = e.frameData()
        let f = try JSONDecoder().decode(TrailsFrame.self, from: data)
        XCTAssertEqual(f.r.count, TrailsC.total)
        XCTAssertEqual(f.c[0].count % 2, 0)
        XCTAssertGreaterThan(f.c[0].count, 4, "l'angolo della svolta c'è")
        XCTAssertLessThan(data.count, 1500)
    }
}
