import XCTest
@testable import ScacchiMesh

private func input(_ p: Int, x: Float = 0, y: Float = 0, a: Bool = false, b: Bool = false) -> RTInput {
    RTInput(p: p, x: x, y: y, a: a, b: b)
}

final class SoccerEngineTests: XCTestCase {
    func testKickoffPositionsAndTeams() {
        let e = SoccerEngine(players: 4)
        XCTAssertEqual(e.cars.count, 4)
        XCTAssertGreaterThan(e.cars[0].y, SoccerC.h / 2)   // blu in basso
        XCTAssertLessThan(e.cars[1].y, SoccerC.h / 2)      // arancio in alto
        XCTAssertEqual(SoccerEngine.team(2), 0)
        XCTAssertEqual(SoccerEngine.team(3), 1)
        XCTAssertNotEqual(e.cars[0].x, e.cars[2].x)        // compagni affiancati
    }

    func testCarDrivesTowardJoystick() {
        let e = SoccerEngine(players: 2)
        e.pause = 0
        let startY = e.cars[0].y
        for _ in 0..<30 { e.step(dt: 1.0 / 30, inputs: [0: input(0, y: -1)]) }
        XCTAssertLessThan(e.cars[0].y, startY - 50)        // è andata verso l'alto
    }

    func testBallIntoTopGoalScoresForBlue() {
        let e = SoccerEngine(players: 2)
        e.pause = 0
        e.bx = SoccerC.w / 2; e.by = 30; e.bvx = 0; e.bvy = -800
        for _ in 0..<10 { e.step(dt: 1.0 / 30, inputs: [:]) }
        XCTAssertEqual(e.score, [1, 0])
        XCTAssertGreaterThan(e.pause, 0)                   // pausa dopo il gol
        XCTAssertEqual(e.by, SoccerC.h / 2)                // palla al centro
    }

    func testBallBouncesOffWallOutsideGoal() {
        let e = SoccerEngine(players: 2)
        e.pause = 0
        e.bx = 60; e.by = 30; e.bvx = 0; e.bvy = -800
        for _ in 0..<10 { e.step(dt: 1.0 / 30, inputs: [:]) }
        XCTAssertEqual(e.score, [0, 0])
        XCTAssertGreaterThan(e.bvy, 0)                     // rimbalzata
    }

    func testCarPushesBall() {
        let e = SoccerEngine(players: 2)
        e.pause = 0
        e.cars[0].x = 300; e.cars[0].y = 520
        e.cars[1].x = 520; e.cars[1].y = 100   // l'avversario lontano dalla traiettoria
        e.bx = 300; e.by = 470
        for _ in 0..<20 { e.step(dt: 1.0 / 30, inputs: [0: input(0, y: -1)]) }
        XCTAssertLessThan(e.bvy, -50)                      // la palla va verso l'alto
    }

    func testTimeUpWithWinnerEndsAndTieGoesToGoldenGoal() {
        let e = SoccerEngine(players: 2)
        e.pause = 0
        e.score = [2, 1]
        e.time = 0.01
        e.step(dt: 1.0 / 30, inputs: [:])
        XCTAssertTrue(e.isOver)
        XCTAssertTrue(e.result(names: ["Andrea", "Luca"]).contains("Andrea"))

        let t = SoccerEngine(players: 2)
        t.pause = 0
        t.time = 0.01
        t.step(dt: 1.0 / 30, inputs: [:])
        XCTAssertFalse(t.isOver)
        XCTAssertTrue(t.overtime)
        t.goal(1)
        XCTAssertTrue(t.isOver)
    }

    func testFrameDecodes() throws {
        let e = SoccerEngine(players: 3)
        let f = try JSONDecoder().decode(SoccerFrame.self, from: e.frameData())
        XCTAssertEqual(f.c.count, 3)
        XCTAssertEqual(f.s, [0, 0])
        XCTAssertLessThan(e.frameData().count, 600)        // scena piccola: va bene 30 volte al secondo
    }
}

final class ArenaEngineTests: XCTestCase {
    func testMovementBlockedByWalls() {
        var x = 300.0, y = 450.0   // dentro il blocco centrale
        ArenaEngine.resolve(&x, &y, ArenaC.r)
        XCTAssertFalse(ArenaC.blocks[2].contains(x, y))
        var ex = -50.0, ey = 2000.0
        ArenaEngine.resolve(&ex, &ey, ArenaC.r)
        XCTAssertEqual(ex, ArenaC.r)
        XCTAssertEqual(ey, ArenaC.h - ArenaC.r)
    }

