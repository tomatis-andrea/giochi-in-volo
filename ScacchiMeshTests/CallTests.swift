import XCTest
@testable import ScacchiMesh

// Chiamate di gruppo: voce compressa, code contro i ritardi, chi è in chiamata, pacchetti tra telefoni.

private func tone(_ n: Int, amp: Float = 0.3, freq: Float = 440, start: Int = 0) -> [Float] {
    (0..<n).map { amp * sin(2 * .pi * freq * Float($0 + start) / Float(VoiceC.sampleRate)) }
}

final class VoiceCodecTests: XCTestCase {
    func testMuLawKeepsTheVoice() {
        let x = tone(640)
        let y = VoiceCodec.decode(VoiceCodec.encode(x))
        XCTAssertEqual(y.count, 640)
        for (a, b) in zip(x, y) { XCTAssertEqual(a, b, accuracy: 0.02) }
        XCTAssertEqual(VoiceCodec.encode(x).count, 640, "un byte per campione")
    }

    func testSilenceStaysSilentAndLoudIsClipped() {
        XCTAssertEqual(VoiceCodec.decode(VoiceCodec.encode([0]))[0], 0, accuracy: 0.001)
        let loud = VoiceCodec.decode(VoiceCodec.encode([5, -5, .nan]))
        XCTAssertEqual(loud[0], 1, accuracy: 0.03)
        XCTAssertEqual(loud[1], -1, accuracy: 0.03)
        XCTAssertEqual(loud[2], 0, accuracy: 0.001)
        XCTAssertEqual(VoiceCodec.level(tone(640, amp: 0.5)), 0.5 / Float(2).squareRoot(), accuracy: 0.01)
        XCTAssertEqual(VoiceCodec.level([]), 0)
    }
}

final class VoiceMixerTests: XCTestCase {
    func testWaitsFor60msThenPlays() {
        let m = VoiceMixer()
        m.push(from: "a", seq: 1, samples: [Float](repeating: 0.2, count: 640))
        XCTAssertEqual(m.pull(320).max(), 0, "con 40 ms in coda si aspetta ancora")
        m.push(from: "a", seq: 2, samples: [Float](repeating: 0.2, count: 640))
        let out = m.pull(320)
        XCTAssertEqual(out[0], 0.2, accuracy: 0.0001)
        XCTAssertEqual(m.buffered("a"), 960)
    }

    func testDuplicatesAndOldPacketsAreDropped() {
        let m = VoiceMixer()
        m.push(from: "a", seq: 5, samples: [Float](repeating: 0.1, count: 640))
        m.push(from: "a", seq: 5, samples: [Float](repeating: 0.1, count: 640))   // dal secondo canale
        m.push(from: "a", seq: 4, samples: [Float](repeating: 0.1, count: 640))   // in ritardo
        XCTAssertEqual(m.buffered("a"), 640)
        // Rientrato in chiamata: si ricomincia da 1
        m.push(from: "a", seq: 900, samples: [Float](repeating: 0.1, count: 640))
        m.push(from: "a", seq: 1, samples: [Float](repeating: 0.1, count: 640))
        XCTAssertEqual(m.buffered("a"), 1920)
        // Uscito senza salutare (fuori portata) e rientrato poco dopo: dopo un silenzio si riparte
        let t = Date()
        m.push(from: "b", seq: 40, samples: [Float](repeating: 0.1, count: 640), now: t)
        m.push(from: "b", seq: 2, samples: [Float](repeating: 0.1, count: 640), now: t.addingTimeInterval(0.3))
        XCTAssertEqual(m.buffered("b"), 640, "subito dopo è un pacchetto vecchio")
        m.push(from: "b", seq: 3, samples: [Float](repeating: 0.1, count: 640), now: t.addingTimeInterval(3))
        XCTAssertEqual(m.buffered("b"), 1280)
    }

    func testTwoVoicesAddUpAndNeverClip() {
        let m = VoiceMixer()
        m.push(from: "a", seq: 1, samples: [Float](repeating: 0.2, count: 960))
        m.push(from: "b", seq: 1, samples: [Float](repeating: 0.3, count: 960))
        XCTAssertEqual(m.pull(10)[0], 0.5, accuracy: 0.0001)
        m.reset()
        m.push(from: "a", seq: 1, samples: [Float](repeating: 0.9, count: 960))
        m.push(from: "b", seq: 1, samples: [Float](repeating: 0.9, count: 960))
        let out = m.pull(10)[0]
        XCTAssertLessThanOrEqual(out, 1)
        XCTAssertGreaterThan(out, 0.9)
    }

