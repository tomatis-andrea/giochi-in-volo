import PhotosUI
import SwiftUI

// MARK: - Schermata principale con le due schede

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

// Colore e iniziali stabili per ogni persona.
func avatarColor(_ id: String) -> Color {
    let palette: [Color] = [.blue, .green, .orange, .pink, .purple, .teal, .indigo, .red, .mint, .brown]
    return palette[Int(stableSeed(id) % UInt64(palette.count))]
}

func initials(_ name: String) -> String {
    let parts = name.split(separator: " ").prefix(2)
    let s = parts.compactMap { $0.first }.map(String.init).joined()
    return s.isEmpty ? "?" : s.uppercased()
}

struct Avatar: View {
    let id: String
    let name: String
    var size: CGFloat = 44
    var group = false

    var body: some View {
        ZStack {
            Circle().fill(avatarColor(id).gradient)
            if group {
                Image(systemName: id == ChatStore.everyone ? "person.3.fill" : "person.2.fill")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(.white)
            } else {
                Text(initials(name)).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

func shortTime(_ d: Date) -> String {
    let cal = Calendar.current
    let f = DateFormatter()
    f.locale = Locale(identifier: "it_IT")
    if cal.isDateInToday(d) { f.dateFormat = "HH:mm" } else if cal.isDateInYesterday(d) { return "Ieri" } else { f.dateFormat = "dd/MM" }
    return f.string(from: d)
}

// MARK: - Elenco delle chat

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
                        NavigationLink(value: c.id) { ConversationRow(chat: chat, conv: c) }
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

    var body: some View {
        HStack(spacing: 12) {
            Avatar(id: chat.avatarKey(conv), name: conv.title, size: 50, group: conv.isGroup)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(conv.title).font(.headline).lineLimit(1)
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

// MARK: - Conversazione

struct ChatThreadView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var mesh: Mesh
    @ObservedObject var chat: ChatStore
    let convId: String

    @State private var text = ""
    @State private var photoItem: PhotosPickerItem? = nil
    @State private var showPhotos = false
    @State private var showCamera = false
    @State private var showInfo = false
    @State private var fullPhoto: UIImage? = nil
    @StateObject private var recorder = AudioRecorder()
    @FocusState private var focused: Bool

    private var conv: Conversation? { chat.conversation(convId) }

    var body: some View {
        let messages = chat.thread(convId)
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(messages.enumerated()), id: \.element.id) { i, m in
                            if i == 0 || !Calendar.current.isDate(messages[i - 1].date, inSameDayAs: m.date) {
                                DayChip(date: m.date)
                            }
                            MessageRow(chat: chat, message: m, isGroup: conv?.isGroup ?? false,
                                       showName: i == 0 || messages[i - 1].sender != m.sender || messages[i - 1].kind == .group,
                                       onPlay: { model.play($0) }, onPhoto: { fullPhoto = $0 })
                                .id(m.id)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(ChatBackground())
                .onAppear { if let id = messages.last?.id { proxy.scrollTo(id, anchor: .bottom) } }
                .onChange(of: messages.count) { _, _ in
                    if let id = messages.last?.id {
                        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .bottom) }
                    }
                    chat.markRead(convId)
                }
                .onChange(of: focused) { _, f in
                    guard f, let id = messages.last?.id else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { proxy.scrollTo(id, anchor: .bottom) }
                }
            }
            composer
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button { showInfo = true } label: {
                    HStack(spacing: 8) {
                        Avatar(id: conv.map { chat.avatarKey($0) } ?? convId, name: conv?.title ?? "", size: 32, group: conv?.isGroup ?? true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(conv?.title ?? "Chat").font(.headline).foregroundStyle(.primary).lineLimit(1)
                            Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(GameKind.allCases) { k in
                        Button { chat.post(.invite, conv: convId, game: k) } label: {
                            Label("\(k.title) · \(k.playersLabel)", systemImage: k.icon)
                        }
                    }
                } label: {
                    Image(systemName: "gamecontroller.fill")
                }
                .accessibilityLabel("Invita a giocare")
            }
        }
        .onAppear {
            chat.openConversation = convId
            chat.markRead(convId)
        }
        .onDisappear {
            if chat.openConversation == convId { chat.openConversation = nil }
            AudioPlayer.shared.stop()
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data),
                   let jpeg = PhotoCodec.prepare(img) {
                    await MainActor.run { chat.post(.photo, conv: convId, media: jpeg) }
                }
                await MainActor.run { photoItem = nil }
            }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
        .sheet(isPresented: $showCamera) {
            CameraPicker { img in
                if let jpeg = PhotoCodec.prepare(img) { chat.post(.photo, conv: convId, media: jpeg) }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showInfo) {
            ConversationInfo(chat: chat, mesh: mesh, convId: convId)
        }
        .fullScreenCover(isPresented: Binding(get: { fullPhoto != nil }, set: { if !$0 { fullPhoto = nil } })) {
            PhotoViewer(image: fullPhoto) { fullPhoto = nil }
        }
        .alert("Microfono non disponibile", isPresented: $recorder.denied) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Per mandare messaggi vocali consenti il microfono in Impostazioni → Giochi in volo.")
        }
    }

    private var subtitle: String {
        guard let conv else { return "" }
        if conv.id == ChatStore.everyone { return "Tutti nella stanza «\(mesh.room)»" }
        let names = conv.members.filter { $0.key != chat.myId }.map { chat.people[$0.key] ?? $0.value }.sorted()
        if !conv.isGroup, let n = names.first { return mesh.connected.contains(n) ? "vicino a te" : "fuori portata: riceverà appena torna vicino" }
        return (["Tu"] + names).joined(separator: ", ")
    }

    @ViewBuilder
    private var composer: some View {
        if recorder.isRecording {
            HStack(spacing: 14) {
                Button {
                    _ = recorder.stop(keep: false)
                    Haptics.warning()
                } label: {
                    Image(systemName: "trash.fill").font(.title3).foregroundStyle(.red).frame(width: 44, height: 44)
                }
                Circle().fill(Color.red).frame(width: 10, height: 10)
                    .opacity(Int(recorder.elapsed * 2) % 2 == 0 ? 1 : 0.3)
                Text(String(format: "%d:%02d", Int(recorder.elapsed) / 60, Int(recorder.elapsed) % 60))
                    .font(.body.monospacedDigit())
                LevelBars(level: recorder.level)
                Spacer()
                Button {
                    if let clip = recorder.stop(keep: true) {
                        chat.post(.audio, conv: convId, media: clip.0, duration: clip.1)
                        Haptics.success()
                    }
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 34)).foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.bar)
        } else {
            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    Button { showPhotos = true } label: { Label("Foto", systemImage: "photo") }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showCamera = true } label: { Label("Fotocamera", systemImage: "camera") }
                    }
                    Menu {
                        ForEach(GameKind.allCases) { k in
                            Button { chat.post(.invite, conv: convId, game: k) } label: { Label(k.title, systemImage: k.icon) }
                        }
                    } label: { Label("Invita a giocare", systemImage: "gamecontroller") }
                } label: {
                    Image(systemName: "plus").font(.title2.weight(.medium)).frame(width: 40, height: 40)
                }
                TextField("Messaggio", text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focused)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemBackground)))
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        recorder.onAutoStop = { data, d in chat.post(.audio, conv: convId, media: data, duration: d) }
                        recorder.start()
                        Haptics.tap()
                    } label: {
                        Image(systemName: "mic.fill").font(.title3).frame(width: 40, height: 40)
                    }
                    .accessibilityLabel("Registra un messaggio vocale")
                } else {
                    Button {
                        chat.sendText(text, to: convId)
                        text = ""
                        Haptics.tap()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 34))
                    }
                    .accessibilityLabel("Invia")
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(.bar)
        }
    }
}

