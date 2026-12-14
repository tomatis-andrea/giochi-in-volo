import Foundation

// Chiamate di gruppo senza internet. Chi è in chiamata manda ogni secondo un «ci sono» e, quando parla,
// la voce ogni 40 ms. Non c'è nessuno che fa da centralino: ogni telefono sa chi è in chiamata da
// questi pacchetti e smette di contare chi tace per più di 4 secondi (uscito o lontano).

struct CallPacket: Codable, Equatable {
    var from: String            // id del telefono (lo stesso della chat)
    var name: String
    var conv: String            // conversazione della chiamata
    var seq: Int = 0            // numero progressivo dei pacchetti di voce
    var muted: Bool = false
    var level: Float = 0        // volume della voce, per l'anello di chi parla
    var audio: Data? = nil      // voce μ-law (vedi VoiceCodec)
    var left: Bool = false      // «esco dalla chiamata»
}

struct CallParticipant: Equatable, Identifiable {
    let id: String
    var name: String
    var muted: Bool
    var level: Float
    var lastSeen: Date
    var lastVoice: Date
    var joined: Date

    func isSpeaking(_ now: Date) -> Bool { !muted && now.timeIntervalSince(lastVoice) < 0.45 }
}

struct CallRoster {
    static let timeout: TimeInterval = 4

    private(set) var calls: [String: [String: CallParticipant]] = [:]

    enum Event: Equatable {
        case started(conv: String, by: String)   // prima persona in una chiamata che non c'era
        case joined(conv: String, name: String)
        case left(conv: String, name: String)
    }

    /// Aggiorna l'elenco con un pacchetto; dice se è cominciata una chiamata o se qualcuno è entrato.
    @discardableResult
    mutating func receive(_ p: CallPacket, now: Date = Date()) -> Event? {
        var people = calls[p.conv] ?? [:]
        if p.left {
            guard let gone = people.removeValue(forKey: p.from) else { return nil }
            calls[p.conv] = people.isEmpty ? nil : people
            return .left(conv: p.conv, name: gone.name)
        }
        // Chi entra in una chiamata esce dalle altre
        for (conv, var others) in calls where conv != p.conv && others[p.from] != nil {
            others[p.from] = nil
            calls[conv] = others.isEmpty ? nil : others
        }
        let wasEmpty = people.isEmpty
        let isNew = people[p.from] == nil
        var who = people[p.from] ?? CallParticipant(id: p.from, name: p.name, muted: p.muted, level: 0,
                                                    lastSeen: now, lastVoice: .distantPast, joined: now)
        who.name = p.name
        who.muted = p.muted
        who.lastSeen = now
        if p.audio != nil {
            who.level = p.level
            if p.level >= VoiceC.silence { who.lastVoice = now }
        }
        people[p.from] = who
        calls[p.conv] = people
        if wasEmpty { return .started(conv: p.conv, by: p.name) }
        return isNew ? .joined(conv: p.conv, name: p.name) : nil
    }

    /// Toglie chi non si fa sentire da troppo; restituisce chi è uscito così.
    @discardableResult
    mutating func expire(now: Date = Date()) -> [(conv: String, name: String)] {
        var gone: [(String, String)] = []
        for (conv, people) in calls {
            let keep = people.filter { now.timeIntervalSince($0.value.lastSeen) < CallRoster.timeout }
            for p in people.values where keep[p.id] == nil { gone.append((conv, p.name)) }
            calls[conv] = keep.isEmpty ? nil : keep
        }
        return gone
    }

    /// Chi è in chiamata in una conversazione, in ordine di arrivo.
    func participants(_ conv: String) -> [CallParticipant] {
        (calls[conv] ?? [:]).values.sorted { ($0.joined, $0.name) < ($1.joined, $1.name) }
    }

    var activeConversations: Set<String> { Set(calls.keys) }

    mutating func clear() { calls = [:] }
}