    func testEmptyQueueWaitsAgainAndLongDelayCatchesUp() {
        let m = VoiceMixer()
        m.push(from: "a", seq: 1, samples: [Float](repeating: 0.2, count: 960))
        XCTAssertEqual(m.pull(960).last!, 0.2, accuracy: 0.0001)
        XCTAssertEqual(m.pull(10).max(), 0, "voce finita: silenzio")
        m.push(from: "a", seq: 2, samples: [Float](repeating: 0.2, count: 320))
        XCTAssertEqual(m.pull(10).max(), 0, "coda corta: si aspetta di nuovo i 60 ms")
        for k in 3..<20 { m.push(from: "a", seq: k, samples: [Float](repeating: 0.2, count: 640)) }
        XCTAssertLessThanOrEqual(m.buffered("a"), VoiceC.maxBuffer, "mai più di 400 ms di ritardo")
        m.forget("a")
        XCTAssertEqual(m.buffered("a"), 0)
    }
}

final class CallRosterTests: XCTestCase {
    func testStartJoinLeaveAndTimeout() {
        var r = CallRoster()
        let t0 = Date()
        XCTAssertEqual(r.receive(CallPacket(from: "a", name: "Andrea", conv: "g"), now: t0), .started(conv: "g", by: "Andrea"))
        XCTAssertEqual(r.receive(CallPacket(from: "b", name: "Luca", conv: "g"), now: t0), .joined(conv: "g", name: "Luca"))
        XCTAssertNil(r.receive(CallPacket(from: "b", name: "Luca", conv: "g"), now: t0), "il «ci sono» di ogni secondo non è una novità")
        XCTAssertEqual(r.participants("g").map(\.name), ["Andrea", "Luca"])
        XCTAssertEqual(r.receive(CallPacket(from: "a", name: "Andrea", conv: "g", left: true), now: t0), .left(conv: "g", name: "Andrea"))
        XCTAssertNil(r.receive(CallPacket(from: "a", name: "Andrea", conv: "g", left: true), now: t0), "uscita doppia")
        // Luca non si sente più: dopo 4 secondi è fuori
        XCTAssertTrue(r.expire(now: t0.addingTimeInterval(3)).isEmpty)
        XCTAssertEqual(r.expire(now: t0.addingTimeInterval(4.1)).map(\.name), ["Luca"])
        XCTAssertTrue(r.activeConversations.isEmpty)
    }

    func testOneCallAtATimeAndWhoIsSpeaking() {
        var r = CallRoster()
        let t0 = Date()
        r.receive(CallPacket(from: "a", name: "Andrea", conv: "g1"), now: t0)
        r.receive(CallPacket(from: "a", name: "Andrea", conv: "g2"), now: t0)
        XCTAssertEqual(r.activeConversations, ["g2"], "chi entra in una chiamata esce dall'altra")
        r.receive(CallPacket(from: "a", name: "Andrea", conv: "g2", seq: 1, level: 0.2, audio: Data([1])), now: t0)
        XCTAssertTrue(r.participants("g2")[0].isSpeaking(t0.addingTimeInterval(0.2)))
        XCTAssertFalse(r.participants("g2")[0].isSpeaking(t0.addingTimeInterval(1)))
        r.receive(CallPacket(from: "a", name: "Andrea", conv: "g2", muted: true), now: t0)
        XCTAssertFalse(r.participants("g2")[0].isSpeaking(t0), "col microfono spento non parla")
    }
}

final class CallCoreTests: XCTestCase {
    /// Telefoni collegati tra loro: ognuno riceve i pacchetti di tutti gli altri.
    private func link(_ phones: [CallCore]) -> () -> [CallPacket] {
        var sent: [CallPacket] = []
        for a in phones {
            a.transmit = { p in
                sent.append(p)
                for b in phones where b !== a { b.receive(p) }
            }
        }
        return { sent }
    }

    func testSilenceSendsNothingVoiceSendsPackets() {
        let a = CallCore(myId: "a", myName: "Andrea"), b = CallCore(myId: "b", myName: "Luca")
        let sent = link([a, b])
        var events: [CallRoster.Event] = []
        b.onEvent = { events.append($0) }
        a.join("g")
        XCTAssertEqual(events, [.started(conv: "g", by: "Andrea")])
        XCTAssertEqual(b.participants("g").map(\.name), ["Andrea"], "Luca vede la chiamata anche senza entrare")
        a.capture([Float](repeating: 0, count: 3200))
        XCTAssertTrue(sent().allSatisfy { $0.audio == nil }, "zitto: solo il «ci sono»")
        a.capture(tone(1280))
        let voice = sent().filter { $0.audio != nil }
        XCTAssertEqual(voice.map(\.seq), [1, 2])
        XCTAssertEqual(voice[0].audio?.count, VoiceC.packetSamples)
        XCTAssertEqual(b.mixer.buffered("a"), 0, "Luca non è in chiamata: non ascolta")
        XCTAssertLessThan(try JSONEncoder().encode(voice[0]).count, 1100, "pacchetto piccolo")
    }