    func testShootingHitsAndKO() {
        let e = ArenaEngine(players: 2, seed: 1)
        e.msgTimer = 0
        e.fighters[0].x = 300; e.fighters[0].y = 600
        e.fighters[1].x = 300; e.fighters[1].y = 800
        e.fighters[1].hp = 20
        e.step(dt: 1.0 / 30, inputs: [0: input(0, a: true)])   // spara (mira automatica in basso)
        XCTAssertEqual(e.bullets.count, 3)
        XCTAssertLessThan(e.fighters[0].ammo, 3)
        for _ in 0..<20 { e.step(dt: 1.0 / 30, inputs: [0: input(0, a: true)]) }
        XCTAssertFalse(e.fighters[1].alive)
        XCTAssertEqual(e.fighters[0].kos, 1)
        XCTAssertGreaterThan(e.fighters[0].superCharge, 0)
        // Rientra dopo 3 secondi
        for _ in 0..<100 { e.step(dt: 1.0 / 30, inputs: [:]) }
        XCTAssertTrue(e.fighters[1].alive)
        XCTAssertEqual(e.fighters[1].hp, 100)
    }

    func testBulletsStopAtWalls() {
        let e = ArenaEngine(players: 2, seed: 1)
        e.fighters[0].x = 300; e.fighters[0].y = 340   // sopra il blocco centrale
        e.fighters[1].x = 300; e.fighters[1].y = 560   // sotto il blocco centrale
        e.step(dt: 1.0 / 30, inputs: [0: input(0, a: true)])
        for _ in 0..<20 { e.step(dt: 1.0 / 30, inputs: [:]) }
        XCTAssertEqual(e.fighters[1].hp, 100)          // il muro ha protetto
        XCTAssertTrue(e.bullets.isEmpty)
    }

    func testHoldingButtonFiresOnlyOnce() {
        let e = ArenaEngine(players: 2, seed: 1)
        e.step(dt: 1.0 / 30, inputs: [0: input(0, a: true)])
        e.step(dt: 1.0 / 30, inputs: [0: input(0, a: true)])
        XCTAssertGreaterThanOrEqual(e.fighters[0].ammo, 2)   // un solo colpo usato
    }

    func testSuperBurstAndMatchEnd() {
        let e = ArenaEngine(players: 4, seed: 1)
        e.fighters[0].superCharge = 100
        e.step(dt: 1.0 / 30, inputs: [0: input(0, b: true)])
        XCTAssertEqual(e.bullets.count, 12)
        XCTAssertEqual(e.fighters[0].superCharge, 0)
        e.time = 0.01
        e.step(dt: 1.0 / 30, inputs: [:])
        XCTAssertTrue(e.isOver)
        XCTAssertFalse(e.result(names: ["A", "B", "C", "D"]).isEmpty)
    }
}

final class TrailsEngineTests: XCTestCase {
    private func run(_ e: TrailsEngine, seconds: Double, _ inputs: [Int: RTInput] = [:]) {
        for _ in 0..<Int(seconds * 30) { e.step(dt: 1.0 / 30, inputs: inputs) }
    }

    func testRidersMoveAndLeaveTrail() {
        let e = TrailsEngine(players: 2)
        e.pause = 0
        let y0 = e.riders[0].y
        run(e, seconds: 0.5)
        XCTAssertLessThan(e.riders[0].y, y0)
        XCTAssertEqual(e.grid[y0 * TrailsC.cols + e.riders[0].x], 0)
    }

    func testCannotReverse() {
        let e = TrailsEngine(players: 2)
        e.pause = 0
        run(e, seconds: 0.3, [0: input(0, y: 1)])   // va su: giù è vietato
        XCTAssertEqual(e.riders[0].dy, -1)
    }

    func testWallKillsAndRoundGoesToSurvivor() {
        let e = TrailsEngine(players: 2)
        e.pause = 0
        // Il giocatore 0 va dritto verso sinistra contro il bordo; l'1 gira in tondo nel campo aperto
        run(e, seconds: 0.2, [0: input(0, x: -1)])
        run(e, seconds: 1.0, [0: input(0, x: -1)])
        XCTAssertFalse(e.riders[0].alive)
        XCTAssertEqual(e.wins[1], 1)
        let f = try? JSONDecoder().decode(TrailsFrame.self, from: e.frameData())
        XCTAssertEqual(f?.rw, 1)
        XCTAssertEqual(f?.m, "ROUND")
    }

    func testHeadOnBothOut() {
        let e = TrailsEngine(players: 2)
        e.pause = 0
        e.riders[0].x = 10; e.riders[0].y = 20; e.riders[0].dx = 1; e.riders[0].dy = 0; e.riders[0].wantX = 1; e.riders[0].wantY = 0
        e.riders[1].x = 12; e.riders[1].y = 20; e.riders[1].dx = -1; e.riders[1].dy = 0; e.riders[1].wantX = -1; e.riders[1].wantY = 0
        e.advance()
        XCTAssertFalse(e.riders[0].alive)
        XCTAssertFalse(e.riders[1].alive)
        XCTAssertEqual(e.wins, [0, 0])
    }

