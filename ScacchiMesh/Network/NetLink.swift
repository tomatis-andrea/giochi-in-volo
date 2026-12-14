import Foundation
import Network

// Secondo canale, indipendente da Multipeer: Bonjour + TCP sul Wi-Fi peer-to-peer
// (includePeerToPeer, la stessa tecnologia di AirDrop). Su iOS 26 Multipeer ha un bug noto
// quando il Wi-Fi è acceso ma non collegato a una rete (proprio come in aereo):
// Apple consiglia il Network framework. I due canali lavorano in parallelo.
final class NetLink {
    static let serviceType = "_scacchi-net._tcp"

    struct Wire: Codable {
        var hello: String?   // id di chi scrive
        var name: String?
        var state: GameState?
        var rt: RTPacket?
        var chat: ChatPacket?
        var call: CallPacket?
    }

    private final class Peer {
        let connection: NWConnection
        var id: String?
        var name: String?
        var buffer = Data()
        init(_ c: NWConnection) { connection = c }
    }

    var onState: ((GameState) -> Void)?
    var onRT: ((RTPacket) -> Void)?
    var onChat: ((ChatPacket) -> Void)?
    var onCall: ((CallPacket) -> Void)?
    var onPeersChanged: (([String]) -> Void)?
    private var latest: GameState?   // ultimo stato, letto e scritto solo sulla coda

    private let myId: String
    private let myName: String
    private let room: String
    private let queue = DispatchQueue(label: "scacchi.netlink")
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var peers: [ObjectIdentifier: Peer] = [:]
    private var lastResults: Set<NWBrowser.Result> = []
    private var lastDial: [String: Date] = [:]
    private var timer: DispatchSourceTimer?

    init(myId: String, myName: String, room: String) {
        self.myId = myId
        self.myName = myName
        self.room = room
    }