    func testEveryoneInTheCallHearsTheVoice() {
        let a = CallCore(myId: "a", myName: "Andrea"), b = CallCore(myId: "b", myName: "Luca"),
            c = CallCore(myId: "c", myName: "Marco"), d = CallCore(myId: "d", myName: "Giulia")
        _ = link([a, b, c, d])
        a.join("g"); b.join("g"); c.join("g"); d.join("altra")
        XCTAssertEqual(b.participants("g").map(\.name).sorted(), ["Andrea", "Luca", "Marco"])
        a.capture(tone(1280))
        XCTAssertEqual(b.mixer.buffered("a"), 1280)
        XCTAssertEqual(c.mixer.buffered("a"), 1280)
        XCTAssertEqual(d.mixer.buffered("a"), 0, "chi è in un'altra chiamata non sente")
        XCTAssertGreaterThan(b.mixer.pull(640).map(abs).max()!, 0.2, "si sente davvero")
        XCTAssertTrue(b.participants("g").first { $0.id == "a" }!.isSpeaking(Date()))
    }

    func testMuteLeaveAndEndOfWords() {
        let a = CallCore(myId: "a", myName: "Andrea"), b = CallCore(myId: "b", myName: "Luca")
        let sent = link([a, b])
        a.join("g"); b.join("g")
        let t0 = Date()
        a.capture(tone(640), now: t0)
        // Le fini delle parole (più piano) partono ancora per un attimo, poi si smette
        a.capture([Float](repeating: 0.001, count: 640), now: t0.addingTimeInterval(0.2))
        a.capture([Float](repeating: 0.001, count: 640), now: t0.addingTimeInterval(0.6))
        XCTAssertEqual(sent().filter { $0.audio != nil }.count, 2)
        a.muted = true
        a.capture(tone(1280), now: t0.addingTimeInterval(1))
        XCTAssertEqual(sent().filter { $0.audio != nil }.count, 2, "microfono spento: non parte niente")
        a.heartbeat()
        XCTAssertEqual(b.participants("g").first { $0.id == "a" }?.muted, true, "gli altri vedono il microfono spento")
        a.leave()
        XCTAssertEqual(b.participants("g").map(\.name), ["Luca"])
        XCTAssertNil(a.conv)
        a.capture(tone(1280))
        XCTAssertEqual(sent().filter { $0.audio != nil }.count, 2, "fuori dalla chiamata il microfono non manda niente")
    }

    func testGreenRingsFollowWhoIsTalking() {
        let a = CallCore(myId: "a", myName: "Andrea"), b = CallCore(myId: "b", myName: "Luca")
        _ = link([a, b])
        let t0 = Date()
        a.join("g", now: t0); b.join("g", now: t0)
        XCTAssertEqual(b.speaking(now: t0), [], "nessuno parla")
        a.capture(tone(640), now: t0)
        XCTAssertEqual(a.speaking(now: t0), ["a"], "io parlo: anello anche su di me")
        XCTAssertEqual(b.speaking(now: t0.addingTimeInterval(0.1)), ["a"], "Luca vede Andrea che parla")
        XCTAssertEqual(b.speaking(now: t0.addingTimeInterval(0.6)), [], "smesso di parlare: l'anello si spegne")
        XCTAssertEqual(a.speaking(now: t0.addingTimeInterval(0.6)), [])
        a.muted = true
        a.capture(tone(640), now: t0.addingTimeInterval(1))
        XCTAssertEqual(a.speaking(now: t0.addingTimeInterval(1)), [], "microfono spento: niente anello")
        XCTAssertEqual(b.speaking(now: t0.addingTimeInterval(1)), [])
        b.leave()
        XCTAssertEqual(b.speaking(), [], "fuori dalla chiamata")
    }

    func testOnlyMembersHearAndSilentPhonesDropOut() {
        let a = CallCore(myId: "a", myName: "Andrea"), b = CallCore(myId: "b", myName: "Luca")
        _ = link([a, b])
        b.canJoin = { $0 != "segreto" }
        a.join("segreto")
        XCTAssertTrue(b.activeConversations.isEmpty, "gruppo di cui Luca non fa parte: non lo vede")
        a.join("g")
        XCTAssertEqual(b.activeConversations, ["g"])
        var events: [CallRoster.Event] = []
        b.onEvent = { events.append($0) }
        b.heartbeat(now: Date().addingTimeInterval(5))   // Andrea sparito senza salutare (batteria, distanza)
        XCTAssertEqual(events, [.left(conv: "g", name: "Andrea")])
        XCTAssertTrue(b.activeConversations.isEmpty)
    }

