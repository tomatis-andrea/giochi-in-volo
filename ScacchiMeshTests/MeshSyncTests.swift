import XCTest
@testable import ScacchiMesh

// Due telefoni simulati nello stesso processo: si trovano con Multipeer
// e si scambiano davvero la partita attraverso la rete del simulatore.
final class MeshSyncTests: XCTestCase {
    private func waitUntil(_ timeout: TimeInterval, _ what: String, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertTrue(condition(), "Scaduto il tempo: \(what)")
    }

    // Ogni canale da solo deve bastare; e anche i due insieme.
    func testSyncMultipeerOnly() { twoPhonesSync([.multipeer]) }
    func testSyncNetworkOnly() { twoPhonesSync([.network]) }
    func testSyncBothChannels() { twoPhonesSync([.multipeer, .network]) }

    private func twoPhonesSync(_ transports: Set<Mesh.Transport>) {
        let room = "test-\(UUID().uuidString.prefix(6))"
        let a = Mesh(name: "Andrea", room: room, saveKey: nil, transports: transports)
        let b = Mesh(name: "Luca", room: room, saveKey: nil, transports: transports)
        defer { a.stop(); b.stop() }

        waitUntil(60, "i due telefoni si collegano") { a.connected.contains("Luca") && b.connected.contains("Andrea") }

        a.join()
        waitUntil(10, "Luca vede Andrea col bianco") { b.state.players == ["Andrea"] }
        b.join()
        waitUntil(10, "Andrea vede Luca col nero") { a.state.players == ["Andrea", "Luca"] }

        // Il nero non può muovere quando tocca al bianco
        b.play("e7e5")
        XCTAssertTrue(b.state.moves.isEmpty)

        a.play("e2e4")
        waitUntil(10, "la mossa del bianco arriva al nero") { b.state.moves == ["e2e4"] }
        XCTAssertTrue(b.canMove)
        XCTAssertFalse(a.canMove)

        b.play("e7e5")
        waitUntil(10, "la mossa del nero arriva al bianco") { a.state.moves == ["e2e4", "e7e5"] }

        // Una mossa illegale non viene accettata
        a.play("e4e5")
        XCTAssertEqual(a.state.moves.count, 2)

        a.undo()
        waitUntil(10, "l'annullamento arriva al nero") { b.state.moves == ["e2e4"] }

        a.newGame(rotate: true)
        waitUntil(10, "la nuova partita a colori scambiati arriva al nero") {
            b.state.moves.isEmpty && b.state.players == ["Luca", "Andrea"]
        }
    }

    func testOtherRoomIsIgnored() {
        let a = Mesh(name: "Andrea", room: "stanza-a-\(UUID().uuidString.prefix(6))", saveKey: nil, transports: [.multipeer, .network])
        let b = Mesh(name: "Estraneo", room: "stanza-b-\(UUID().uuidString.prefix(6))", saveKey: nil, transports: [.multipeer, .network])
        defer { a.stop(); b.stop() }
        RunLoop.main.run(until: Date().addingTimeInterval(8))
        XCTAssertTrue(a.connected.isEmpty)
        XCTAssertTrue(b.connected.isEmpty)
    }

    func testThreePhonesSpectatorSeesMoves() {
        let room = "test-\(UUID().uuidString.prefix(6))"
        let a = Mesh(name: "Andrea", room: room, saveKey: nil, transports: [.multipeer, .network])
        let b = Mesh(name: "Luca", room: room, saveKey: nil, transports: [.multipeer, .network])
        let c = Mesh(name: "Marco", room: room, saveKey: nil, transports: [.multipeer, .network])
        defer { a.stop(); b.stop(); c.stop() }
        waitUntil(60, "tre telefoni collegati") { c.connected.count == 2 && a.connected.count == 2 }
        a.join()
        waitUntil(10, "Luca vede Andrea seduto") { b.state.players == ["Andrea"] }
        b.join()
        waitUntil(10, "Andrea vede Luca seduto") { a.state.players == ["Andrea", "Luca"] }
        a.play("g1f3")
        waitUntil(10, "lo spettatore vede la mossa") { c.state.moves == ["g1f3"] }
        XCTAssertNil(c.mySeat)
        XCTAssertFalse(c.canMove)
        c.join()   // a partita iniziata non ci si siede
        XCTAssertEqual(c.state.players, ["Andrea", "Luca"])

        // In tre a Punti e quadratini: i turni girano tra tutti
        a.selectGame(.dots)
        waitUntil(10, "tutti vedono il nuovo gioco") { b.state.kind == .dots && c.state.kind == .dots }
        c.join()
        waitUntil(10, "Marco si siede ed è visto da tutti") { a.state.players.count == 3 && b.state.players.count == 3 }
        a.play("h:0:0")
        waitUntil(10, "mossa 1 arriva") { b.canMove }
        b.play("h:1:0")
        waitUntil(10, "mossa 2 arriva") { c.canMove }
        c.play("v:0:0")
        waitUntil(10, "mossa 3 arriva") { a.canMove }
        a.play("v:0:1")   // chiude il quadratino: Andrea prende il punto e rigioca
        waitUntil(10, "il punto è visto da tutti") {
            if case .dots(let g) = c.snapshot { return g.scores[0] == 1 } else { return false }
        }
        XCTAssertTrue(a.canMove)

        // Dadi in tre: stessi dadi su tutti i telefoni
        a.selectGame(.yacht)
        waitUntil(10, "tutti vedono i dadi") { b.state.kind == .yacht && c.state.kind == .yacht }
        XCTAssertEqual(c.state.players.count, 3)
        a.play("r00000")
        waitUntil(10, "il tiro arriva") { b.state.moves == ["r00000"] && c.state.moves == ["r00000"] }
        guard case .dice(let da) = a.snapshot, case .dice(let db) = b.snapshot, case .dice(let dc) = c.snapshot else {
            return XCTFail("stato dei dadi mancante")
        }
        XCTAssertEqual(da.dice, db.dice)
        XCTAssertEqual(db.dice, dc.dice)
    }

    func testLateJoinerReceivesGame() {
        let room = "test-\(UUID().uuidString.prefix(6))"
        let a = Mesh(name: "Andrea", room: room, saveKey: nil, transports: [.multipeer, .network])
        defer { a.stop() }
        a.join()
        a.play("d2d4")   // da solo non si può iniziare
        XCTAssertTrue(a.state.moves.isEmpty)

        let b = Mesh(name: "Luca", room: room, saveKey: nil, transports: [.multipeer, .network])
        defer { b.stop() }
        waitUntil(60, "Luca riceve il tavolo") { b.state.players == ["Andrea"] }
        b.join()
        waitUntil(10, "Andrea vede Luca") { a.state.players.count == 2 }
        a.play("d2d4")
        XCTAssertEqual(a.state.moves, ["d2d4"])

        let c = Mesh(name: "Marco", room: room, saveKey: nil, transports: [.multipeer, .network])
        defer { c.stop() }
        waitUntil(60, "chi arriva dopo riceve la partita in corso") { c.state.moves == ["d2d4"] && c.state.players.first == "Andrea" }
    }
}
