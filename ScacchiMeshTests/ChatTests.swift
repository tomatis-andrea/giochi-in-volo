import XCTest
@testable import ScacchiMesh

// Rete finta e deterministica: ogni telefono è collegato solo a quelli indicati.
// I pacchetti restano in coda finché non si chiama pump(), come una rete vera ma senza attese.
private final class FakeAir {
    private var stores: [String: ChatStore] = [:]
    private var links: [String: Set<String>] = [:]
    private var queue: [(to: String, packet: ChatPacket)] = []
    private(set) var delivered = 0

    func add(_ s: ChatStore) {
        stores[s.myId] = s
        s.transmit = { [weak self, id = s.myId] p in
            guard let self else { return }
            for other in self.links[id] ?? [] { self.queue.append((other, p)) }
        }
    }

    func link(_ a: ChatStore, _ b: ChatStore) {
        links[a.myId, default: []].insert(b.myId)
        links[b.myId, default: []].insert(a.myId)
        a.broadcastSummary()
        b.broadcastSummary()
    }

    func unlink(_ a: ChatStore, _ b: ChatStore) {
        links[a.myId]?.remove(b.myId)
        links[b.myId]?.remove(a.myId)
    }

    func pump() {
        var guardCount = 0
        while !queue.isEmpty {
            let (to, p) = queue.removeFirst()
            stores[to]?.handle(p)
            delivered += 1
            guardCount += 1
            if guardCount > 10_000 { XCTFail("i pacchetti non finiscono più"); queue = []; return }
        }
    }
}

final class ChatStoreTests: XCTestCase {
    private func store(_ id: String, _ name: String) -> ChatStore {
        ChatStore(myId: id, myName: name, fileURL: nil)
    }

    private func msg(_ sender: String, _ seq: Int, conv: String = ChatStore.everyone, text: String = "ciao") -> ChatMessage {
        ChatMessage(sender: sender, senderName: sender, seq: seq, conv: conv, date: Date(timeIntervalSince1970: Double(seq)),
                    kind: .text, text: text)
    }

    func testSummaryStopsAtFirstGap() {
        let s = store("me", "Andrea")
        s.seed([msg("x", 1), msg("x", 2), msg("x", 4), msg("y", 2)])
        XCTAssertEqual(s.summary()["x"], 2)
        XCTAssertEqual(s.summary()["y"], 0)
        // Chi ha fino al 2 di x riceve il 4 di x e tutto y
        let missing = s.missing(for: ["x": 2]).map(\.id)
        XCTAssertEqual(missing, ["x#4", "y#2"])
    }

    func testTwoPhonesExchangeTextAndTicks() {
        let air = FakeAir()
        let a = store("a", "Andrea"), b = store("b", "Luca")
        air.add(a); air.add(b)
        var notified: [String] = []
        b.onIncoming = { m, _ in notified.append(m.id) }
        air.link(a, b); air.pump()

        let m = a.post(.text, conv: ChatStore.everyone, text: "Ci sei?")
        XCTAssertFalse(a.isDelivered(m), "prima che arrivi è una spunta sola")
        air.pump()
        XCTAssertEqual(b.thread(ChatStore.everyone).map(\.text), ["Ci sei?"])
        XCTAssertEqual(notified, [m.id])
        XCTAssertTrue(a.isDelivered(m), "dopo il riassunto di Luca diventa consegnato")
        XCTAssertEqual(b.people["a"], "Andrea")

        // Lo stesso pacchetto due volte non crea doppioni né notifiche doppie
        b.handle(ChatPacket(from: "a", name: "Andrea", messages: [m]))
        XCTAssertEqual(b.thread(ChatStore.everyone).count, 1)
        XCTAssertEqual(notified.count, 1)
    }

    func testMessagesHopThroughAFriend() {
        // A e C non si vedono: passano da B
        let air = FakeAir()
        let a = store("a", "Andrea"), b = store("b", "Luca"), c = store("c", "Marco")
        [a, b, c].forEach(air.add)
        air.link(a, b); air.link(b, c); air.pump()
        a.sendText("Ciao a tutti", to: ChatStore.everyone)
        air.pump()
        XCTAssertEqual(c.thread(ChatStore.everyone).first?.text, "Ciao a tutti")
        c.sendText("Ciao Andrea!", to: ChatStore.everyone)
        air.pump()
        XCTAssertEqual(a.thread(ChatStore.everyone).map(\.text), ["Ciao a tutti", "Ciao Andrea!"])
    }

