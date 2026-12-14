import SwiftUI

// Schermata principale: chat e giochi in due schede.

struct RootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var mesh: Mesh
    @ObservedObject var chat: ChatStore
    var onChangeName: () -> Void
    @State private var showMatch = false
    @State private var matchVisible = false
    @State private var tries = 0

    var body: some View {
        // Chiamata: barra verde sopra tutte le schermate (sopra, non sovrapposta: le barre di navigazione
        // restano intere, tasto indietro compreso)
        VStack(spacing: 0) {
            if let call = model.call { CallBar(call: call, chat: chat) }
            tabs
        }
        .overlay(alignment: .top) {
            if let call = model.call { CallOverlay(call: call, chat: chat) }
        }
        .onChange(of: chat.totalUnread) { _, _ in model.updateBadge() }
        // Schermo sempre acceso solo mentre si gioca davvero (partita in tempo reale, o a turni con me
        // seduto): nel menu e in chat si spegne da solo come al solito
        .onAppear { updateIdleTimer() }
        .onChange(of: keepAwake) { _, _ in updateIdleTimer() }
        // Le partite in tempo reale coprono tutto lo schermo, in orizzontale
        .fullScreenCover(isPresented: $showMatch, onDismiss: {
            if mesh.isRealtimeRunning { presentMatch() }
        }) {
            RealtimeMatchView(mesh: mesh, call: model.call)
                .onAppear { matchVisible = true; tries = 0 }
                .onDisappear { matchVisible = false }
        }
        .onAppear { if mesh.isRealtimeRunning { presentMatch() } }
        .onChange(of: mesh.isRealtimeRunning) { _, running in
            if running {
                model.tab = .games
                tries = 0
                presentMatch()
            } else {
                showMatch = false
            }
        }
    }

    private var keepAwake: Bool {
        mesh.isRealtimeRunning || (model.tab == .games && mesh.isStarted && mesh.mySeat != nil)
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = keepAwake
    }

    private var tabs: some View {
        TabView(selection: $model.tab) {
            ChatHomeView(model: model, mesh: mesh, chat: chat, onChangeName: onChangeName)
                .tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right.fill") }
                .badge(chat.totalUnread)
                .tag(AppModel.Tab.chat)
            GameScreen(mesh: mesh, onChangeName: onChangeName)
                .tabItem { Label("Giochi", systemImage: "gamecontroller.fill") }
                .tag(AppModel.Tab.games)
        }
    }

    /// Apre la partita a schermo intero. All'avvio dell'app la finestra può non essere ancora pronta
    /// e iOS scarta la richiesta senza dire niente: se dopo un attimo la partita non si vede, si riprova.
    private func presentMatch() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            guard mesh.isRealtimeRunning, !matchVisible, tries < 6 else { return }
            tries += 1
            if showMatch {
                // Richiesta scartata: si chiude e si riapre
                showMatch = false
                presentMatch()
                return
            }
            showMatch = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { presentMatch() }
        }
    }
}