    func testMatchEndsAtThreeRounds() {
        let e = TrailsEngine(players: 2)
        e.wins = [2, 0]
        e.pause = 0
        run(e, seconds: 1.2, [1: input(1, x: 1)])   // l'1 va a sbattere a destra
        XCTAssertEqual(e.wins[0], 3)
        run(e, seconds: 3)
        XCTAssertTrue(e.isOver)
        XCTAssertTrue(e.result(names: ["Andrea", "Luca"]).contains("Andrea"))
    }

    func testFrameOnlyWhenChanged() throws {
        let e = TrailsEngine(players: 3)
        XCTAssertTrue(e.wantsFrame)
        XCTAssertFalse(e.wantsFrame)
        let f = try JSONDecoder().decode(TrailsFrame.self, from: e.frameData())
        XCTAssertEqual(f.g.count, TrailsC.cols * TrailsC.rows)
        XCTAssertEqual(f.h.count, 3)
    }
}

final class RealtimeSnapshotTests: XCTestCase {
    func testLobbyStartAndEnd() {
        guard case .realtime(let s0, let r0)? = Snapshot.build(kind: .soccer, players: 2, seed: 0, moves: []) else { return XCTFail() }
        XCTAssertFalse(s0); XCTAssertNil(r0)
        guard case .realtime(let s1, _)? = Snapshot.build(kind: .arena, players: 3, seed: 0, moves: ["start"]) else { return XCTFail() }
        XCTAssertTrue(s1)
        guard case .realtime(_, let r2)? = Snapshot.build(kind: .trails, players: 2, seed: 0, moves: ["start", "end:Vince Luca"]) else { return XCTFail() }
        XCTAssertEqual(r2, "Vince Luca")
        XCTAssertNil(Snapshot.build(kind: .soccer, players: 2, seed: 0, moves: ["boh"]))
        XCTAssertNil(Snapshot.build(kind: .soccer, players: 2, seed: 0, moves: ["start"])?.currentPlayer)
    }
}

final class RealtimeSyncTests: XCTestCase {
    private func waitUntil(_ timeout: TimeInterval, _ what: String, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(condition(), "Scaduto il tempo: \(what)")
    }

    func testInputsReachHostAndScenesReachEveryone() {
        let room = "rt-\(UUID().uuidString.prefix(6))"
        let a = Mesh(name: "Andrea", room: room, saveKey: nil, transports: [.multipeer, .network])
        let b = Mesh(name: "Luca", room: room, saveKey: nil, transports: [.multipeer, .network])
        let c = Mesh(name: "Marco", room: room, saveKey: nil, transports: [.multipeer, .network])
        defer { a.stop(); b.stop(); c.stop() }
        waitUntil(60, "tre telefoni collegati") { a.connected.count == 2 && b.connected.count == 2 && c.connected.count == 2 }

        a.selectGame(.soccer)
        waitUntil(10, "tutti su Turbo Calcio") { b.state.kind == .soccer && c.state.kind == .soccer }
        a.join()
        waitUntil(10, "Andrea seduto per tutti") { b.state.players == ["Andrea"] }
        b.join()
        waitUntil(10, "Luca seduto per tutti") { a.state.players == ["Andrea", "Luca"] && c.state.players.count == 2 }
        XCTAssertTrue(a.isHost)
        XCTAssertFalse(b.isHost)

        b.startRealtime()
        waitUntil(10, "la partita parte per tutti") { a.isRealtimeRunning && c.isRealtimeRunning }

        // Il joystick di Luca arriva all'host
        var received: [RTInput] = []
        a.onInput = { received.append($0) }
        b.sendInput(RTInput(p: 1, x: 0.5, y: -1, a: false, b: true))
        waitUntil(10, "il joystick arriva all'host") { received.contains { $0.p == 1 && $0.b } }

        // Le scene dell'host arrivano a giocatori e spettatori (il motore parte da solo sul telefono di chi ospita)
        XCTAssertNotNil(a.host.engine)
        XCTAssertNil(b.host.engine)
        waitUntil(10, "le scene arrivano a Luca e a Marco") { b.feed.frame != nil && c.feed.frame != nil }
        let frame = try? JSONDecoder().decode(SoccerFrame.self, from: b.feed.frame ?? Data())
        XCTAssertEqual(frame?.c.count, 2)

        // Fine partita: il risultato arriva a tutti e si torna alla scelta
        a.finishRealtime("Vince Andrea! Blu 1 – 0 Arancio")
        waitUntil(10, "il risultato arriva a tutti") { c.state.moves.count == 2 && !b.isRealtimeRunning }
        XCTAssertNil(a.host.engine, "a partita finita il motore si ferma")
        guard case .realtime(_, let r) = c.snapshot else { return XCTFail() }
        XCTAssertEqual(r, "Vince Andrea! Blu 1 – 0 Arancio")
    }
}