struct ChatBackground: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(.systemGroupedBackground)))
            // Motivo leggero di pezzi e dadi (disegnato, niente immagini)
            let symbols = ["♞", "⚀", "♜", "⚂", "♝", "⚄"]
            var i = 0
            for y in stride(from: CGFloat(20), to: size.height, by: 70) {
                for x in stride(from: CGFloat(i % 2 == 0 ? 20 : 55), to: size.width, by: 70) {
                    ctx.draw(Text(symbols[i % symbols.count]).font(.system(size: 18)).foregroundColor(.secondary.opacity(0.12)),
                             at: CGPoint(x: x, y: y))
                    i += 1
                }
            }
        }
        .ignoresSafeArea()
    }
}

struct DayChip: View {
    let date: Date
    var body: some View {
        let cal = Calendar.current
        let f = DateFormatter()
        f.locale = Locale(identifier: "it_IT")
        f.dateFormat = "EEEE d MMMM"
        let text = cal.isDateInToday(date) ? "Oggi" : cal.isDateInYesterday(date) ? "Ieri" : f.string(from: date).capitalized
        return Text(text)
            .font(.caption.bold())
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(.ultraThinMaterial))
            .padding(.vertical, 6)
    }
}

struct LevelBars: View {
    let level: Float
    private static let shape: [CGFloat] = [6, 10, 14, 18, 12, 8, 16, 20, 10, 6, 12, 8]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<12, id: \.self) { i in
                Capsule().fill(Color.red.opacity(0.8))
                    .frame(width: 3, height: 4 + CGFloat(level) * LevelBars.shape[i])
            }
        }
        .animation(.easeOut(duration: 0.1), value: level)
    }
}

// MARK: - Singolo messaggio

struct MessageRow: View {
    @ObservedObject var chat: ChatStore
    let message: ChatMessage
    let isGroup: Bool
    let showName: Bool
    var onPlay: (GameKind) -> Void
    var onPhoto: (UIImage) -> Void

    private var mine: Bool { message.sender == chat.myId }

