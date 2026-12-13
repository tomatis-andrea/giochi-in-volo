import SwiftUI

// Pezzi della conversazione: pallina con le iniziali, orari, fumetti, foto, vocali e inviti.
// Il colore di ogni persona è in Palette.avatar.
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
            Circle().fill(Palette.avatar(id).gradient)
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
                        Text(message.senderName).font(.caption.bold()).foregroundStyle(Palette.avatar(message.sender))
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
                Text(clockText(duration)).font(.caption2.monospacedDigit())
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
