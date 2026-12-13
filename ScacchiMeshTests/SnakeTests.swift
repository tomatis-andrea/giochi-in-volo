import XCTest
@testable import ScacchiMesh

final class SnakeEngineTests: XCTestCase {
    private let noInput: [Int: RTInput] = [:]

    func testArenaFillsWithComputerSnakes() {
        let e = SnakeEngine(players: 2, seed: 1)
        XCTAssertEqual(e.snakes.count, SnakeC.total)
        XCTAssertEqual(e.snakes.filter { !$0.bot }.count, 2)
        XCTAssertEqual(SnakeEngine(players: 1, seed: 1).snakes.count, SnakeC.total)
        XCTAssertEqual(SnakeEngine(players: 6, seed: 1).snakes.filter(\.bot).count, 2)
        XCTAssertEqual(SnakeC.name(3, humans: 2, names: ["Andrea", "Luca"]), "Vipera")
        XCTAssertEqual(GameKind.snake.minPlayers, 1, "si può giocare anche da soli")
    }

    func testEatingMakesYouLonger() {
        let e = SnakeEngine(players: 1, seed: 1)
        e.clearFood()
        e.place(0, x: 0, y: 0, angle: 0)
        e.putFood(0, x: 20, y: 0, v: 3)
        e.step(dt: 1.0 / 30, inputs: noInput)
        XCTAssertEqual(e.snakes[0].length, SnakeC.startLength + 3, accuracy: 0.001)
        // Il cibo normale ricompare da un'altra parte
        XCTAssertGreaterThan(e.food[0].v, 0)
        XCTAssertNotEqual(e.food[0].x, 20)
    }

    func testHeadIntoAnotherBodyMeansOut() {
        let e = SnakeEngine(players: 1, seed: 1)
        e.clearFood()
        e.place(0, x: 0, y: 0, angle: 0)                                    // va verso destra
        e.place(1, x: 30, y: -60, angle: -Double.pi / 2, length: 60)       // corpo verticale sulla sua strada
        for _ in 0..<12 where e.snakes[0].alive { e.step(dt: 1.0 / 30, inputs: noInput) }
        XCTAssertFalse(e.snakes[0].alive)
        XCTAssertTrue(e.snakes[1].alive)
        XCTAssertEqual(e.snakes[1].kills, 1)
        XCTAssertGreaterThan(e.food[SnakeC.regularFood...].filter { $0.v > 0 }.count, 3, "chi è fuori diventa cibo")
    }

    func testBorderAndRespawn() {
        let e = SnakeEngine(players: 1, seed: 2)
        e.place(0, x: SnakeC.radius - 15, y: 0, angle: 0)
        e.step(dt: 1.0 / 30, inputs: noInput)
        XCTAssertFalse(e.snakes[0].alive)
        for _ in 0..<Int(SnakeC.respawnTime * 30) + 2 { e.step(dt: 1.0 / 30, inputs: noInput) }
        XCTAssertTrue(e.snakes[0].alive)
        XCTAssertEqual(e.snakes[0].gen, 1)
        XCTAssertLessThan(hypot(e.snakes[0].x, e.snakes[0].y), SnakeC.radius * 0.85)
    }

    func testJoystickSteersAndTurboCosts() {
        let e = SnakeEngine(players: 1, seed: 3)
        e.clearFood()
        e.place(0, x: 0, y: 0, angle: 0, length: 50)
        let up = RTInput(p: 0, x: 0, y: -1, a: false, b: true)
        for _ in 0..<30 { e.step(dt: 1.0 / 30, inputs: [0: up]) }
        XCTAssertLessThan(e.snakes[0].y, -100, "gira verso l'alto e corre")
        XCTAssertLessThan(e.snakes[0].length, 47)
        XCTAssertGreaterThan(e.food.filter { $0.v > 0 }.count, 2, "il turbo lascia palline")
        // Joystick lasciato: continua nella stessa direzione
        let a0 = e.snakes[0].angle
        for _ in 0..<10 { e.step(dt: 1.0 / 30, inputs: [0: RTInput(p: 0, x: 0, y: 0, a: false, b: false)]) }
        XCTAssertEqual(e.snakes[0].angle, a0, accuracy: 0.05)
    }