    var body: some View {
        if message.kind == .group {
            Text(message.text ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(.ultraThinMaterial))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        } else {
            HStack(alignment: .bottom, spacing: 6) {
                if mine { Spacer(minLength: 50) }
                if !mine && isGroup {
                    if showName { Avatar(id: message.sender, name: message.senderName, size: 28) } else { Color.clear.frame(width: 28, height: 1) }
                }
                VStack(alignment: .leading, spacing: 3) {
                    if !mine && isGroup && showName {
                        Text(message.senderName).font(.caption.bold()).foregroundStyle(avatarColor(message.sender))
                    }
                    content
                    HStack(spacing: 3) {
                        Spacer(minLength: 0)
                        Text(shortTime(message.date)).font(.caption2)
                        if mine {
                            Image(systemName: chat.isDelivered(message) ? "checkmark.circle.fill" : "checkmark")
                                .font(.caption2)
                                .accessibilityLabel(chat.isDelivered(message) ? "Consegnato" : "Inviato")
                        }
                    }
                    .foregroundStyle(mine ? Color.white.opacity(0.8) : .secondary)
                }
                .padding(.horizontal, message.kind == .photo ? 4 : 10)
                .padding(.vertical, message.kind == .photo ? 4 : 7)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(mine ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)))
                )
                .foregroundStyle(mine ? Color.white : .primary)
                .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
                if !mine { Spacer(minLength: 50) }
            }
            .padding(.top, showName ? 6 : 0)
            .transition(.move(edge: mine ? .trailing : .leading).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var content: some View {
        switch message.kind {
        case .text:
            Text(message.text ?? "").font(.body).textSelection(.enabled)
        case .photo:
            if let data = message.media, let img = UIImage(data: data) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: 240, maxHeight: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onTapGesture { onPhoto(img) }
                    .accessibilityLabel("Foto")
            }
        case .audio:
            AudioBubble(id: message.id, data: message.media ?? Data(), duration: message.duration ?? 0, mine: mine)
        case .invite:
            InviteCard(game: message.game ?? .chess, from: message.senderName, mine: mine, onPlay: onPlay)
        case .group:
            EmptyView()
        }
    }
}

struct AudioBubble: View {
    let id: String
    let data: Data
    let duration: Double
    let mine: Bool
    @ObservedObject private var player = AudioPlayer.shared

    var body: some View {
        let playing = player.playingId == id
        HStack(spacing: 10) {
            Button { player.toggle(id, data: data) } label: {
                Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 34))
                    .foregroundStyle(mine ? Color.white : Color.accentColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing ? "Pausa" : "Ascolta")
            VStack(alignment: .leading, spacing: 4) {
                // Forma d'onda finta ma stabile per ogni messaggio
                HStack(spacing: 2) {
                    ForEach(0..<26, id: \.self) { i in
                        Capsule()
                            .fill(barColor(i, playing: playing))
                            .frame(width: 3, height: barHeight(i))
                    }
                }
                .frame(height: 22)
                Text(String(format: "%d:%02d", Int(duration) / 60, Int(duration) % 60)).font(.caption2.monospacedDigit())
            }
        }
        .frame(minWidth: 200)
    }

    private func barHeight(_ i: Int) -> CGFloat {
        CGFloat(4 + stableSeed("\(id)-\(i)") % 18)
    }

    private func barColor(_ i: Int, playing: Bool) -> Color {
        let done = playing && Double(i) / 26 < player.progress
        if mine { return done ? Color.white : Color.white.opacity(0.45) }
        return done ? Color.accentColor : Color.secondary.opacity(0.45)
    }
}

struct InviteCard: View {
    let game: GameKind
    let from: String
    let mine: Bool
    var onPlay: (GameKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(mine ? Color.white.opacity(0.2) : Color.accentColor.opacity(0.15))
                    Image(systemName: game.icon).font(.title2).foregroundStyle(mine ? Color.white : Color.accentColor)
                }
                .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mine ? "Hai invitato a giocare" : "\(from) ti invita a giocare").font(.caption)
                    Text(game.title).font(.headline)
                    Text(game.playersLabel).font(.caption2).opacity(0.8)
                }
            }
            Button { onPlay(game) } label: {
                Label(mine ? "Vai al tavolo" : "Gioca", systemImage: "play.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .tint(mine ? Color.white.opacity(0.25) : Color.accentColor)
        }
        .frame(width: 230)
    }
}

struct PhotoViewer: View {
    let image: UIImage?
    var onClose: () -> Void
    @State private var scale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .gesture(MagnificationGesture().onChanged { scale = max(1, $0) }.onEnded { _ in withAnimation { scale = 1 } })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill").font(.system(size: 32)).foregroundStyle(.white.opacity(0.85))
                    .padding()
            }
            .accessibilityLabel("Chiudi")
        }
    }
}

// MARK: - Informazioni sul gruppo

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

extension ChatStore {
    /// Colore dell'avatar: per le chat a due quello dell'altra persona, per i gruppi quello del gruppo.
    func avatarKey(_ c: Conversation) -> String {
        if c.isGroup { return c.id }
        return c.members.keys.first { $0 != myId } ?? c.id
    }
}
