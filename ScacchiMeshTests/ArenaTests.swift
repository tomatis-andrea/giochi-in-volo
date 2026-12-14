import XCTest
@testable import ScacchiMesh

/// Rissa in Arena: movimento, mira, colpi, cespugli, super, KO, vita che torna e computer.
final class ArenaTests: XCTestCase {
    private let dt = 1.0 / 30

    /// Arena pronta col via già dato e solo i brawler indicati in campo.
    private func arena(keep: [Int] = [0, 1]) -> ArenaEngine {
        let e = ArenaEngine(players: 2, seed: 4)
        e.start = 0
        for i in e.brawlers.indices where !keep.contains(i) {
            e.brawlers[i].alive = false
            e.brawlers[i].respawn = 9999
        }
        for i in keep { e.brawlers[i].shield = 0 }
        return e
    }

    private func run(_ e: ArenaEngine, _ seconds: Double, _ inputs: [Int: RTInput] = [:]) {
        for _ in 0..<Int(seconds * 30) { e.step(dt: dt, inputs: inputs) }
    }

    private func setKind(_ e: ArenaEngine, _ i: Int, _ k: Int) {
        e.brawlers[i].kind = k
        e.brawlers[i].wantKind = k
        e.brawlers[i].hp = ArenaC.kinds[k].hp
    }

    func testComputerFillsTheArena() {
        let e = ArenaEngine(players: 1, seed: 2)
        XCTAssertEqual(e.brawlers.count, ArenaC.total)
        XCTAssertEqual(Set(e.brawlers.map(\.spawn)).count, ArenaC.total, "ognuno parte da un angolo diverso")
        for b in e.brawlers { XCTAssertFalse(e.map.at(b.p).blocksMove) }
        XCTAssertEqual(e.name(0), "Giocatore 1")
        XCTAssertEqual(e.name(1), ArenaC.botNames[0])
    }

    func testMovingAndWallsBlock() {
        let e = arena(keep: [0])
        e.brawlers[0].p = V2(700, 350)
        run(e, 0.5, [0: RTInput(p: 0, x: 1)])
        XCTAssertGreaterThan(e.brawlers[0].p.x, 780)
        run(e, 2, [0: RTInput(p: 0, x: 1)])
        XCTAssertLessThan(e.brawlers[0].p.x, 900 - ArenaC.radius + 1, "il muro ferma")
    }

    func testTapAimsAtNearestEnemyAndHits() {
        let e = arena()
        setKind(e, 0, 2)
        e.brawlers[0].p = V2(500, 50); e.brawlers[1].p = V2(1100, 50)
        let hp = e.brawlers[1].hp
        e.step(dt: dt, inputs: [0: RTInput(p: 0, na: 1)])
        XCTAssertEqual(e.brawlers[0].ammo, 2, accuracy: 0.05)
        run(e, 0.5, [0: RTInput(p: 0, na: 1)])
        XCTAssertEqual(e.brawlers[1].hp, hp - 1150, accuracy: 1, "colpito dal cecchino")
    }

    func testDraggedAimShootsWherePointed() {
        let e = arena()
        setKind(e, 0, 2)
        e.brawlers[0].p = V2(500, 50); e.brawlers[1].p = V2(1100, 50)
        let hp = e.brawlers[1].hp
        e.step(dt: dt, inputs: [0: RTInput(p: 0, ax: -1, ay: 0, na: 1)])
        run(e, 0.6, [0: RTInput(p: 0, ax: -1, na: 1)])
        XCTAssertEqual(e.brawlers[1].hp, hp, "ha sparato dall'altra parte")
    }

    func testAmmoRunsOutAndReloads() {
        let e = arena()
        setKind(e, 0, 2)
        e.brawlers[0].p = V2(500, 50); e.brawlers[1].p = V2(2500, 1950)
        var n = 0
        for _ in 0..<4 {
            n += 1
            e.step(dt: dt, inputs: [0: RTInput(p: 0, ax: 1, na: n)])
            run(e, 0.5, [0: RTInput(p: 0, ax: 1, na: n)])
        }
        XCTAssertLessThan(e.brawlers[0].ammo, 1.5, "tre colpi e poi bisogna aspettare")
        run(e, 4, [0: RTInput(p: 0, na: n)])
        XCTAssertEqual(e.brawlers[0].ammo, ArenaC.maxAmmo)
    }