    func testComputerSnakesPlayWell() {
        let e = SnakeEngine(players: 1, seed: 4)
        var deaths = 0
        var wasAlive = e.snakes.map(\.alive)
        for _ in 0..<(30 * 30) {
            e.step(dt: 1.0 / 30, inputs: noInput)
            for (i, s) in e.snakes.enumerated() {
                if wasAlive[i] && !s.alive && s.bot { deaths += 1 }
                wasAlive[i] = s.alive
            }
        }
        let bestBot = e.snakes.filter(\.bot).map(\.best).max() ?? 0
        XCTAssertGreaterThan(bestBot, 30, "mangiano")
        XCTAssertLessThan(deaths, 12, "non si schiantano di continuo")
    }

    func testFrameAndEnd() throws {
        let e = SnakeEngine(players: 2, seed: 5)
        for _ in 0..<20 { e.step(dt: 1.0 / 30, inputs: noInput) }
        let f = try JSONDecoder().decode(SnakeFrame.self, from: e.frameData())
        XCTAssertEqual(f.s.count, SnakeC.total)
        XCTAssertTrue(f.s.allSatisfy { $0.count == 9 })
        XCTAssertGreaterThanOrEqual(f.f.count, 45)
        XCTAssertEqual(f.m, "Mangia e cresci!")
        XCTAssertLessThan(e.frameData().count, 4000, "scena leggera: va bene anche sul Wi-Fi tra telefoni")
        e.step(dt: SnakeC.matchTime, inputs: noInput)
        XCTAssertTrue(e.isOver)
        let text = e.result(names: ["Andrea", "Luca"])
        XCTAssertTrue(text.hasPrefix("Vince "))
        XCTAssertTrue(text.contains("Record:"))
    }
}

final class SnakeWorldTests: XCTestCase {
    func testBodiesAndFoodRebuiltFromFrames() {
        let e = SnakeEngine(players: 1, seed: 6)
        let w = SnakeWorld()
        var now = Date(timeIntervalSince1970: 1000)
        w.ingest(e.frameData(), now: now)
        XCTAssertEqual(w.cur.count, SnakeC.total)
        XCTAssertGreaterThan(w.trails[0].count, 10, "il corpo c'è subito, dritto dietro la testa")
        for _ in 0..<12 {
            e.step(dt: 1.0 / 30, inputs: [:])
            now += 1.0 / 30
            w.ingest(e.frameData(), now: now)
        }
        XCTAssertEqual(w.cur[0].x, e.snakes[0].x, accuracy: 0.1)
        // In 10 scene tutti i posti del cibo sono passati almeno una volta
        XCTAssertEqual(w.foodV, e.food.map(\.v))
        let head = w.head(0, 1)!.p
        let body = w.body(0, head: head)
        XCTAssertEqual(body.first, head)
        var length = 0.0
        for k in 1..<body.count { length += Double(hypot(body[k].x - body[k - 1].x, body[k].y - body[k - 1].y)) }
        XCTAssertEqual(length, SnakeC.bodyLength(w.cur[0].len), accuracy: 12)
        // La stessa scena arrivata due volte (Multipeer e rete insieme) non sposta niente.
        // Ogni chiamata a frameData() fa girare il cibo, quindi la scena va presa una volta sola.
        let scene = e.frameData()
        w.ingest(scene, now: now + 0.5)
        let before = (w.prevAt, w.curAt)
        w.ingest(scene, now: now + 1)
        XCTAssertEqual(w.prevAt, before.0)
        XCTAssertEqual(w.curAt, before.1)
    }

    func testOutAndBackShowEffects() {
        let e = SnakeEngine(players: 1, seed: 7)
        let w = SnakeWorld()
        var now = Date(timeIntervalSince1970: 2000)
        w.ingest(e.frameData(), now: now)
        e.place(0, x: SnakeC.radius - 12, y: 0, angle: 0)
        e.step(dt: 1.0 / 30, inputs: [:])
        now += 0.033
        w.ingest(e.frameData(), now: now)
        XCTAssertFalse(w.cur[0].alive)
        XCTAssertTrue(w.trails[0].isEmpty)
        XCTAssertTrue(w.effects.contains { $0.kind == 0 && $0.color == 0 })
        for _ in 0..<Int(SnakeC.respawnTime * 30) + 2 {
            e.step(dt: 1.0 / 30, inputs: [:])
            now += 0.033
            w.ingest(e.frameData(), now: now)
        }
        XCTAssertTrue(w.cur[0].alive)
        XCTAssertNotNil(w.head(0, 1))
        XCTAssertGreaterThan(w.trails[0].count, 5)
        w.ingest(nil)
        XCTAssertTrue(w.cur.isEmpty)
    }
}