    func testPacketsRoundTripAsJSON() throws {
        let p = CallPacket(from: "a", name: "Andrea", conv: "g", seq: 3, muted: false, level: 0.25, audio: Data([1, 2, 3]))
        XCTAssertEqual(try JSONDecoder().decode(CallPacket.self, from: JSONEncoder().encode(p)), p)
    }
}

final class AudioRoutesTests: XCTestCase {
    private let mic = AudioPort(kind: .builtInMic, uid: "mic", name: "Microfono iPhone")
    private let receiver = AudioPort(kind: .receiver, uid: "rcv", name: "Ricevitore")
    private let speaker = AudioPort(kind: .speaker, uid: "spk", name: "Altoparlante")

    func testOnlyThePhone() {
        let routes = AudioRoutes.list(inputs: [mic], outputs: [speaker])
        XCTAssertEqual(routes.map(\.id), [AudioRoutes.receiverId, AudioRoutes.speakerId])
        XCTAssertEqual(AudioRoutes.current(input: mic, output: speaker, in: routes), AudioRoutes.speakerId)
        XCTAssertEqual(AudioRoutes.current(input: mic, output: receiver, in: routes), AudioRoutes.receiverId)
    }

    func testAirPodsComeFirstAndAreActive() {
        let airIn = AudioPort(kind: .bluetooth, uid: "AA:BB-tsco", name: "AirPods Pro di Andrea")
        let airOut = AudioPort(kind: .bluetooth, uid: "AA:BB-tsco", name: "AirPods Pro di Andrea")
        let routes = AudioRoutes.list(inputs: [mic, airIn], outputs: [airOut])
        XCTAssertEqual(routes.map(\.id), ["AA:BB-tsco", AudioRoutes.receiverId, AudioRoutes.speakerId])
        XCTAssertEqual(routes[0].icon, "airpodspro")
        XCTAssertTrue(routes[0].isExternal)
        XCTAssertEqual(AudioRoutes.current(input: airIn, output: airOut, in: routes), "AA:BB-tsco")
        // Sceglie il vivavoce: le cuffie restano in elenco per tornarci
        let later = AudioRoutes.list(inputs: [mic, airIn], outputs: [speaker])
        XCTAssertEqual(later.count, 3)
        XCTAssertEqual(AudioRoutes.current(input: mic, output: speaker, in: later), AudioRoutes.speakerId)
    }

    func testSameHeadphonesWithDifferentIdsAppearOnce() {
        let btIn = AudioPort(kind: .bluetooth, uid: "11:22-tsco", name: "Cuffie Sony")
        let btOut = AudioPort(kind: .bluetoothListen, uid: "11:22-tacl", name: "Cuffie Sony")
        let routes = AudioRoutes.list(inputs: [mic, btIn], outputs: [btOut])
        XCTAssertEqual(routes.filter { $0.kind == .bluetooth }.count, 1)
        XCTAssertEqual(routes.first?.icon, "headphones")
        XCTAssertEqual(AudioRoutes.current(input: btIn, output: btOut, in: routes), "11:22-tsco")
    }

    func testListenOnlyHeadphonesUseThePhoneMicrophone() {
        let out = AudioPort(kind: .bluetoothListen, uid: "cc-a2dp", name: "Cassa Bluetooth")
        let routes = AudioRoutes.list(inputs: [mic], outputs: [out])
        XCTAssertEqual(routes.map(\.id), ["cc-a2dp", AudioRoutes.receiverId, AudioRoutes.speakerId])
        XCTAssertEqual(AudioRoutes.current(input: mic, output: out, in: routes), "cc-a2dp")
    }

    func testWiredHeadsetHidesTheEarpiece() {
        let wIn = AudioPort(kind: .wiredHeadset, uid: "wired-mic", name: "Microfono cuffie")
        let wOut = AudioPort(kind: .headphones, uid: "wired-out", name: "Cuffie")
        let routes = AudioRoutes.list(inputs: [mic, wIn], outputs: [wOut])
        XCTAssertEqual(routes.map(\.id), ["wired-mic", AudioRoutes.speakerId])
        XCTAssertEqual(routes[0].name, "Cuffie col filo")
        XCTAssertEqual(AudioRoutes.current(input: wIn, output: wOut, in: routes), "wired-mic")
        // Cuffie col filo senza microfono
        let plain = AudioRoutes.list(inputs: [mic], outputs: [wOut])
        XCTAssertEqual(plain.map(\.id), ["wired-out", AudioRoutes.speakerId])
    }

    func testCarAndNoRoute() {
        let car = AudioPort(kind: .car, uid: "car", name: "")
        let routes = AudioRoutes.list(inputs: [mic, car], outputs: [car])
        XCTAssertEqual(routes.first?.name, "Auto")
        XCTAssertEqual(routes.first?.icon, "car.fill")
        XCTAssertNil(AudioRoutes.current(input: nil, output: nil, in: routes))
    }
}
