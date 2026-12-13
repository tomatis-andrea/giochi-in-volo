import SwiftUI

// Informazioni sulla conversazione: membri, nome del gruppo, persone da aggiungere.

struct ConversationInfo: View {
    @ObservedObject var chat: ChatStore
    @ObservedObject var mesh: Mesh
    let convId: String
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var adding = Set<String>()

    var body: some View {
        let conv = chat.conversation(convId)
        NavigationStack {
            List {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            Avatar(id: conv.map { chat.avatarKey($0) } ?? convId, name: conv?.title ?? "", size: 80, group: conv?.isGroup ?? true)
                            Text(conv?.title ?? "").font(.title2.bold())
                        }
                        Spacer()
                    }
                }
                .listRowBackground(Color.clear)
                if let conv, conv.isGroup, conv.id != ChatStore.everyone {
                    Section("Nome del gruppo") {
                        HStack {
                            TextField(conv.title, text: $newName)
                            Button("Salva") { chat.rename(convId, to: newName); newName = "" }
                                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }
                Section("Partecipanti") {
                    if conv?.id == ChatStore.everyone {
                        Text("Tutti i telefoni nella stanza «\(mesh.room)».").foregroundStyle(.secondary)
                    }
                    ForEach((conv?.members ?? [:]).sorted { $0.value < $1.value }, id: \.key) { id, name in
                        HStack(spacing: 10) {
                            Avatar(id: id, name: chat.people[id] ?? name, size: 32)
                            Text(id == chat.myId ? "Tu" : (chat.people[id] ?? name))
                            Spacer()
                            if id != chat.myId && mesh.connected.contains(chat.people[id] ?? name) {
                                Text("vicino").font(.caption).foregroundStyle(.green)
                            }
                        }
                    }
                }
                if let conv, conv.isGroup, conv.id != ChatStore.everyone {
                    let candidates = chat.people.filter { conv.members[$0.key] == nil && $0.key != chat.myId }.sorted { $0.value < $1.value }
                    if !candidates.isEmpty {
                        Section("Aggiungi") {
                            ForEach(candidates, id: \.key) { id, name in
                                Button {
                                    if adding.contains(id) { adding.remove(id) } else { adding.insert(id) }
                                } label: {
                                    HStack {
                                        Text(name).foregroundStyle(.primary)
                                        Spacer()
                                        Image(systemName: adding.contains(id) ? "checkmark.circle.fill" : "plus.circle")
                                    }
                                }
                            }
                            Button("Aggiungi al gruppo") { chat.addMembers(Array(adding), to: convId); adding = [] }
                                .disabled(adding.isEmpty)
                        }
                    }
                }
            }
            .navigationTitle("Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fine") { dismiss() } }
        }
    }
}