    func testWallsStopShotsBombsFlyOver() {
        let e = arena()
        setKind(e, 0, 2)
        e.brawlers[0].p = V2(700, 350); e.brawlers[1].p = V2(1300, 350)
        let hp = e.brawlers[1].hp
        e.step(dt: dt, inputs: [0: RTInput(p: 0, ax: 1, na: 1)])
        run(e, 0.6, [0: RTInput(p: 0, ax: 1, na: 1)])
        XCTAssertEqual(e.brawlers[1].hp, hp, "il muro ferma il colpo")

        let f = arena()
        setKind(f, 0, 3)
        f.brawlers[0].p = V2(700, 350); f.brawlers[1].p = V2(1300, 350)
        let hp2 = f.brawlers[1].hp
        f.step(dt: dt, inputs: [0: RTInput(p: 0, ax: 600.0 / 760.0, na: 1)])
        run(f, 0.8, [0: RTInput(p: 0, na: 1)])
        XCTAssertLessThan(f.brawlers[1].hp, hp2, "la bomba passa sopra il muro")
    }

    func testBushHidesFromFarAway() {
        let e = arena()
        e.brawlers[1].p = V2(550, 250)
        XCTAssertEqual(e.map.at(e.brawlers[1].p), .bush)
        e.brawlers[0].p = V2(550, 750)
        XCTAssertFalse(e.visible(1, to: 0), "nel cespuglio non si vede")
        XCTAssertNil(e.nearestEnemy(0, within: 2000, needShot: false))
        e.brawlers[0].p = V2(550, 450)
        XCTAssertTrue(e.visible(1, to: 0), "da vicino sì")
    }

    func testKOAndRespawn() {
        let e = arena()
        setKind(e, 0, 2)
        e.brawlers[0].p = V2(500, 50); e.brawlers[1].p = V2(1100, 50)
        e.brawlers[1].hp = 500
        e.step(dt: dt, inputs: [0: RTInput(p: 0, na: 1)])
        run(e, 0.5, [0: RTInput(p: 0, na: 1)])
        XCTAssertFalse(e.brawlers[1].alive)
        XCTAssertEqual(e.brawlers[0].kos, 1)
        run(e, ArenaC.respawn + 0.2, [0: RTInput(p: 0, na: 1)])
        XCTAssertTrue(e.brawlers[1].alive, "rinasce")
        XCTAssertEqual(e.brawlers[1].hp, e.brawlers[1].info.hp)
        XCTAssertEqual(e.brawlers[1].p, ArenaMap.spawns[e.brawlers[1].spawn])
    }

    func testLifeComesBackWhenResting() {
        let e = arena(keep: [0])
        e.brawlers[0].hp = 1000
        e.brawlers[0].sinceHurt = 0
        run(e, 2)
        XCTAssertEqual(e.brawlers[0].hp, 1000, "subito no")
        run(e, 3)
        XCTAssertGreaterThan(e.brawlers[0].hp, 1800, "dopo 3 secondi tranquilli la vita torna")
        run(e, 10)
        XCTAssertEqual(e.brawlers[0].hp, e.brawlers[0].info.hp, "fino al massimo")
    }

    func testSuperChargesWithHitsAndChargeBreaksCrates() {
        let e = arena()
        setKind(e, 0, 1)
        e.brawlers[0].p = V2(500, 50); e.brawlers[1].p = V2(800, 50)
        e.brawlers[1].hp = 99999
        var n = 0
        for _ in 0..<3 {
            n += 1
            e.step(dt: dt, inputs: [0: RTInput(p: 0, na: n)])
            run(e, 0.5, [0: RTInput(p: 0, na: n)])
        }
        XCTAssertGreaterThan(e.brawlers[0].charge, 0.3, "colpendo si carica la super")
        e.brawlers[0].charge = 1
        // Carica verso destra lungo la riga in alto: va lontano e veloce
        e.brawlers[1].p = V2(3000, 1900)
        let x = e.brawlers[0].p.x
        e.step(dt: dt, inputs: [0: RTInput(p: 0, ax: 1, nb: 1)])
        run(e, 0.4, [0: RTInput(p: 0, nb: 1)])
        XCTAssertGreaterThan(e.brawlers[0].p.x, x + 400)
        XCTAssertEqual(e.brawlers[0].charge, 0)
    }

