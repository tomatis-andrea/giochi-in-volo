import XCTest
@testable import ScacchiMesh

// Partite in tempo reale tra telefoni: attesa, inizio, fine e scene che passano dall'host a tutti.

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
