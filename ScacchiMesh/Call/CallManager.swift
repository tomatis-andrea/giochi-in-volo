import AVFoundation
import SwiftUI

// La chiamata vista dalle schermate: in quale conversazione sono, chi c'è, chi parla, microfono e
// vivavoce, e l'avviso quando qualcuno comincia una chiamata in una mia conversazione.
// Una sola chiamata alla volta; resta aperta mentre si gioca o si cambia scheda.
final class CallManager: ObservableObject {
    struct Incoming: Equatable {
        let conv: String
        let by: String
    }

    @Published private(set) var conv: String?
    @Published private(set) var people: [CallParticipant] = []
    @Published private(set) var active: Set<String> = []
    /// Nomi di chi è in chiamata, per conversazione (per l'avviso «Chiamata in corso»)
    @Published private(set) var activeNames: [String: [String]] = [:]
    @Published private(set) var muted = false
    /// Dove si sente e da dove si parla: scelte possibili e quella in uso
    @Published private(set) var routes: [AudioRoute] = []
    @Published private(set) var route: AudioRoute?
    @Published var incoming: Incoming?
    @Published var micDenied = false
    /// Foglio con tutti i presenti (aperto toccando la barra verde)
    @Published var sheetOpen = false
    @Published private(set) var failed = false
    /// Chi parla adesso (cambia solo quando qualcuno comincia o smette: niente ridisegni inutili)
    @Published private(set) var speaking: Set<String> = []

    /// C'è una chiamata aperta su questo telefono (lo guardano suoni dei giochi e vocali).
    private(set) static var busy = false

    let core: CallCore
    /// Faccio parte di questa conversazione? (dalla chat, sul thread principale)
    var canJoin: (String) -> Bool = { _ in true }
    private var engine: VoiceEngine?
    private var timer: Timer?
    private var ticks = 0

    init(myId: String, myName: String) {
        core = CallCore(myId: myId, myName: myName)
        core.onEvent = { [weak self] e in DispatchQueue.main.async { self?.handle(e) } }
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.05   // iOS può accorpare i risvegli con quelli di altri timer
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    deinit { timer?.invalidate() }

    func isInCall(_ conv: String) -> Bool { self.conv == conv }
    /// Ultimo stato letto dal cuore della chiamata (va bene per mostrarlo, non per decidere)
    func participants(_ conv: String) -> [CallParticipant] { core.participants(conv) }

    /// Entra nella chiamata di una conversazione (la comincia, se non c'è). Chiede il microfono la prima volta.
    func join(_ conv: String) {
        guard self.conv != conv else { return }
        AVAudioApplication.requestRecordPermission { ok in
            DispatchQueue.main.async {
                guard ok else { self.micDenied = true; return }
                self.start(conv)
            }
        }
    }

    private func start(_ conv: String) {
        stopAudio()
        AudioPlayer.shared.stop()
        let e = engine ?? VoiceEngine(mixer: core.mixer)
        e.onCapture = { [weak self] samples in self?.core.capture(samples) }
        e.onStopped = { [weak self] in self?.leave() }
        e.onRouteChange = { [weak self] in self?.refreshRoutes() }
        engine = e
        core.join(conv)
        self.conv = conv
        Self.busy = true
        incoming = nil
        failed = false
        muted = false
        core.muted = false
        do {
            try e.start()
            Haptics.success()
        } catch {
            // Senza audio (microfono occupato, simulatore): si resta in chiamata ma non si parla
            failed = true
        }
        Sound.shared.audioSessionChanged()
        refreshRoutes()
        refresh()
    }

    func leave() {
        guard conv != nil else { return }
        core.leave()
        stopAudio()
        conv = nil
        Self.busy = false
        Sound.shared.audioSessionChanged()
        refresh()
    }

    func toggleMute() {
        muted.toggle()
        core.muted = muted
        core.heartbeat()
        Haptics.tap()
        refresh()
    }

    func selectRoute(_ r: AudioRoute) {
        if let engine, engine.running {
            engine.select(r)
        } else {
            route = r   // prova senza audio (screenshot)
        }
        Haptics.tap()
    }

    private func refreshRoutes() {
        guard let engine, engine.running else { return }
        let list = engine.routes, now = engine.currentRoute
        if list != routes { routes = list }
        if now != route {
            // Cuffie appena collegate o staccate: un tocco leggero per dire che l'audio si è spostato
            if route != nil, now?.isExternal != route?.isExternal { Haptics.tap() }
            route = now
        }
    }

    private func stopAudio() {
        engine?.stop()
        core.mixer.reset()
    }

    private func tick() {
        ticks += 1
        // Senza chiamata basta un controllo al secondo; in chiamata 5, per gli anelli di chi parla
        guard conv != nil || ticks % 5 == 0 else { return }
        feedDemo()
        if ticks % 5 == 0 { core.heartbeat() }
        refresh()
    }

    // MARK: - Prova per gli screenshot automatici

    private var demo: (conv: String, others: [(id: String, name: String)])?

    /// Chiamata finta, senza audio: gli altri «ci sono» e il primo parla. Solo per gli screenshot.
    func showDemo(conv: String, others: [(id: String, name: String)], joined: Bool, sheet: Bool = false) {
        demo = (conv, others)
        routes = [AudioRoute(id: "demo-airpods", name: "AirPods Pro di Andrea", kind: .bluetooth),
                  AudioRoute(id: AudioRoutes.receiverId, name: "iPhone", kind: .receiver),
                  AudioRoute(id: AudioRoutes.speakerId, name: "Vivavoce", kind: .speaker)]
        route = routes.first
        feedDemo()
        if joined {
            core.join(conv)
            self.conv = conv
            incoming = nil
            // All'avvio la finestra non è ancora pronta per un foglio: si apre poco dopo
            if sheet { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.sheetOpen = true } }
        }
        refresh()
    }

