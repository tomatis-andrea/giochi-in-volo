import Foundation
import SwiftUI
import UserNotifications

// Modello condiviso dell'app: rete, chat e notifiche.
// Si crea all'avvio del processo (anche quando iOS riapre l'app in background per un
// messaggio Bluetooth), non quando compare una schermata.
final class AppModel: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = AppModel()

    enum Tab: Hashable { case chat, games }

    @Published private(set) var mesh: Mesh?
    @Published private(set) var chat: ChatStore?
    @Published private(set) var call: CallManager?
    @Published var tab: Tab = .chat
    @Published var openChatRequest: String? = nil
    var isActive = true

    let deviceId: String

    override init() {
        let d = UserDefaults.standard
        if let id = d.string(forKey: "giochi.deviceId") {
            deviceId = id
        } else {
            let id = String(UUID().uuidString.prefix(12))
            d.set(id, forKey: "giochi.deviceId")
            deviceId = id
        }
        // Opzioni per gli screenshot automatici (argomenti di avvio, mai usate dagli utenti).
        screenshotMode = d.bool(forKey: "giochi.screenshot") || d.bool(forKey: "giochi.demo")
        demo = d.bool(forKey: "giochi.demo")
        super.init()
        if d.string(forKey: "giochi.tab") == "games" { tab = .games }
        UNUserNotificationCenter.current().delegate = self
        let name = d.string(forKey: "scacchi.name") ?? ""
        if !name.isEmpty { setup(name: name, room: d.string(forKey: "scacchi.room") ?? "volo") }
        if demo, let open = d.string(forKey: "giochi.open") { openChatRequest = open }
    }

    private let screenshotMode: Bool
    private let demo: Bool

    func setup(name: String, room: String) {
        if mesh?.myName == name && mesh?.room == room { return }
        call?.leave()
        mesh?.stop()
        let store = demo ? ChatStore(myId: deviceId, myName: name, fileURL: nil) : ChatStore(myId: deviceId, myName: name)
        let m = screenshotMode ? Mesh(name: name, room: room, transports: [.multipeer, .network]) : Mesh(name: name, room: room)
        if demo {
            store.loadDemo()
            m.showDemoPeers(["Giulia", "Luca", "Marco"])
        }
        store.transmit = { [weak m] p in m?.sendChat(p) }
        m.onChat = { [weak store] p in store?.handle(p) }
        m.onPeerUp = { [weak store] in store?.broadcastSummary() }
        store.onIncoming = { [weak self] msg, conv in self?.notify(msg, conv) }
        let c = CallManager(myId: deviceId, myName: name)
        c.core.transmit = { [weak m] p in m?.sendCall(p) }
        m.onCall = { [weak c] p in c?.core.receive(p) }
        let me = deviceId
        c.canJoin = { [weak store] conv in
            conv == ChatStore.everyone || store?.conversation(conv)?.members[me] != nil
        }
        chat = store
        mesh = m
        call = c
        // Screenshot automatici: -giochi.call <conversazione> [-giochi.callJoined YES] [-giochi.callSheet YES]
        let d = UserDefaults.standard
        if screenshotMode, let conv = d.string(forKey: "giochi.call") {
            c.showDemo(conv: conv, others: [("demo-luca", "Luca"), ("demo-giulia", "Giulia"), ("demo-marco", "Marco")],
                       joined: d.bool(forKey: "giochi.callJoined"), sheet: d.bool(forKey: "giochi.callSheet"))
        }
        if !screenshotMode { requestNotifications() }
    }

    // MARK: - Inviti a giocare dalla chat

    func play(_ kind: GameKind) {
        guard let mesh else { return }
        tab = .games
        if mesh.state.kind != kind {
            if mesh.isStarted && !(mesh.state.kind.isRealtime && mesh.state.moves.count == 2) {
                mesh.pendingInvite = kind      // partita in corso: chiede conferma nella schermata dei giochi
                return
            }
            mesh.selectGame(kind)
        }
        if mesh.mySeat == nil { mesh.join() }
    }

    // MARK: - Notifiche

    private func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func notify(_ m: ChatMessage, _ conv: Conversation?) {
        guard m.kind != .group, let conv else { return }
        if !conv.members.isEmpty && conv.members[deviceId] == nil { return }   // gruppo di cui non faccio parte
        updateBadge()
        if isActive && tab == .chat && chat?.openConversation == conv.id { return }   // la sto già guardando
        let content = UNMutableNotificationContent()
        content.title = conv.isGroup && conv.id != ChatStore.everyone ? "\(m.senderName) · \(conv.title)" : m.senderName
        if conv.id == ChatStore.everyone { content.title = "\(m.senderName) · Tutti" }
        content.body = ChatStore.preview(m)
        content.sound = .default
        content.threadIdentifier = conv.id
        content.userInfo = ["conv": conv.id]
        let req = UNNotificationRequest(identifier: m.id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    func updateBadge() {
        let n = chat?.totalUnread ?? 0
        UNUserNotificationCenter.current().setBadgeCount(n)
    }

    // Banner anche con l'app aperta, se non stai guardando quella chat.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let conv = response.notification.request.content.userInfo["conv"] as? String {
            DispatchQueue.main.async {
                self.tab = .chat
                self.openChatRequest = conv
            }
        }
        completionHandler()
    }
}
