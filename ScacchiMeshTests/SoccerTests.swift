import XCTest
@testable import ScacchiMesh

/// Turbo Calcio visto di lato: guida, salti, capriole, turbo, muri, porte, distruzioni e computer.
final class SoccerTests: XCTestCase {
    private let dt = 1.0 / 30

    private func engine(_ players: Int = 2) -> SoccerEngine {
        let e = SoccerEngine(players: players, seed: 3)
        e.kickoff = 0
        e.message = nil
        return e
    }

    private func run(_ e: SoccerEngine, _ seconds: Double, _ inputs: (Int) -> [Int: RTInput] = { _ in [:] }) {
        for k in 0..<Int(seconds * 30) { e.step(dt: dt, inputs: inputs(k)) }
    }

    /// Tiene ferme le macchine che non si provano (il posto 1 è una persona che non tocca niente).
    private func still(_ e: SoccerEngine) -> [Int: RTInput] { [1: RTInput(p: 1)] }

    func testKickoffTeamsAndBots() {
        XCTAssertEqual(SoccerEngine(players: 1).cars.count, 2, "da soli: uno contro il computer")
        XCTAssertEqual(SoccerEngine(players: 2).cars.count, 2)
        XCTAssertEqual(SoccerEngine(players: 3).cars.count, 4, "in tre: due contro due, con il computer")
        let e = SoccerEngine(players: 4)
        XCTAssertLessThan(e.cars[0].p.x, SoccerC.w / 2)
        XCTAssertGreaterThan(e.cars[1].p.x, SoccerC.w / 2)
        XCTAssertEqual(e.cars[0].nose.x, 1, accuracy: 0.01, "Blu guarda verso destra")
        XCTAssertEqual(e.cars[1].nose.x, -1, accuracy: 0.01, "Arancio verso sinistra")
        // Durante il conto alla rovescia nessuno si muove
        let x = e.cars[0].p.x
        for _ in 0..<35 { e.step(dt: dt, inputs: [0: RTInput(p: 0, x: 1)]) }
        XCTAssertEqual(e.cars[0].p.x, x)
        XCTAssertEqual(e.message, "2")
    }

    func testDrivesAndTurnsAround() {
        let e = engine()
        let x = e.cars[0].p.x
        run(e, 1) { _ in [0: RTInput(p: 0, x: 1), 1: RTInput(p: 1)] }
        XCTAssertGreaterThan(e.cars[0].p.x, x + 300)
        XCTAssertTrue(e.cars[0].grounded)
        XCTAssertEqual(e.cars[0].p.y, SoccerC.carR, accuracy: 3, "resta sul pavimento")
        // Joystick a sinistra: frena, si gira e va a sinistra
        run(e, 1.5) { _ in [0: RTInput(p: 0, x: -1), 1: RTInput(p: 1)] }
        XCTAssertEqual(e.cars[0].nose.x, -1, accuracy: 0.05)
        XCTAssertLessThan(e.cars[0].v.x, -300)
    }

    func testJumpDoubleJumpAndLanding() {
        let e = engine()
        e.step(dt: dt, inputs: [0: RTInput(p: 0, nb: 1), 1: RTInput(p: 1)])
        XCTAssertFalse(e.cars[0].grounded)
        run(e, 0.2) { _ in [0: RTInput(p: 0, nb: 1), 1: RTInput(p: 1)] }
        let single = e.cars[0].v.y
        e.step(dt: dt, inputs: [0: RTInput(p: 0, nb: 2), 1: RTInput(p: 1)])
        XCTAssertGreaterThan(e.cars[0].v.y, single + 400, "il secondo salto spinge ancora in alto")
        run(e, 2.5) { _ in [0: RTInput(p: 0, nb: 2), 1: RTInput(p: 1)] }
        XCTAssertTrue(e.cars[0].grounded, "riatterra")
        XCTAssertEqual(e.cars[0].up.y, 1, accuracy: 0.05, "sulle ruote")
    }

    func testFlipDodgesForward() {
        let e = engine()
        e.step(dt: dt, inputs: [0: RTInput(p: 0, nb: 1), 1: RTInput(p: 1)])
        run(e, 0.15) { _ in [0: RTInput(p: 0, nb: 1), 1: RTInput(p: 1)] }
        e.step(dt: dt, inputs: [0: RTInput(p: 0, x: 1, nb: 2), 1: RTInput(p: 1)])
        XCTAssertGreaterThan(e.cars[0].flip, 0)
        XCTAssertGreaterThan(e.cars[0].v.x, 650, "la capriola lancia in avanti")
        let phi = e.cars[0].phi
        run(e, 0.2) { _ in [0: RTInput(p: 0, x: 1, nb: 2), 1: RTInput(p: 1)] }
        XCTAssertLessThan(angleDiff(e.cars[0].phi, phi), -0.5, "capriola in avanti: il muso gira verso il basso")
    }

