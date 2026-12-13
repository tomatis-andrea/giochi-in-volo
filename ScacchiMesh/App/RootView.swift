import SwiftUI

// Schermata principale: chat e giochi in due schede.

struct RootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var mesh: Mesh
    @ObservedObject var chat: ChatStore
    var onChangeName: () -> Void

    var body: some View {
        TabView(selection: $model.tab) {
            ChatHomeView(model: model, mesh: mesh, chat: chat, onChangeName: onChangeName)
                .tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right.fill") }
                .badge(chat.totalUnread)
                .tag(AppModel.Tab.chat)
            GameScreen(mesh: mesh, onChangeName: onChangeName)
                .tabItem { Label("Giochi", systemImage: "gamecontroller.fill") }
                .tag(AppModel.Tab.games)
        }
        .onChange(of: chat.totalUnread) { _, _ in model.updateBadge() }
    }
}
