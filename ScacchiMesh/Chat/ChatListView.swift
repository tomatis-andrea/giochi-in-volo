import SwiftUI

// Elenco delle chat (chi è vicino in cima) e foglio per una nuova chat o un gruppo.

struct ChatHomeView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var mesh: Mesh
    @ObservedObject var chat: ChatStore
    var onChangeName: () -> Void

    @State private var path: [String] = []
    @State private var showNew = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    nearbyHeader
                }
                Section {
                    ForEach(chat.conversations) { c in
                        NavigationLink(value: c.id) { ConversationRow(chat: chat, conv: c, call: model.call) }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Chat")
            .navigationDestination(for: String.self) { id in
                ChatThreadView(model: model, mesh: mesh, chat: chat, convId: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Text("Sei \(mesh.myName) · stanza «\(mesh.room)»")
                        Button("Cambia nome o stanza", action: onChangeName)
                    } label: {
                        Image(systemName: "person.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNew = true } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("Nuova chat")
                }
            }
            .sheet(isPresented: $showNew) {
                NewChatSheet(chat: chat, mesh: mesh) { conv in
                    showNew = false
                    path = [conv]
                }
            }
        }
        .onChange(of: model.openChatRequest) { _, req in
            if let req { path = [req]; model.openChatRequest = nil }
        }
        .onAppear {
            if let req = model.openChatRequest { path = [req]; model.openChatRequest = nil }
        }
    }

    private var nearbyHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: mesh.connected.isEmpty && mesh.bleLinks == 0 ? "antenna.radiowaves.left.and.right.slash" : "antenna.radiowaves.left.and.right")
                .foregroundStyle(mesh.connected.isEmpty && mesh.bleLinks == 0 ? Color.orange : Color.green)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                if mesh.connected.isEmpty {
                    Text(mesh.bleLinks > 0 ? "Collegato via Bluetooth" : "Cerco amici vicini…").font(.subheadline.bold())
                } else {
                    Text("Vicino a te: " + mesh.connected.joined(separator: ", ")).font(.subheadline.bold())
                }
                Text("Senza internet. I messaggi passano da un telefono all'altro e arrivano anche con l'app in background.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct ConversationRow: View {
    @ObservedObject var chat: ChatStore
    let conv: Conversation
    var call: CallManager? = nil

    var body: some View {
        HStack(spacing: 12) {
            Avatar(id: chat.avatarKey(conv), name: conv.title, size: 50, group: conv.isGroup)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(conv.title).font(.headline).lineLimit(1)
                    if let call { CallActiveBadge(call: call, convId: conv.id) }
                    Spacer()
                    if let last = conv.last {
                        Text(shortTime(last.date)).font(.caption).foregroundStyle(conv.unread > 0 ? Color.green : .secondary)
                    }
                }
                HStack(spacing: 4) {
                    if let last = conv.last {
                        if last.sender == chat.myId && last.kind != .group {
                            Image(systemName: chat.isDelivered(last) ? "checkmark.circle.fill" : "checkmark")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Text((conv.isGroup && last.kind != .group && last.sender != chat.myId ? "\(last.senderName): " : "") + ChatStore.preview(last))
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Text(conv.id == ChatStore.everyone ? "Scrivi a tutti quelli nella stanza" : "Nessun messaggio")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if conv.unread > 0 {
                        Text("\(conv.unread)")
                            .font(.caption.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill(Color.green))
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Nuova chat o gruppo

struct NewChatSheet: View {
    @ObservedObject var chat: ChatStore
    @ObservedObject var mesh: Mesh
    var onOpen: (String) -> Void

    @State private var groupMode = false
    @State private var selected = Set<String>()
    @State private var groupName = ""
    @Environment(\.dismiss) private var dismiss

    private var others: [(String, String)] {
        chat.people.filter { $0.key != chat.myId }.sorted { $0.value < $1.value }.map { ($0.key, $0.value) }
    }

    var body: some View {
        NavigationStack {
            List {
                if groupMode {
                    Section("Nome del gruppo") {
                        TextField("Per esempio: Volo per Lisbona", text: $groupName)
                    }
                }
                Section {
                    if others.isEmpty {
                        Text("Ancora nessuno: le persone compaiono qui appena il loro telefono si collega al tuo.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(others, id: \.0) { id, name in
                        Button {
                            if groupMode {
                                if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
                            } else {
                                onOpen(chat.directConversation(with: id))
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Avatar(id: id, name: name, size: 40)
                                VStack(alignment: .leading) {
                                    Text(name).foregroundStyle(.primary)
                                    Text(mesh.connected.contains(name) ? "vicino a te" : "fuori portata")
                                        .font(.caption).foregroundStyle(mesh.connected.contains(name) ? Color.green : .secondary)
                                }
                                Spacer()
                                if groupMode {
                                    Image(systemName: selected.contains(id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selected.contains(id) ? Color.accentColor : .secondary)
                                        .font(.title3)
                                }
                            }
                        }
                    }
                } header: {
                    Text(groupMode ? "Scegli chi aggiungere" : "Persone")
                }
                if !groupMode {
                    Section {
                        Button { groupMode = true } label: { Label("Nuovo gruppo", systemImage: "person.3.fill") }
                    }
                }
            }
            .navigationTitle(groupMode ? "Nuovo gruppo" : "Nuova chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                if groupMode {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Crea") { onOpen(chat.createGroup(name: groupName, memberIds: Array(selected))) }
                            .disabled(selected.isEmpty)
                    }
                }
            }
        }
    }
}