    func testLateFriendCatchesUp() {
        let air = FakeAir()
        let a = store("a", "Andrea"), b = store("b", "Luca")
        air.add(a); air.add(b)
        for i in 1...55 { a.sendText("messaggio \(i)", to: ChatStore.everyone) }   // più di un pacchetto da 40
        air.pump()
        XCTAssertTrue(b.thread(ChatStore.everyone).isEmpty)
        air.link(a, b); air.pump()
        XCTAssertEqual(b.thread(ChatStore.everyone).count, 55)
        XCTAssertEqual(b.summary()["a"], 55)
    }

    func testMessagesWrittenWhileApartArriveLater() {
        let air = FakeAir()
        let a = store("a", "Andrea"), b = store("b", "Luca")
        air.add(a); air.add(b)
        air.link(a, b); air.pump()
        air.unlink(a, b)
        a.sendText("sei lì?", to: ChatStore.everyone)
        b.sendText("io ci sono", to: ChatStore.everyone)
        air.pump()
        XCTAssertEqual(a.thread(ChatStore.everyone).count, 1)
        air.link(a, b); air.pump()
        XCTAssertEqual(a.thread(ChatStore.everyone).count, 2)
        XCTAssertEqual(b.thread(ChatStore.everyone).count, 2)
    }

    func testGroupsAreOnlyForMembers() {
        let air = FakeAir()
        let a = store("a", "Andrea"), b = store("b", "Luca"), c = store("c", "Marco")
        [a, b, c].forEach(air.add)
        air.link(a, b); air.link(b, c); air.link(a, c); air.pump()

        let g = a.createGroup(name: "Volo per Lisbona", memberIds: ["b"])
        a.sendText("solo per noi", to: g)
        air.pump()

        XCTAssertEqual(b.conversation(g)?.title, "Volo per Lisbona")
        XCTAssertEqual(Set(b.conversation(g).map { Array($0.members.keys) } ?? []), ["a", "b"])
        XCTAssertTrue(b.conversations.contains { $0.id == g })
        XCTAssertFalse(c.conversations.contains { $0.id == g }, "Marco non è nel gruppo")
        XCTAssertEqual(c.totalUnread, 0)
        XCTAssertEqual(b.conversation(g)?.unread, 1)

        // Aggiungere Marco e rinominare arriva a tutti
        b.addMembers(["c"], to: g)
        air.pump()
        XCTAssertTrue(c.conversations.contains { $0.id == g })
        XCTAssertEqual(c.conversation(g)?.members["c"], "Marco")
        c.rename(g, to: "Lisbona!")
        air.pump()
        XCTAssertEqual(a.conversation(g)?.title, "Lisbona!")
        XCTAssertEqual(a.thread(g).filter { $0.kind == .group }.count, 3)
    }

    func testDirectChatHasSameIdOnBothSides() {
        let air = FakeAir()
        let a = store("a", "Andrea"), b = store("b", "Luca")
        air.add(a); air.add(b)
        air.link(a, b); air.pump()
        let id = a.directConversation(with: "b")
        XCTAssertEqual(a.directConversation(with: "b"), id, "non ne crea una seconda")
        air.pump()
        XCTAssertEqual(b.directConversation(with: "a"), id)
        XCTAssertEqual(a.conversation(id)?.title, "Luca")
        XCTAssertEqual(b.conversation(id)?.title, "Andrea")
        XCTAssertEqual(a.conversation(id)?.isGroup, false)
        XCTAssertEqual(a.thread(id).filter { $0.kind == .group }.count, 1)
    }

    func testUnreadAndMarkRead() {
        let air = FakeAir()
        let a = store("a", "Andrea"), b = store("b", "Luca")
        air.add(a); air.add(b)
        air.link(a, b); air.pump()
        a.sendText("uno", to: ChatStore.everyone)
        a.sendText("due", to: ChatStore.everyone)
        air.pump()
        XCTAssertEqual(b.conversation(ChatStore.everyone)?.unread, 2)
        XCTAssertEqual(b.totalUnread, 2)
        XCTAssertEqual(a.totalUnread, 0, "i miei messaggi non contano come non letti")
        b.markRead(ChatStore.everyone)
        XCTAssertEqual(b.totalUnread, 0)
    }

