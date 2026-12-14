import XCTest
@testable import ScacchiMesh

// Chiamata vera tra due telefoni simulati: presenza e voce passano da Multipeer e dalla rete Wi-Fi
// del simulatore, come in aereo. Il microfono non c'è: la voce è un tono generato.
final class CallSyncTests: XCTestCase {
    private func phone(_ id: String, _ name: String, room: String, _ transports: Set<Mesh.Transport>) -> (Mesh, CallCore) {
        let mesh = Mesh(name: name, room: room, saveKey: nil, transports: transports)
        let core = CallCore(myId: id, myName: name)
        core.transmit = { [weak mesh] p in mesh?.sendCall(p) }
        mesh.onCall = { [weak core] p in core?.receive(p) }
        return (mesh, core)
    }

    func testCallOverNetwork() { call([.network]) }
    func testCallOverMultipeer() { call([.multipeer]) }
    /// Come sul telefono vero: tutti e due i canali accesi, la voce parte una volta sola ma arriva.
    func testCallOverBothChannels() { call([.multipeer, .network]) }

    private func call(_ transports: Set<Mesh.Transport>) {
        let room = "call-\(UUID().uuidString.prefix(6))"
        let (ma, a) = phone("a-\(room)", "Andrea", room: room, transports)
        let (mb, b) = phone("b-\(room)", "Luca", room: room, transports)
        defer { ma.stop(); mb.stop() }
        var events: [CallRoster.Event] = []
        let lock = NSLock()
        b.onEvent = { e in lock.lock(); events.append(e); lock.unlock() }

        waitUntil(60, "i telefoni si collegano") { ma.connected.contains("Luca") && mb.connected.contains("Andrea") }

        // Andrea comincia: Luca vede la chiamata e chi l'ha cominciata
        a.join(ChatStore.everyone)
        waitUntil(10, "Luca vede la chiamata") { b.activeConversations.contains(ChatStore.everyone) }
        XCTAssertEqual(b.participants(ChatStore.everyone).map(\.name), ["Andrea"])
        lock.lock()
        XCTAssertTrue(events.contains { if case .started(_, "Andrea") = $0 { return true } else { return false } })
        lock.unlock()

        // Luca entra; Andrea parla per un secondo e la voce arriva nel mixer di Luca
        b.join(ChatStore.everyone)
        waitUntil(10, "Andrea vede Luca") { a.participants(ChatStore.everyone).count == 2 }
        var sawSpeaking = false
        for i in 0..<25 {
            a.capture(tone(VoiceC.packetSamples, start: i * VoiceC.packetSamples))
            RunLoop.main.run(until: Date().addingTimeInterval(0.04))
            if b.participants(ChatStore.everyone).first(where: { $0.name == "Andrea" })?.isSpeaking(Date()) == true { sawSpeaking = true }
        }
        XCTAssertTrue(sawSpeaking, "Luca vede Andrea che parla")
        waitUntil(10, "la voce arriva a Luca") { b.mixer.buffered("a-\(room)") >= VoiceC.startBuffer }
        let heard = b.mixer.pull(VoiceC.packetSamples)
        XCTAssertGreaterThan(VoiceCodec.level(heard), 0.1, "si sente il tono")

        // Microfono spento: Luca lo vede e non arriva più voce
        a.muted = true
        a.heartbeat()
        waitUntil(10, "Luca vede il microfono spento") {
            b.participants(ChatStore.everyone).first { $0.name == "Andrea" }?.muted == true
        }

        // Andrea esce: per Luca resta solo lui
        a.leave()
        waitUntil(10, "Andrea esce") { b.participants(ChatStore.everyone).map(\.name) == ["Luca"] }
        b.leave()
        waitUntil(10, "la chiamata finisce per Andrea") { a.activeConversations.isEmpty }
    }

    private func tone(_ n: Int, amp: Float = 0.3, freq: Float = 440, start: Int = 0) -> [Float] {
        (0..<n).map { amp * sin(2 * .pi * freq * Float(start + $0) / Float(VoiceC.sampleRate)) }
    }
}
