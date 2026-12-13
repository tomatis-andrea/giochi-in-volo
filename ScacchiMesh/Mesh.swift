import Foundation
import MultipeerConnectivity
import UIKit

// Stato della partita condiviso tra tutti i telefoni.
// Ogni modifica aumenta `rev`; vince sempre lo stato con `rev` più alto,
// e chi riceve uno stato più nuovo lo ritrasmette (così passa da un telefono all'altro).
struct GameState: Codable, Equatable {
    var gameId: String = UUID().uuidString
    var rev: Int = 0
    var kind: GameKind = .chess
    var players: [String] = []     // in ordine di turno (negli scacchi il primo ha il bianco)
    var moves: [String] = []

    // Spareggio deterministico se due stati hanno lo stesso rev.
    var tieKey: String {
        [gameId, kind.rawValue, players.joined(separator: ","), moves.joined(separator: ",")].joined(separator: "|")
    }

    var snapshot: Snapshot? {
        Snapshot.build(kind: kind, players: players.count, seed: stableSeed(gameId), moves: moves)
    }

    func isNewer(than other: GameState) -> Bool {
        if rev != other.rev { return rev > other.rev }
        return tieKey > other.tieKey
    }
}

// Busta dei messaggi Multipeer: stato della partita oppure pacchetto in tempo reale.
struct Packet: Codable {
    var state: GameState?
    var rt: RTPacket?
    var chat: ChatPacket? = nil
    var room: String? = nil     // serve sul Bluetooth, dove non c'è il filtro per stanza
}

// Scene dei giochi in tempo reale: oggetto separato, così 30 aggiornamenti al secondo
// ridisegnano solo il campo di gioco e non tutta la schermata.
final class RTFeed: ObservableObject {
    @Published private(set) var frame: Data? = nil
    private(set) var lastAt = Date.distantPast
    // Scena precedente: lo schermo disegna il movimento tra le due a 60-120 immagini al secondo,
    // anche se dalla rete ne arrivano 30.
    private(set) var prev: Data? = nil
    private(set) var prevAt = Date.distantPast

    func push(_ data: Data) {
        prev = frame
        prevAt = lastAt
        lastAt = Date()
        frame = data
    }

    func reset() {
        prev = nil
        frame = nil
    }
}

final class Mesh: NSObject, ObservableObject {
    // Massimo 15 caratteri: lettere minuscole, numeri e trattini.
    // Deve coincidere con NSBonjourServices nell'Info.plist.
    static let serviceType = "scacchi-mesh"

    enum Transport { case multipeer, network, ble }

    @Published private(set) var state: GameState
    @Published private(set) var connected: [String] = []
    @Published private(set) var bleLinks = 0
    @Published var pendingInvite: GameKind? = nil   // invito arrivato dalla chat durante un'altra partita
    @Published private(set) var snapshot: Snapshot = .chess(.start())

    let myName: String
    let room: String
    private let myId = String(UUID().uuidString.prefix(8))
    private let transports: Set<Transport>
    private let peerID: MCPeerID
    private let session: MCSession
    private let advertiser: MCNearbyServiceAdvertiser
    private let browser: MCNearbyServiceBrowser
    private let net: NetLink
    private let ble = BLELink()

    // Chat: li collega la schermata principale a ChatStore.
    var onChat: ((ChatPacket) -> Void)?
    var onPeerUp: (() -> Void)?
    private var syncTimer: Timer?
    private let saveKey: String?

    // Stato di Multipeer, toccato solo sul thread principale.
    private var discovered: [MCPeerID: String] = [:]
    private var lastInvite: [MCPeerID: Date] = [:]
    private var mpcNames: [String] = []
    private var netNames: [String] = []
    private var retryTimer: Timer?

    // Tempo reale. Il motore della partita vive qui e non nella schermata: chi ospita può
    // aprire la chat o una notifica senza fermare la partita agli altri.
    let feed = RTFeed()
    let host = RealtimeHost()
    var onInput: ((RTInput) -> Void)?
    private var lastFrameSeq = -1
    private var lastFrameGame = ""