    func testPhotoAudioAndInviteTravelIntact() {
        let air = FakeAir()
        let a = store("a", "Andrea"), b = store("b", "Luca")
        air.add(a); air.add(b)
        air.link(a, b); air.pump()
        let photo = Data((0..<180_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let audio = Data((0..<60_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        a.post(.photo, conv: ChatStore.everyone, media: photo)
        a.post(.audio, conv: ChatStore.everyone, media: audio, duration: 4.5)
        a.post(.invite, conv: ChatStore.everyone, game: .soccer)
        air.pump()
        let t = b.thread(ChatStore.everyone)
        XCTAssertEqual(t.map(\.kind), [.photo, .audio, .invite])
        XCTAssertEqual(t[0].media, photo)
        XCTAssertEqual(t[1].media, audio)
        XCTAssertEqual(t[1].duration, 4.5)
        XCTAssertEqual(t[2].game, .soccer)
        XCTAssertEqual(ChatStore.preview(t[2]), "🎮 Ti invita a giocare a Turbo Calcio")
    }

    func testSavesAndReloads() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("chat-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let a = ChatStore(myId: "a", myName: "Andrea", fileURL: url)
        a.sendText("resta salvato", to: ChatStore.everyone)
        let g = a.createGroup(name: "Gruppo", memberIds: [])
        a.post(.photo, conv: g, media: Data([1, 2, 3]))
        try a.saveNow()
        let raw = try Data(contentsOf: url)
        let saved = try JSONDecoder().decode(ChatStore.Saved.self, from: raw)
        XCTAssertEqual(saved.messages.count, 3)
        let again = ChatStore(myId: "a", myName: "Andrea", fileURL: url)
        XCTAssertEqual(again.thread(ChatStore.everyone).first?.text, "resta salvato")
        XCTAssertEqual(again.conversation(g)?.title, "Gruppo")
        XCTAssertEqual(again.thread(g).last?.media, Data([1, 2, 3]))
        // I numeri continuano da dove erano arrivati
        let next = again.post(.text, conv: ChatStore.everyone, text: "dopo")
        XCTAssertEqual(next.seq, 4)
    }

    func testSavesByItselfAfterAMoment() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("chat-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let a = ChatStore(myId: "a", myName: "Andrea", fileURL: url)
        a.sendText("uno", to: ChatStore.everyone)
        a.sendText("due", to: ChatStore.everyone)
        let deadline = Date().addingTimeInterval(6)
        while !FileManager.default.fileExists(atPath: url.path) && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertEqual(ChatStore(myId: "a", myName: "Andrea", fileURL: url).thread(ChatStore.everyone).count, 2)
        withExtendedLifetime(a) {}
    }

    func testDemoDataIsConsistent() {
        let s = store("me", "Andrea")
        s.loadDemo()
        let ids = s.conversations.map(\.id)
        XCTAssertTrue(ids.contains(ChatStore.demoGroup))
        XCTAssertEqual(s.conversation(ChatStore.demoGroup)?.title, "Volo per Lisbona ✈️")
        XCTAssertNotNil(s.thread(ChatStore.demoGroup).first { $0.kind == .photo }?.media)
        XCTAssertTrue(s.thread(ChatStore.demoGroup).filter { $0.sender == "me" && $0.kind != .group }.allSatisfy(s.isDelivered))
        XCTAssertEqual(s.conversation(ChatStore.demoGroup)?.unread, 3)
    }
}

final class BLEFrameTests: XCTestCase {
    func testSplitAndJoinInAnyOrder() {
        let data = Data((0..<1000).map { UInt8($0 % 251) })
        let parts = BLEFrame.split(data, id: 42, maxChunk: 20)
        XCTAssertEqual(parts.count, 84)   // 12 byte utili per pezzo
        XCTAssertTrue(parts.allSatisfy { $0.count <= 20 })
        let r = BLEReassembler()
        var out: Data?
        for p in parts.reversed() {
            XCTAssertNil(out, "non deve restituire nulla prima dell'ultimo pezzo")
            out = r.add(p, link: "x")
        }
        XCTAssertEqual(out, data)
    }

    func testTwoPacketsInterleavedAndTwoLinks() {
        let one = Data(repeating: 1, count: 300), two = Data(repeating: 2, count: 500)
        let p1 = BLEFrame.split(one, id: 7, maxChunk: 100)
        let p2 = BLEFrame.split(two, id: 8, maxChunk: 100)
        let r = BLEReassembler()
        var got: [Data] = []
        for i in 0..<max(p1.count, p2.count) {
            if i < p1.count, let d = r.add(p1[i], link: "a") { got.append(d) }
            if i < p2.count, let d = r.add(p2[i], link: "a") { got.append(d) }
        }
        XCTAssertEqual(got, [one, two])
        // Stesso id da due telefoni diversi: non si mescolano
        let x = BLEFrame.split(Data(repeating: 9, count: 150), id: 1, maxChunk: 100)
        let y = BLEFrame.split(Data(repeating: 5, count: 150), id: 1, maxChunk: 100)
        XCTAssertNil(r.add(x[0], link: "p"))
        XCTAssertNil(r.add(y[0], link: "q"))
        XCTAssertEqual(r.add(x[1], link: "p"), Data(repeating: 9, count: 150))
        XCTAssertEqual(r.add(y[1], link: "q"), Data(repeating: 5, count: 150))
    }

    func testOneLinkPerPhone() {
        // Andrea e Luca sono collegati due volte (c- e p-), Marco una volta sola, l'ultimo non ha ancora detto ciao
        let tokens = ["c-1": "LUCA", "p-9": "LUCA", "p-5": "MARCO"]
        let plan = BLELink.plan(central: ["c-1"], peripheral: ["p-9", "p-5", "p-7"], tokens: tokens)
        XCTAssertEqual(plan, ["c-1", "p-5", "p-7"])
        XCTAssertEqual(BLELink.plan(central: [], peripheral: [], tokens: [:]), [])
        XCTAssertTrue((BLELink.helloPrefix + Data("ABC".utf8)).starts(with: BLELink.helloPrefix))
    }

    func testSmallAndBrokenChunks() {
        let tiny = Data([1, 2, 3])
        let parts = BLEFrame.split(tiny, id: UInt32.max, maxChunk: 180)
        XCTAssertEqual(parts.count, 1)
        XCTAssertEqual(BLEFrame.parse(parts[0])?.id, UInt32.max)
        XCTAssertEqual(BLEReassembler().add(parts[0], link: "z"), tiny)
        XCTAssertNil(BLEFrame.parse(Data([0, 1, 2])), "troppo corto")
        XCTAssertNil(BLEFrame.parse(Data([0, 0, 0, 1, 0, 5, 0, 2])), "indice oltre il numero di pezzi")
    }
}

// Chat vera tra due telefoni simulati, attraverso Multipeer e Network del simulatore.
final class ChatSyncTests: XCTestCase {
    private func waitUntil(_ timeout: TimeInterval, _ what: String, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertTrue(condition(), "Scaduto il tempo: \(what)")
    }

    private func phone(_ id: String, _ name: String, room: String, _ transports: Set<Mesh.Transport>) -> (Mesh, ChatStore) {
        let store = ChatStore(myId: id, myName: name, fileURL: nil)
        let mesh = Mesh(name: name, room: room, saveKey: nil, transports: transports)
        store.transmit = { [weak mesh] p in mesh?.sendChat(p) }
        mesh.onChat = { [weak store] p in store?.handle(p) }
        mesh.onPeerUp = { [weak store] in store?.broadcastSummary() }
        return (mesh, store)
    }

    func testChatOverNetwork() { chat([.network]) }
    func testChatOverMultipeer() { chat([.multipeer]) }

    private func chat(_ transports: Set<Mesh.Transport>) {
        let room = "chat-\(UUID().uuidString.prefix(6))"
        let (ma, a) = phone("a-\(room)", "Andrea", room: room, transports)
        // Scritto prima che l'altro telefono esista: deve arrivare appena si collega
        a.sendText("scritto quando ero solo", to: ChatStore.everyone)
        let (mb, b) = phone("b-\(room)", "Luca", room: room, transports)
        defer { ma.stop(); mb.stop() }

        waitUntil(60, "i telefoni si collegano") { ma.connected.contains("Luca") && mb.connected.contains("Andrea") }
        waitUntil(15, "il messaggio vecchio arriva") { b.thread(ChatStore.everyone).count == 1 }

        let g = b.createGroup(name: "Fila 14", memberIds: [a.myId])
        let photo = Data((0..<150_000).map { UInt8(truncatingIfNeeded: $0 &* 13) })
        b.post(.photo, conv: g, media: photo)
        b.post(.invite, conv: g, game: .arena)
        waitUntil(20, "gruppo, foto e invito arrivano") { a.thread(g).count == 3 }
        XCTAssertEqual(a.conversation(g)?.title, "Fila 14")
        XCTAssertEqual(a.thread(g).first { $0.kind == .photo }?.media, photo)
        XCTAssertEqual(a.thread(g).last?.game, .arena)

        let reply = a.post(.text, conv: g, text: "arrivo!")
        waitUntil(15, "la risposta arriva e diventa consegnata") { b.thread(g).count == 4 && a.isDelivered(reply) }
    }
}