    func testBoostFliesAndRunsOut() {
        let e = engine()
        e.step(dt: dt, inputs: [0: RTInput(p: 0, nb: 1), 1: RTInput(p: 1)])
        // In aria il joystick in su punta il muso in su, il turbo fa salire
        run(e, 1.2) { _ in [0: RTInput(p: 0, y: -1, a: true, nb: 1), 1: RTInput(p: 1)] }
        XCTAssertGreaterThan(e.cars[0].p.y, 380, "vola")
        XCTAssertLessThan(e.cars[0].boost, 1, "il turbo finisce")
    }

    func testBallBouncesThenRests() {
        let e = engine()
        e.cars[0].p = V2(200, SoccerC.carR); e.cars[1].p = V2(1600, SoccerC.carR)
        e.ball = V2(SoccerC.w / 2, 600); e.ballV = .zero
        var peaks: [Double] = []
        var lastVy = 0.0
        for _ in 0..<(30 * 6) {
            e.step(dt: dt, inputs: still(e).merging([0: RTInput(p: 0)]) { a, _ in a })
            if lastVy > 0 && e.ballV.y <= 0 { peaks.append(e.ball.y) }
            lastVy = e.ballV.y
        }
        XCTAssertGreaterThanOrEqual(peaks.count, 2)
        if peaks.count >= 2 { XCTAssertLessThan(peaks[1], peaks[0], "ogni rimbalzo è più basso") }
        XCTAssertEqual(e.ball.y, SoccerC.ballR, accuracy: 3, "alla fine è appoggiata a terra")
    }

    func testGoalOnTheLeftCountsForOrangeThenKickoff() {
        let e = engine()
        e.cars[0].p = V2(1400, SoccerC.carR); e.cars[1].p = V2(1600, SoccerC.carR)
        e.ball = V2(120, SoccerC.ballR); e.ballV = V2(-1200, 0)
        run(e, 0.5) { _ in [0: RTInput(p: 0), 1: RTInput(p: 1)] }
        XCTAssertEqual(e.score, [0, 1])
        XCTAssertNotNil(e.message)
        run(e, SoccerC.goalPause + 0.1) { _ in [0: RTInput(p: 0), 1: RTInput(p: 1)] }
        XCTAssertGreaterThan(e.kickoff, 0, "dopo la festa si ricomincia dal centro")
        XCTAssertEqual(e.ball.x, SoccerC.w / 2, accuracy: 1)
    }

    func testBallAboveTheGoalBouncesBack() {
        let e = engine()
        e.cars[0].p = V2(1400, SoccerC.carR); e.cars[1].p = V2(1600, SoccerC.carR)
        e.ball = V2(200, 500); e.ballV = V2(-1500, 0)
        run(e, 0.4) { _ in [0: RTInput(p: 0), 1: RTInput(p: 1)] }
        XCTAssertEqual(e.score, [0, 0])
        XCTAssertGreaterThan(e.ballV.x, 0, "rimbalza sul muro sopra la porta")
    }

    func testDrivingIntoTheBallShootsIt() {
        let e = engine()
        e.cars[1].p = V2(1700, SoccerC.carR)
        e.cars[0].p = V2(500, SoccerC.carR)
        e.ball = V2(800, SoccerC.ballR); e.ballV = .zero
        run(e, 1.2) { _ in [0: RTInput(p: 0, x: 1, a: true), 1: RTInput(p: 1)] }
        XCTAssertGreaterThan(e.ballV.x, 900, "la palla parte più veloce della macchina")
        XCTAssertGreaterThan(e.touches, 0)
    }

    func testFastCarsRideWallsSlowCarsFall() {
        let e = engine()
        e.cars[1].p = V2(200, SoccerC.carR)
        // Sul muro di destra, ruote contro il muro, muso in su
        func place(speed: Double) {
            e.cars[0].p = V2(SoccerC.w - SoccerC.carR, 420)
            e.cars[0].phi = .pi
            e.cars[0].face = -1
            e.cars[0].v = V2(0, speed)
            e.cars[0].grounded = true
            e.cars[0].groundN = V2(-1, 0)
        }
        place(speed: 900)
        run(e, 0.3) { _ in [0: RTInput(p: 0, y: -1), 1: RTInput(p: 1)] }
        XCTAssertTrue(e.cars[0].grounded, "attaccata al muro")
        XCTAssertGreaterThan(e.cars[0].p.y, 540, "sale lungo il muro")
        XCTAssertGreaterThan(e.cars[0].p.x, SoccerC.w - 80)

        place(speed: 0)
        run(e, 0.8) { _ in [0: RTInput(p: 0), 1: RTInput(p: 1)] }
        XCTAssertLessThan(e.cars[0].p.y, 300, "piano piano non tiene: cade")
    }