    // saveKey nil = non salva la partita (usato dai test).
    init(name: String, room: String, saveKey: String? = "scacchi.state",
         transports: Set<Transport> = [.multipeer, .network, .ble]) {
        self.saveKey = saveKey
        self.transports = transports
        myName = name
        self.room = room
        peerID = MCPeerID(displayName: String(name.prefix(60)))
        session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        advertiser = MCNearbyServiceAdvertiser(peer: peerID,
                                               discoveryInfo: ["id": myId, "room": room],
                                               serviceType: Mesh.serviceType)
        browser = MCNearbyServiceBrowser(peer: peerID, serviceType: Mesh.serviceType)
        net = NetLink(myId: myId, myName: name, room: room)

        if let saveKey, let data = UserDefaults.standard.data(forKey: saveKey),
           let saved = try? JSONDecoder().decode(GameState.self, from: data),
           let snap = saved.snapshot {
            state = saved
            snapshot = snap
        } else {
            state = GameState()
        }
        super.init()
        session.delegate = self
        advertiser.delegate = self
        browser.delegate = self
        net.onState = { [weak self] s in self?.receive(s) }
        net.onRT = { [weak self] p in self?.receiveRT(p) }
        net.onChat = { [weak self] p in self?.receiveChat(p) }
        ble.onPacket = { [weak self] data in self?.receiveBLE(data) }
        ble.onLinkUp = { [weak self] in
            DispatchQueue.main.async {
                self?.broadcast()
                self?.onPeerUp?()
            }
        }
        ble.onLinksChanged = { [weak self] n in DispatchQueue.main.async { self?.bleLinks = n } }
        net.onPeersChanged = { [weak self] names in
            DispatchQueue.main.async {
                self?.netNames = names
                self?.updateConnected()
            }
        }
        net.broadcast(state)  // stato iniziale per chi si collega
        start()
        updateHost()
    }

    deinit {
        retryTimer?.invalidate()
        syncTimer?.invalidate()
        advertiser.stopAdvertisingPeer()
        browser.stopBrowsingForPeers()
        session.disconnect()
        net.stop()
    }

