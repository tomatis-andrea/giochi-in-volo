import Foundation

// Chat senza internet, stile WhatsApp, sopra la rete tra telefoni.
// Ogni telefono numera i propri messaggi (1, 2, 3…). Quando due telefoni si incontrano
// si scambiano un "riassunto" (per ogni mittente: fin dove sono arrivato) e ognuno manda
// all'altro quello che gli manca. Così i messaggi passano anche da un telefono all'altro
// (A → B → C) e arrivano a chi era lontano appena torna vicino a qualcuno.

struct ChatMessage: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case text, photo, audio, invite, group }

    var sender: String          // id del telefono di chi scrive
    var senderName: String
    var seq: Int                // numero progressivo del mittente
    var conv: String            // conversazione ("all" = tutti nella stanza)
    var date: Date
    var kind: Kind
    var text: String? = nil
    var media: Data? = nil      // foto (JPEG) o audio (AAC)
    var duration: Double? = nil // durata dell'audio
    var game: GameKind? = nil   // invito a giocare
    var groupName: String? = nil
    var members: [String: String]? = nil   // gruppo: id del telefono → nome

    var id: String { "\(sender)#\(seq)" }
}

struct ChatPacket: Codable {
    var from: String            // id del telefono che manda il pacchetto
    var name: String
    var summary: [String: Int]? = nil
    var messages: [ChatMessage]? = nil
}

struct Conversation: Identifiable, Equatable {
    let id: String
    var title: String
    var members: [String: String]   // vuoto = tutti
    var isGroup: Bool
    var last: ChatMessage?
    var unread: Int
}

final class ChatStore: ObservableObject {
    static let everyone = "all"

    @Published private(set) var messages: [String: ChatMessage] = [:]   // per id
    @Published private(set) var people: [String: String] = [:]          // id del telefono → nome
    @Published private(set) var peerSummaries: [String: [String: Int]] = [:]
    @Published var lastRead: [String: Date] = [:]
    @Published var openConversation: String? = nil

    let myId: String
    private(set) var myName: String
    private let fileURL: URL?
    private var saveWork: DispatchWorkItem?

    /// Manda un pacchetto a tutti i telefoni collegati (lo imposta Mesh).
    var transmit: ((ChatPacket) -> Void)?
    /// Chiamato per ogni messaggio nuovo ricevuto da altri (per le notifiche).
    var onIncoming: ((ChatMessage, Conversation?) -> Void)?

    init(myId: String, myName: String, fileURL: URL? = ChatStore.defaultURL()) {
        self.myId = myId
        self.myName = myName
        self.fileURL = fileURL
        load()
        people[myId] = myName
    }

    static func defaultURL() -> URL? {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let dir else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("chat.json")
    }

    // MARK: - Riassunti e sincronizzazione

    /// Per ogni mittente, il numero più alto fino al quale ho tutti i messaggi senza buchi.
    func summary() -> [String: Int] {
        var bySender: [String: Set<Int>] = [:]
        for m in messages.values { bySender[m.sender, default: []].insert(m.seq) }
        var out: [String: Int] = [:]
        for (s, seqs) in bySender {
            var n = 0
            while seqs.contains(n + 1) { n += 1 }
            out[s] = n
        }
        return out
    }

    /// I messaggi che ho e che l'altro (secondo il suo riassunto) non ha.
    func missing(for theirs: [String: Int]) -> [ChatMessage] {
        messages.values
            .filter { $0.seq > (theirs[$0.sender] ?? 0) }
            .sorted { ($0.sender, $0.seq) < ($1.sender, $1.seq) }
    }

    func broadcastSummary() {
        transmit?(ChatPacket(from: myId, name: myName, summary: summary()))
    }

    func handle(_ p: ChatPacket) {
        if p.from == myId { return }
        if people[p.from] != p.name { people[p.from] = p.name }
        var gotNew = false
        if let incoming = p.messages {
            for m in incoming where messages[m.id] == nil {
                messages[m.id] = m
                if m.sender != myId { people[m.sender] = m.senderName }
                gotNew = true
                if m.sender != myId { onIncoming?(m, conversation(m.conv)) }
            }
        }
        var behind = false
        if let s = p.summary {
            peerSummaries[p.from] = s
            let lack = missing(for: s)
            if !lack.isEmpty { send(lack) }
            // L'altro ha messaggi che io non ho: gli mando il mio riassunto così me li manda.
            let mine = summary()
            behind = s.contains { $0.value > (mine[$0.key] ?? 0) }
        }
        if gotNew { scheduleSave() }
        if gotNew || behind {
            broadcastSummary()   // così chi è collegato a me prende subito le novità (inoltro)
        }
    }