    func testSupersonicHitDemolishesAndRespawns() {
        let e = engine()
        e.cars[0].p = V2(700, SoccerC.carR); e.cars[0].v = V2(1750, 0); e.cars[0].boosting = true
        e.cars[1].p = V2(860, SoccerC.carR); e.cars[1].v = .zero
        e.ball = V2(300, 600)
        e.step(dt: dt, inputs: [0: RTInput(p: 0, x: 1, a: true), 1: RTInput(p: 1)])
        XCTAssertGreaterThan(e.cars[1].demo, 0, "esplode")
        run(e, SoccerC.demoTime + 0.2) { _ in [0: RTInput(p: 0), 1: RTInput(p: 1)] }
        XCTAssertEqual(e.cars[1].demo, 0, "rinasce")
        XCTAssertGreaterThan(e.cars[1].p.x, SoccerC.w / 2, "vicino alla sua porta")
    }

    func testBigBoostPadRefills() {
        let e = engine()
        e.cars[0].boost = 0
        e.cars[0].p = V2(SoccerC.pads[0].x, SoccerC.carR)
        e.step(dt: dt, inputs: [0: RTInput(p: 0), 1: RTInput(p: 1)])
        XCTAssertEqual(e.cars[0].boost, 100)
        XCTAssertGreaterThan(e.padCooldown[0], 0)
    }

    func testTimeUpAndGoldenGoal() {
        let e = engine()
        e.score = [2, 1]
        e.time = 0.01
        e.step(dt: dt, inputs: [0: RTInput(p: 0), 1: RTInput(p: 1)])
        XCTAssertTrue(e.isOver)
        XCTAssertTrue(e.result(names: ["Andrea", "Luca"]).contains("Andrea"))

        let t = engine()
        t.time = 0.01
        t.step(dt: dt, inputs: [0: RTInput(p: 0), 1: RTInput(p: 1)])
        XCTAssertFalse(t.isOver)
        XCTAssertTrue(t.overtime)
        t.cars[0].p = V2(1400, SoccerC.carR); t.cars[1].p = V2(1600, SoccerC.carR)
        t.ball = V2(120, SoccerC.ballR); t.ballV = V2(-1200, 0)
        run(t, 0.5) { _ in [0: RTInput(p: 0), 1: RTInput(p: 1)] }
        XCTAssertTrue(t.isOver, "golden gol")
    }

    func testComputerCarsPlayAndScore() {
        let e = SoccerEngine(players: 1, seed: 9)
        e.autopilot = [0]
        var inside = true
        for _ in 0..<(30 * 120) {
            e.step(dt: dt, inputs: [:])
            for c in e.cars {
                if c.p.x < -SoccerC.goalD - 1 || c.p.x > SoccerC.w + SoccerC.goalD + 1 || c.p.y < -1 || c.p.y > SoccerC.h + 1 || c.p.x.isNaN { inside = false }
            }
            if e.ball.y < SoccerC.ballR - 2 || e.ball.y > SoccerC.h || e.ball.x.isNaN { inside = false }
            if e.isOver { break }
        }
        XCTAssertTrue(inside, "macchine e palla restano sempre nel campo")
        XCTAssertGreaterThan(e.score[0] + e.score[1], 0, "in due minuti il computer segna")
        XCTAssertGreaterThan(e.touches, 10)
    }

    func testRandomDrivingNeverLeavesTheArena() {
        let e = SoccerEngine(players: 4, seed: 5)
        e.kickoff = 0
        var rng = SplitMix(state: 77)
        var na = [0, 0, 0, 0]
        for k in 0..<(30 * 60) {
            var inputs: [Int: RTInput] = [:]
            for p in 0..<4 {
                if k % 7 == p { na[p] += 1 }
                inputs[p] = RTInput(p: p, x: Float(rng.range(-1, 1)), y: Float(rng.range(-1, 1)), a: rng.unit() < 0.4, nb: na[p])
            }
            e.step(dt: dt, inputs: inputs)
            for c in e.cars where c.demo == 0 {
                XCTAssertTrue(c.p.y > -2 && c.p.y < SoccerC.h + 2 && c.p.x > -SoccerC.goalD - 2 && c.p.x < SoccerC.w + SoccerC.goalD + 2,
                              "fuori dal campo: \(c.p)")
            }
        }
    }

    func testFrameIsSmallAndDecodes() throws {
        let e = SoccerEngine(players: 4)
        let data = e.frameData()
        let f = try JSONDecoder().decode(SoccerFrame.self, from: data)
        XCTAssertEqual(f.c.count, 4)
        XCTAssertEqual(f.s, [0, 0])
        XCTAssertEqual(f.n, 4)
        XCTAssertLessThan(data.count, 700)
    }
}