    private static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.connectionTimeout = 10
        tcp.noDelay = true   // i giochi in tempo reale non devono aspettare
        let p = NWParameters(tls: nil, tcp: tcp)
        p.includePeerToPeer = true
        return p
    }

    // Nome del servizio: "stanza~id" (Bonjour ammette al massimo 63 byte).
    private var serviceName: String { "\(room.prefix(30))~\(myId)" }

    private func parse(_ name: String) -> (room: String, id: String)? {
        guard let i = name.lastIndex(of: "~") else { return nil }
        return (String(name[..<i]), String(name[name.index(after: i)...]))
    }

    func start() {
        queue.async { self.startOnQueue() }
    }

    func stop() {
        queue.async { self.stopOnQueue() }
    }

    func restart() {
        queue.async {
            self.stopOnQueue()
            self.startOnQueue()
        }
    }

    private func startOnQueue() {
        guard listener == nil else { return }
        do {
            let l = try NWListener(using: NetLink.parameters())
            l.service = NWListener.Service(name: serviceName, type: NetLink.serviceType)
            l.newConnectionHandler = { [weak self] c in self?.adopt(c) }
            l.stateUpdateHandler = { [weak self] st in
                if case .failed = st { self?.queue.asyncAfter(deadline: .now() + 2) { self?.restartOnQueue() } }
            }
            l.start(queue: queue)
            listener = l
        } catch {
            queue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.startOnQueue() }
        }

        let b = NWBrowser(for: .bonjour(type: NetLink.serviceType, domain: nil), using: NetLink.parameters())
        b.browseResultsChangedHandler = { [weak self] results, _ in
            self?.lastResults = results
            self?.dialMissing()
        }
        b.stateUpdateHandler = { [weak self] st in
            if case .failed = st { self?.queue.asyncAfter(deadline: .now() + 2) { self?.restartOnQueue() } }
        }
        b.start(queue: queue)
        browser = b

        // Ritenta ogni 3 secondi i collegamenti mancanti.
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 3, repeating: 3)
        t.setEventHandler { [weak self] in self?.dialMissing() }
        t.resume()
        timer = t
    }

    private func stopOnQueue() {
        timer?.cancel(); timer = nil
        listener?.cancel(); listener = nil
        browser?.cancel(); browser = nil
        for p in peers.values { p.connection.cancel() }
        peers = [:]
        lastResults = []
        notifyPeers()
    }

    private func restartOnQueue() {
        stopOnQueue()
        startOnQueue()
    }

    private var connectedIds: Set<String> {
        Set(peers.values.compactMap { $0.connection.state == .ready ? $0.id : nil })
    }

    // Si collega a chi è nella stessa stanza e non è ancora collegato.
    // Chiama solo chi ha l'id più piccolo, per non avere collegamenti doppi.
    private func dialMissing() {
        let busy = Set(peers.values.compactMap { $0.id })
        for r in lastResults {
            guard case let .service(name, _, _, _) = r.endpoint,
                  let info = parse(name), info.room == String(room.prefix(30)),
                  info.id != myId, myId < info.id, !busy.contains(info.id) else { continue }
            if let last = lastDial[info.id], Date().timeIntervalSince(last) < 4 { continue }
            lastDial[info.id] = Date()
            let c = NWConnection(to: r.endpoint, using: NetLink.parameters())
            let peer = adopt(c)
            peer.id = info.id
        }
    }

    @discardableResult
    private func adopt(_ c: NWConnection) -> Peer {
        let peer = Peer(c)
        let key = ObjectIdentifier(c)
        peers[key] = peer
        c.stateUpdateHandler = { [weak self] st in
            guard let self else { return }
            switch st {
            case .ready:
                self.send(Wire(hello: self.myId, name: self.myName, state: self.latest), on: c)
                self.notifyPeers()
            case .failed, .cancelled:
                self.peers[key] = nil
                c.cancel()
                self.notifyPeers()
            case .waiting:
                // Nessun percorso al momento: si chiude e il timer ritenta.
                self.peers[key] = nil
                c.cancel()
                self.notifyPeers()
            default:
                break
            }
        }
        c.start(queue: queue)
        receive(peer, key)
        return peer
    }

    private func receive(_ peer: Peer, _ key: ObjectIdentifier) {
        peer.connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data { peer.buffer.append(data) }
            while let nl = peer.buffer.firstIndex(of: 0x0A) {
                let line = peer.buffer[peer.buffer.startIndex..<nl]
                peer.buffer.removeSubrange(peer.buffer.startIndex...nl)
                guard let w = try? JSONDecoder().decode(Wire.self, from: Data(line)) else { continue }
                if let h = w.hello {
                    peer.id = h
                    peer.name = w.name
                    // Collegamento doppio verso la stessa persona: si tiene il più vecchio.
                    if self.peers.values.contains(where: { $0 !== peer && $0.id == h && $0.connection.state == .ready }) {
                        peer.connection.cancel()
                        return
                    }
                    self.notifyPeers()
                }
                if let s = w.state { self.onState?(s) }
                if let rt = w.rt { self.onRT?(rt) }
                if let c = w.chat { self.onChat?(c) }
                if let c = w.call { self.onCall?(c) }
            }
            if done || error != nil {
                self.peers[key] = nil
                peer.connection.cancel()
                self.notifyPeers()
                return
            }
            self.receive(peer, key)
        }
    }

    private func send(_ w: Wire, on c: NWConnection) {
        guard var data = try? JSONEncoder().encode(w) else { return }
        data.append(0x0A)
        c.send(content: data, completion: .contentProcessed { _ in })
    }

    func broadcast(_ s: GameState) {
        queue.async {
            self.latest = s
            for p in self.peers.values where p.connection.state == .ready {
                self.send(Wire(state: s), on: p.connection)
            }
        }
    }

    func sendChat(_ p: ChatPacket) {
        queue.async {
            for peer in self.peers.values where peer.connection.state == .ready {
                self.send(Wire(chat: p), on: peer.connection)
            }
        }
    }

    /// `skipping`: nomi già raggiunti da Multipeer (per la voce).
    func sendCall(_ p: CallPacket, skipping: Set<String> = []) {
        queue.async {
            for peer in self.peers.values where peer.connection.state == .ready && !skipping.contains(peer.name ?? "") {
                self.send(Wire(call: p), on: peer.connection)
            }
        }
    }

    func sendRT(_ p: RTPacket) {
        queue.async {
            for peer in self.peers.values where peer.connection.state == .ready {
                self.send(Wire(rt: p), on: peer.connection)
            }
        }
    }

    private func notifyPeers() {
        let names = peers.values.compactMap { $0.connection.state == .ready ? $0.name : nil }
        onPeersChanged?(names)
    }
}