    private func feedDemo() {
        guard let demo else { return }
        for (i, p) in demo.others.enumerated() {
            // Luca e Giulia si alternano ogni 2 secondi, per vedere gli anelli che si accendono e si spengono
            let talking = (ticks / 10) % 2 == i
            let voice = talking ? VoiceCodec.encode([Float](repeating: 0.05, count: VoiceC.packetSamples)) : nil
            core.receive(CallPacket(from: p.id, name: p.name, conv: demo.conv, seq: ticks, muted: i == 2,
                                    level: voice == nil ? 0 : 0.2, audio: voice))
        }
    }

    private func refresh() {
        let a = core.activeConversations.filter(canJoin)
        if a != active { active = a }
        var names: [String: [String]] = [:]
        for c in a { names[c] = core.participants(c).map(\.name) }
        if names != activeNames { activeNames = names }
        // L'elenco cambia a ogni pacchetto (ora dell'ultimo «ci sono»): si pubblica solo se cambia
        // qualcosa che si vede, cioè chi c'è, il nome o il microfono spento
        let list = conv.map { core.participants($0) } ?? []
        let visible = list.count != people.count
            || zip(list, people).contains { $0.id != $1.id || $0.name != $1.name || $0.muted != $1.muted }
        if visible { people = list }
        let talking = core.speaking()
        if talking != speaking { speaking = talking }
        if let inc = incoming, !a.contains(inc.conv) { incoming = nil }
    }

    private func handle(_ e: CallRoster.Event) {
        switch e {
        case .started(let c, let by):
            guard conv == nil, canJoin(c) else { break }
            incoming = Incoming(conv: c, by: by)
            Haptics.warning()
        case .joined:
            if conv != nil { Haptics.tap() }
        case .left:
            break
        }
        refresh()
    }

    /// Anello di chi parla: per me il volume del microfono, per gli altri l'ultimo pacchetto di voce.
    func isSpeaking(_ p: CallParticipant) -> Bool { speaking.contains(p.id) }
}