    func start() {
        if transports.contains(.multipeer) {
            advertiser.startAdvertisingPeer()
            browser.startBrowsingForPeers()
            retryTimer?.invalidate()
            // Su iOS 26 i collegamenti Multipeer senza rete Wi-Fi a volte cadono subito:
            // si ritenta di continuo (chi gioca non deve fare nulla).
            retryTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
                self?.inviteMissing()
            }
        }
        if transports.contains(.network) { net.start() }
        if transports.contains(.ble) { ble.start() }
        syncTimer?.invalidate()
        // Ogni 5 secondi un riassunto della chat: chi è rimasto indietro si mette in pari.
        syncTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, !self.connected.isEmpty || self.bleLinks > 0 else { return }
            self.onPeerUp?()
        }
    }

    func stop() {
        host.stop()
        retryTimer?.invalidate()
        retryTimer = nil
        syncTimer?.invalidate()
        syncTimer = nil
        advertiser.stopAdvertisingPeer()
        browser.stopBrowsingForPeers()
        session.disconnect()
        net.stop()
        ble.stop()
    }

    // Da chiamare quando l'app torna in primo piano: iOS chiude i collegamenti in background.
    func restart() {
        if transports.contains(.multipeer) {
            advertiser.stopAdvertisingPeer()
            browser.stopBrowsingForPeers()
            discovered = [:]
            start()
        }
        if transports.contains(.network) { net.restart() }
        broadcast()
    }

    /// Solo per gli screenshot: finge che questi amici siano collegati.
    func showDemoPeers(_ names: [String]) {
        mpcNames = names
        updateConnected()
    }

    private func updateConnected() {
        let before = Set(connected)
        connected = Array(Set(mpcNames + netNames)).sorted()
        if !Set(connected).subtracting(before).isEmpty { onPeerUp?() }
    }

    // MARK: - Chat e Bluetooth

    func sendChat(_ p: ChatPacket) {
        if transports.contains(.multipeer), !session.connectedPeers.isEmpty,
           let data = try? JSONEncoder().encode(Packet(state: nil, rt: nil, chat: p)) {
            try? session.send(data, toPeers: session.connectedPeers, with: .reliable)
        }
        if transports.contains(.network) { net.sendChat(p) }
        sendBLE(Packet(state: nil, rt: nil, chat: p, room: room))
    }

    // Il Bluetooth è lento: con il Wi-Fi tra telefoni attivo porta solo i pacchetti piccoli;
    // quando il Wi-Fi non c'è (app in background) porta tutto, foto e audio compresi.
    private func sendBLE(_ packet: Packet) {
        guard transports.contains(.ble), bleLinks > 0, let data = try? JSONEncoder().encode(packet) else { return }
        if data.count > 4096 && !connected.isEmpty { return }
        ble.send(data)
    }

    private func receiveBLE(_ data: Data) {
        guard let packet = try? JSONDecoder().decode(Packet.self, from: data), packet.room == room else { return }
        if let s = packet.state { receive(s) }
        if let c = packet.chat { receiveChat(c) }
    }

    private func receiveChat(_ p: ChatPacket) {
        DispatchQueue.main.async { self.onChat?(p) }
    }

    private func inviteMissing() {
        let connectedPeers = Set(session.connectedPeers)
        for (peer, theirId) in discovered where myId < theirId && !connectedPeers.contains(peer) {
            if let last = lastInvite[peer], Date().timeIntervalSince(last) < 6 { continue }
            lastInvite[peer] = Date()
            browser.invitePeer(peer, to: session, withContext: room.data(using: .utf8), timeout: 10)
        }
    }

    // MARK: - Azioni dell'utente

    var mySeat: Int? { state.players.firstIndex(of: myName) }
    var isStarted: Bool { !state.moves.isEmpty }
    var hasEnoughPlayers: Bool { state.players.count >= state.kind.minPlayers }

    var canMove: Bool {
        guard let seat = mySeat, hasEnoughPlayers, let current = snapshot.currentPlayer else { return false }
        return current == seat
    }

    func play(_ move: String) {
        guard canMove else { return }
        var s = state
        s.moves.append(move)
        guard s.snapshot != nil else { return }   // mossa non valida
        commit(s)
    }

    func join() {
        guard mySeat == nil, !isStarted, state.players.count < state.kind.maxPlayers else { return }
        var s = state
        s.players.append(myName)
        commit(s)
    }

    func leave() {
        guard let seat = mySeat, !isStarted else { return }
        var s = state
        s.players.remove(at: seat)
        commit(s)
    }

    // Prende il posto di chi non è più collegato (anche a partita iniziata).
    func takeOver(_ index: Int) {
        guard mySeat == nil, state.players.indices.contains(index) else { return }
        var s = state
        s.players[index] = myName
        commit(s)
    }

    // Toglie dal tavolo chi non c'è più, prima che la partita inizi.
    func removePlayer(_ index: Int) {
        guard !isStarted, state.players.indices.contains(index) else { return }
        var s = state
        s.players.remove(at: index)
        commit(s)
    }

    // rotate: chi era primo diventa ultimo (in due = scambio dei colori).
    func newGame(rotate: Bool) {
        var s = state
        s.gameId = UUID().uuidString
        s.moves = []
        if rotate, s.players.count > 1 { s.players = Array(s.players.dropFirst()) + [s.players[0]] }
        commit(s)
    }

    func selectGame(_ kind: GameKind) {
        guard kind != state.kind else { return }
        var s = state
        s.kind = kind
        s.gameId = UUID().uuidString
        s.moves = []
        s.players = Array(s.players.prefix(kind.maxPlayers))
        commit(s)
    }

    // MARK: - Tempo reale

    var isHost: Bool { mySeat == 0 }
    var isRealtimeRunning: Bool { state.kind.isRealtime && state.moves == ["start"] }

    func startRealtime() {
        guard state.kind.isRealtime, mySeat != nil, hasEnoughPlayers, state.moves.isEmpty else { return }
        var s = state
        s.moves = ["start"]
        commit(s)
    }

    func finishRealtime(_ result: String) {
        guard isHost, isRealtimeRunning else { return }
        var s = state
        s.moves = ["start", "end:" + result]
        commit(s)
    }

    func sendInput(_ input: RTInput) {
        if isHost { onInput?(input); return }
        sendRT(RTPacket(g: state.gameId, s: 0, i: input, f: nil))
    }

    func sendFrame(_ data: Data) {
        let seq = Int(Date().timeIntervalSince1970 * 1000)
        lastFrameGame = state.gameId
        lastFrameSeq = seq
        feed.push(data)
        sendRT(RTPacket(g: state.gameId, s: seq, i: nil, f: data))
    }

    private func sendRT(_ p: RTPacket) {
        if transports.contains(.multipeer), !session.connectedPeers.isEmpty,
           let data = try? JSONEncoder().encode(Packet(state: nil, rt: p)) {
            try? session.send(data, toPeers: session.connectedPeers, with: .unreliable)
        }
        if transports.contains(.network) { net.sendRT(p) }
    }

    private func receiveRT(_ p: RTPacket) {
        DispatchQueue.main.async {
            guard p.g == self.state.gameId else { return }
            if let i = p.i, self.isHost { self.onInput?(i) }
            if let f = p.f {
                if p.g != self.lastFrameGame { self.lastFrameGame = p.g; self.lastFrameSeq = -1 }
                guard p.s > self.lastFrameSeq else { return }   // doppione o scena vecchia
                self.lastFrameSeq = p.s
                self.feed.push(f)
            }
        }
    }

    func undo() {
        guard mySeat != nil, !state.moves.isEmpty, !state.kind.isRealtime else { return }
        var s = state
        s.moves.removeLast()
        commit(s)
    }

    // MARK: - Sincronizzazione

    private func commit(_ newState: GameState) {
        var s = newState
        s.rev = state.rev + 1
        adopt(s)
        broadcast()
    }

    private func adopt(_ s: GameState) {
        guard let snap = s.snapshot else { return }
        if s.gameId != state.gameId { feed.reset() }
        state = s
        snapshot = snap
        if let saveKey, let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: saveKey)
        }
        updateHost()
    }

    private func updateHost() {
        if isHost && isRealtimeRunning { host.start(mesh: self) } else { host.stop() }
    }

    private func broadcast(to peers: [MCPeerID]? = nil) {
        if transports.contains(.network) && peers == nil { net.broadcast(state) }
        if peers == nil { sendBLE(Packet(state: state, rt: nil, room: room)) }
        let targets = peers ?? session.connectedPeers
        guard !targets.isEmpty, let data = try? JSONEncoder().encode(Packet(state: state, rt: nil)) else { return }
        try? session.send(data, toPeers: targets, with: .reliable)
    }

    private func receive(_ data: Data) {
        guard let packet = try? JSONDecoder().decode(Packet.self, from: data) else { return }
        if let s = packet.state { receive(s) }
        if let rt = packet.rt { receiveRT(rt) }
        if let c = packet.chat { receiveChat(c) }
    }

    private func receive(_ incoming: GameState) {
        DispatchQueue.main.async {
            if incoming.isNewer(than: self.state) {
                self.adopt(incoming)
                self.broadcast()
            } else if self.state.isNewer(than: incoming) {
                // L'altro è rimasto indietro (per esempio si è appena ricollegato).
                self.broadcast()
            }
        }
    }

    private func refreshPeers() {
        let names = session.connectedPeers.map { $0.displayName }
        DispatchQueue.main.async {
            self.mpcNames = names
            self.updateConnected()
        }
    }
}

extension Mesh: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        refreshPeers()
        if state == .connected {
            DispatchQueue.main.async { self.broadcast(to: [peerID]) }
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        receive(data)
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension Mesh: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        // Si accettano solo inviti della stessa stanza.
        let theirRoom = context.flatMap { String(data: $0, encoding: .utf8) }
        invitationHandler(theirRoom == room && !session.connectedPeers.contains(peerID), session)
    }
}

extension Mesh: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        guard let info, info["room"] == room, let theirId = info["id"] else { return }
        // Invita solo uno dei due (id più piccolo), per non creare collegamenti doppi.
        DispatchQueue.main.async {
            self.discovered[peerID] = theirId
            self.inviteMissing()
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async { self.discovered[peerID] = nil }
        refreshPeers()
    }
}
