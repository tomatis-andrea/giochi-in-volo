import SwiftUI

// Crea il modello appena parte il processo: quando iOS riapre l'app in background per un
// messaggio Bluetooth, il Bluetooth va ricreato subito (ripristino dello stato).
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = AppModel.shared
        return true
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Orientation.allowed
    }
}

@main
struct ScacchiMeshApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage("scacchi.name") private var name = ""
    @AppStorage("scacchi.room") private var room = "volo"
    @StateObject private var model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if UserDefaults.standard.bool(forKey: "giochi.spike") {
                    RenderSpike()
                } else if name.isEmpty || model.mesh == nil || model.chat == nil {
                    SetupView(name: $name, room: $room)
                } else if let mesh = model.mesh, let chat = model.chat {
                    RootView(model: model, mesh: mesh, chat: chat, onChangeName: { name = "" })
                        .id(name + "|" + room)
                }
            }
            .onChange(of: name) { _, n in if !n.isEmpty { model.setup(name: n, room: room) } }
            .onChange(of: room) { _, r in if !name.isEmpty { model.setup(name: name, room: r) } }
            .onAppear { if !name.isEmpty { model.setup(name: name, room: room) } }
        }
        .onChange(of: scenePhase) { _, phase in
            model.isActive = phase == .active
            if phase == .active { model.mesh?.restart(); model.updateBadge() }
            if phase == .background { try? model.chat?.saveNow() }
        }
    }
}

struct SetupView: View {
    @Binding var name: String
    @Binding var room: String
    @State private var draftName = ""
    @State private var draftRoom = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Il tuo nome", text: $draftName)
                        .textInputAutocapitalization(.words)
                } header: {
                    Text("Come ti chiami?")
                } footer: {
                    Text("Ognuno deve usare un nome diverso.")
                }
                Section {
                    TextField("Stanza", text: $draftRoom)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Nome della stanza")
                } footer: {
                    Text("Usate tutti la stessa parola: così vi collegate solo tra di voi e non con altri passeggeri.")
                }
                Button("Entra") {
                    let r = draftRoom.trimmingCharacters(in: .whitespaces).lowercased()
                    room = r.isEmpty ? "volo" : r
                    name = draftName.trimmingCharacters(in: .whitespaces)
                }
                .disabled(draftName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .navigationTitle("Giochi in volo")
            .onAppear { draftRoom = room }
        }
    }
}