    // Lo stesso messaggio non riparte entro pochi secondi: con due canali attivi (Multipeer e
    // Wi-Fi) le richieste arrivano doppie, e una foto mandata due volte occupa la rete per niente.
    private var recentlySent: [String: Date] = [:]
    static let resendAfter: TimeInterval = 6

    // I messaggi con foto o audio partono uno per pacchetto, gli altri a gruppi.
    private func send(_ all: [ChatMessage]) {
        let now = Date()
        recentlySent = recentlySent.filter { now.timeIntervalSince($0.value) < ChatStore.resendAfter }
        let list = all.filter { recentlySent[$0.id] == nil }
        for m in list { recentlySent[m.id] = now }
        var batch: [ChatMessage] = []
        for m in list {
            if m.media != nil {
                transmit?(ChatPacket(from: myId, name: myName, messages: [m]))
            } else {
                batch.append(m)
                if batch.count == 40 {
                    transmit?(ChatPacket(from: myId, name: myName, messages: batch))
                    batch = []
                }
            }
        }
        if !batch.isEmpty { transmit?(ChatPacket(from: myId, name: myName, messages: batch)) }
    }

    // MARK: - Scrivere

    private var nextSeq: Int {
        (messages.values.filter { $0.sender == myId }.map(\.seq).max() ?? 0) + 1
    }

    @discardableResult
    func post(_ kind: ChatMessage.Kind, conv: String, text: String? = nil, media: Data? = nil,
              duration: Double? = nil, game: GameKind? = nil,
              groupName: String? = nil, members: [String: String]? = nil) -> ChatMessage {
        let m = ChatMessage(sender: myId, senderName: myName, seq: nextSeq, conv: conv, date: Date(), kind: kind,
                            text: text, media: media, duration: duration, game: game, groupName: groupName, members: members)
        messages[m.id] = m
        lastRead[conv] = m.date
        scheduleSave()
        transmit?(ChatPacket(from: myId, name: myName, summary: summary(), messages: [m]))
        return m
    }

    func sendText(_ text: String, to conv: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        post(.text, conv: conv, text: t)
    }

    @discardableResult
    func createGroup(name: String, memberIds: [String]) -> String {
        let conv = UUID().uuidString
        var members: [String: String] = [myId: myName]
        for id in memberIds { members[id] = people[id] ?? "?" }
        let title = name.trimmingCharacters(in: .whitespaces)
        post(.group, conv: conv, text: "\(myName) ha creato il gruppo", groupName: title.isEmpty ? nil : title, members: members)
        return conv
    }

    /// Chat a due: una per coppia di persone (stesso id da entrambe le parti).
    func directConversation(with other: String) -> String {
        let id = "dm:" + [myId, other].sorted().joined(separator: "+")
        if messages.values.contains(where: { $0.conv == id && $0.kind == .group }) { return id }
        post(.group, conv: id, text: "Chat iniziata", members: [myId: myName, other: people[other] ?? "?"])
        return id
    }

    func addMembers(_ ids: [String], to conv: String) {
        guard let c = conversation(conv), c.isGroup else { return }
        var members = c.members
        for id in ids { members[id] = people[id] ?? "?" }
        let names = ids.compactMap { people[$0] }.joined(separator: ", ")
        post(.group, conv: conv, text: "\(myName) ha aggiunto \(names)", groupName: c.title, members: members)
    }

    func rename(_ conv: String, to name: String) {
        guard let c = conversation(conv), c.isGroup else { return }
        post(.group, conv: conv, text: "\(myName) ha chiamato il gruppo «\(name)»", groupName: name, members: c.members)
    }

    // MARK: - Conversazioni

    func thread(_ conv: String) -> [ChatMessage] {
        messages.values.filter { $0.conv == conv }.sorted { ($0.date, $0.sender, $0.seq) < ($1.date, $1.sender, $1.seq) }
    }