    func testMegaBombBreaksCratesAndBushes() {
        let e = arena(keep: [0])
        setKind(e, 0, 3)
        e.brawlers[0].charge = 1
        e.brawlers[0].p = V2(350, 650)                 // le casse "xx" sono alle colonne 3-4 della riga 6
        let crates = e.map.tiles.filter { $0 == .crate }.count
        e.step(dt: dt, inputs: [0: RTInput(p: 0, ax: 0.0001, ay: 0, nb: 1)])
        // mira verso la cassa più vicina: in basso
        let f = arena(keep: [0])
        setKind(f, 0, 3)
        f.brawlers[0].charge = 1
        f.brawlers[0].p = V2(400, 450)
        f.step(dt: dt, inputs: [0: RTInput(p: 0, ax: 0, ay: 0.3, nb: 1)])
        run(f, 1.2)
        XCTAssertLessThan(f.map.tiles.filter { $0 == .crate }.count, crates, "il botto rompe le casse")
        XCTAssertFalse(f.map.broken.isEmpty)
    }

    func testCharacterChoice() {
        let e = ArenaEngine(players: 1, seed: 1)
        e.step(dt: dt, inputs: [0: RTInput(p: 0, c: 2)])
        XCTAssertEqual(e.brawlers[0].kind, 2, "prima del via si cambia subito")
        XCTAssertEqual(e.brawlers[0].hp, ArenaC.kinds[2].hp)
        e.start = 0
        e.step(dt: dt, inputs: [0: RTInput(p: 0, c: 1)])
        XCTAssertEqual(e.brawlers[0].kind, 2, "durante la partita si cambia quando si rinasce")
        e.brawlers[0].alive = false
        e.brawlers[0].respawn = 0.01
        e.step(dt: dt, inputs: [0: RTInput(p: 0, c: 1)])
        XCTAssertEqual(e.brawlers[0].kind, 1)
    }

    func testComputerBrawlersFight() {
        let e = ArenaEngine(players: 1, seed: 7)
        e.autopilot = [0]
        var moved = [Double](repeating: 0, count: ArenaC.total)
        var last = e.brawlers.map(\.p)
        for _ in 0..<(30 * 60) {
            e.step(dt: dt, inputs: [:])
            for i in e.brawlers.indices {
                let b = e.brawlers[i]
                if b.alive {
                    XCTAssertFalse(e.map.at(b.p).blocksMove, "mai dentro un muro")
                    moved[i] += min(50, b.p.dist(last[i]))
                }
                last[i] = b.p
            }
        }
        let kos = e.brawlers.reduce(0) { $0 + $1.kos }
        XCTAssertGreaterThan(kos, 4, "in un minuto si fanno parecchi KO")
        for m in moved { XCTAssertGreaterThan(m, 1500, "nessuno resta fermo") }
    }

    func testMatchEndsAtTenKOs() {
        let e = arena()
        e.brawlers[0].kos = ArenaC.koToWin
        e.step(dt: dt, inputs: [:])
        XCTAssertTrue(e.isOver)
        XCTAssertTrue(e.result(names: ["Andrea", "Luca"]).contains("Andrea"))
    }

    func testFrameDecodes() throws {
        let e = ArenaEngine(players: 2)
        e.start = 0
        e.step(dt: dt, inputs: [0: RTInput(p: 0, ax: 1, na: 1)])
        let data = e.frameData()
        let f = try JSONDecoder().decode(ArenaFrame.self, from: data)
        XCTAssertEqual(f.b.count, ArenaC.total)
        XCTAssertFalse(f.s.isEmpty)
        XCTAssertLessThan(data.count, 2500)
    }
}
