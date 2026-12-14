import Foundation

// Cuore della chiamata, senza audio né schermate (così si prova con i test): entrare e uscire,
// voce del microfono tagliata in pacchetti (solo quando si parla), «ci sono» ogni secondo,
// pacchetti degli altri smistati tra elenco dei presenti e mixer.
// Lo chiamano tre thread (microfono, rete, principale): lo stato è sotto lucchetto.
final class CallCore {
    let myId: String
    private(set) var myName: String
    let mixer = VoiceMixer()

    /// Manda un pacchetto a tutti i telefoni collegati.
    var transmit: ((CallPacket) -> Void)?
    /// Posso sentire le chiamate di questa conversazione? (ne faccio parte)
    var canJoin: (String) -> Bool = { _ in true }
    /// Qualcuno ha cominciato una chiamata, è entrato o è uscito (chiamato dal thread di chi riceve).
    var onEvent: ((CallRoster.Event) -> Void)?

    private let lock = NSLock()
    private var _conv: String?
    private var _muted = false
    private var roster = CallRoster()
    private var seq = 0
    private var pending: [Float] = []
    private var lastLoud = Date.distantPast
    private var myLevel: Float = 0

    init(myId: String, myName: String) {
        self.myId = myId
        self.myName = myName
    }

    var conv: String? { locked { _conv } }
    var muted: Bool {
        get { locked { _muted } }
        set { locked { _muted = newValue } }
    }

    func join(_ conv: String, now: Date = Date()) {
        if let old = self.conv, old != conv { leave(now: now) }
        locked {
            _conv = conv
            seq = 0
            pending = []
            lastLoud = .distantPast
        }
        mixer.reset()
        heartbeat(now: now)
    }

    func leave(now: Date = Date()) {
        guard let c = conv else { return }
        let p = CallPacket(from: myId, name: myName, conv: c, left: true)
        locked {
            _conv = nil
            pending = []
            roster.receive(p, now: now)
        }
        mixer.reset()
        transmit?(p)
    }

    /// Ogni secondo: «ci sono» agli altri e pulizia di chi non si sente più.
    func heartbeat(now: Date = Date()) {
        let gone: [(conv: String, name: String)] = locked { roster.expire(now: now) }
        for g in gone { onEvent?(.left(conv: g.conv, name: g.name)) }
        guard let c = conv else { return }
        let p = CallPacket(from: myId, name: myName, conv: c, seq: locked { seq }, muted: muted)
        locked { roster.receive(p, now: now) }
        transmit?(p)
    }

    /// Voce dal microfono (16 kHz mono). Parte a pezzi di 40 ms, solo se si sta parlando.
    func capture(_ samples: [Float], now: Date = Date()) {
        var out: [CallPacket] = []
        locked {
            guard let c = _conv else { return }
            pending.append(contentsOf: samples)
            while pending.count >= VoiceC.packetSamples {
                let chunk = Array(pending.prefix(VoiceC.packetSamples))
                pending.removeFirst(VoiceC.packetSamples)
                let level = VoiceCodec.level(chunk)
                myLevel = level
                if _muted { continue }
                if level >= VoiceC.silence { lastLoud = now }
                guard now.timeIntervalSince(lastLoud) <= VoiceC.hangover else { continue }
                seq += 1
                let p = CallPacket(from: myId, name: myName, conv: c, seq: seq, muted: false, level: level,
                                   audio: VoiceCodec.encode(chunk))
                roster.receive(p, now: now)
                out.append(p)
            }
        }
        for p in out { transmit?(p) }
    }

    func receive(_ p: CallPacket, now: Date = Date()) {
        guard p.from != myId, p.left || canJoin(p.conv) else { return }
        let (event, mine): (CallRoster.Event?, Bool) = locked { (roster.receive(p, now: now), p.conv == _conv) }
        if mine {
            if p.left {
                mixer.forget(p.from)
            } else if let audio = p.audio {
                mixer.push(from: p.from, seq: p.seq, samples: VoiceCodec.decode(audio), now: now)
            }
        }
        if let event { onEvent?(event) }
    }

    func participants(_ conv: String) -> [CallParticipant] { locked { roster.participants(conv) } }
    var activeConversations: Set<String> { locked { roster.activeConversations } }
    var microphoneLevel: Float { locked { myLevel } }

    /// Chi sta parlando adesso nella mia chiamata (per gli anelli verdi): gli altri dall'ultimo pezzo di
    /// voce arrivato, io dal volume del microfono (solo se è acceso).
    func speaking(now: Date = Date()) -> Set<String> {
        locked {
            guard let c = _conv else { return [] }
            var ids = Set(roster.participants(c).filter { $0.id != myId && $0.isSpeaking(now) }.map(\.id))
            if !_muted && myLevel >= VoiceC.silence && now.timeIntervalSince(lastLoud) < 0.45 { ids.insert(myId) }
            return ids
        }
    }

    @discardableResult
    private func locked<T>(_ f: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return f()
    }
}