    func conversation(_ id: String) -> Conversation? {
        if id == ChatStore.everyone {
            let t = thread(id)
            return Conversation(id: id, title: "Tutti", members: [:], isGroup: true, last: t.last, unread: unread(id, t))
        }
        let t = thread(id)
        guard let setup = t.last(where: { $0.kind == .group }), let members = setup.members else { return nil }
        let isDirect = id.hasPrefix("dm:")
        let title: String
        if isDirect {
            let other = members.first { $0.key != myId }
            title = other.map { people[$0.key] ?? $0.value } ?? "Chat"
        } else {
            title = setup.groupName ?? members.filter { $0.key != myId }.map { people[$0.key] ?? $0.value }.sorted().joined(separator: ", ")
        }
        return Conversation(id: id, title: title, members: members, isGroup: !isDirect, last: t.last, unread: unread(id, t))
    }

    private func unread(_ conv: String, _ t: [ChatMessage]) -> Int {
        let since = lastRead[conv] ?? .distantPast
        return t.filter { $0.sender != myId && $0.date > since && $0.kind != .group }.count
    }

    /// Le conversazioni di cui faccio parte, la più recente in alto ("Tutti" sempre presente).
    var conversations: [Conversation] {
        let ids = Set(messages.values.map(\.conv)).union([ChatStore.everyone])
        return ids.compactMap { conversation($0) }
            .filter { $0.id == ChatStore.everyone || $0.members[myId] != nil }
            .sorted { ($0.last?.date ?? .distantPast) > ($1.last?.date ?? .distantPast) }
    }

    var totalUnread: Int { conversations.reduce(0) { $0 + $1.unread } }

    func markRead(_ conv: String) {
        lastRead[conv] = Date()
        scheduleSave()
    }

    /// ✓✓ quando almeno un altro membro ha ricevuto il messaggio.
    func isDelivered(_ m: ChatMessage) -> Bool {
        guard m.sender == myId else { return true }
        let members = conversation(m.conv)?.members ?? [:]
        return peerSummaries.contains { peer, s in
            (members.isEmpty || members[peer] != nil) && (s[myId] ?? 0) >= m.seq
        }
    }

    /// Inserisce messaggi già pronti (dati di prova per gli screenshot e per i test).
    func seed(_ list: [ChatMessage], people more: [String: String] = [:],
              summaries: [String: [String: Int]] = [:], lastRead read: [String: Date] = [:]) {
        for m in list { messages[m.id] = m }
        for (k, v) in more { people[k] = v }
        for (k, v) in summaries { peerSummaries[k] = v }
        for (k, v) in read { lastRead[k] = v }
    }

    // MARK: - Salvataggio

    struct Saved: Codable {
        var messages: [ChatMessage]
        var people: [String: String]
        var lastRead: [String: Date]
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        do {
            let saved = try JSONDecoder().decode(Saved.self, from: data)
            messages = Dictionary(saved.messages.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            people = saved.people
            lastRead = saved.lastRead
        } catch {
            print("Chat: file non leggibile:", error)
        }
    }

    private var snapshot: Saved { Saved(messages: Array(messages.values), people: people, lastRead: lastRead) }

    private static let saveQueue = DispatchQueue(label: "giochi.chat.save", qos: .utility)

    /// Salva dopo mezzo secondo di calma (tanti messaggi di fila = un solo salvataggio).
    func scheduleSave() {
        guard let fileURL else { return }
        saveWork?.cancel()
        let data = snapshot
        let work = DispatchWorkItem { try? ChatStore.write(data, to: fileURL) }
        saveWork = work
        ChatStore.saveQueue.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// Salva subito (quando l'app va in background: iOS potrebbe chiuderla).
    func saveNow() throws {
        saveWork?.cancel()
        saveWork = nil
        guard let fileURL else { return }
        try ChatStore.write(snapshot, to: fileURL)
    }

    static func write(_ saved: Saved, to url: URL) throws {
        let data = try JSONEncoder().encode(saved)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

// MARK: - Come si mostrano le conversazioni

extension ChatStore {
    /// Colore dell'avatar: per le chat a due quello dell'altra persona, per i gruppi quello del gruppo.
    func avatarKey(_ c: Conversation) -> String {
        if c.isGroup { return c.id }
        return c.members.keys.first { $0 != myId } ?? c.id
    }

    /// Riga di anteprima nell'elenco delle chat e nelle notifiche.
    static func preview(_ m: ChatMessage) -> String {
        switch m.kind {
        case .text: return m.text ?? ""
        case .photo: return "📷 Foto"
        case .audio: return "🎤 Messaggio vocale" + (m.duration.map { " (\(clockText($0)))" } ?? "")
        case .invite: return "🎮 Ti invita a giocare a \(m.game?.title ?? "un gioco")"
        case .group: return m.text ?? ""
        }
    }
}
