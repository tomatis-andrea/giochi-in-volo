import PhotosUI
import SwiftUI

// Conversazione: messaggi, scrittura, foto, vocali e inviti a giocare.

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
            if let call = model.call { CallJoinBanner(call: call, convId: convId) }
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
                if let call = model.call { CallButton(call: call, convId: convId) }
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
        .alert("Sei in chiamata", isPresented: $recorder.busyInCall) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Il microfono serve alla chiamata: il vocale lo registri quando esci.")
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
                Text(clockText(recorder.elapsed))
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
