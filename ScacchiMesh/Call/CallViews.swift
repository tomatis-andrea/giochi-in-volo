import SwiftUI

// Schermate della chiamata: pulsante nella chat, avviso «chiamata in corso», barra in alto mentre si è
// in chiamata, foglio con tutti i presenti e microfono piccolo dentro le partite.

private let callGreen = Color(red: 0.13, green: 0.75, blue: 0.38)

/// Pulsante con la cornetta in alto nella conversazione.
struct CallButton: View {
    @ObservedObject var call: CallManager
    let convId: String

    var body: some View {
        let inCall = call.isInCall(convId)
        let ringing = call.active.contains(convId) && !inCall
        Button {
            if inCall { call.leave() } else { call.join(convId) }
        } label: {
            Image(systemName: inCall ? "phone.down.fill" : "phone.fill")
                .foregroundStyle(inCall ? Color.red : ringing ? callGreen : Color.accentColor)
                .symbolEffect(.pulse, isActive: ringing)
        }
        .accessibilityLabel(inCall ? "Esci dalla chiamata" : ringing ? "Entra nella chiamata" : "Chiama")
    }
}

/// Avviso dentro la conversazione quando c'è una chiamata e io non ci sono.
struct CallJoinBanner: View {
    @ObservedObject var call: CallManager
    let convId: String

    var body: some View {
        if call.active.contains(convId) && !call.isInCall(convId) {
            HStack(spacing: 10) {
                Image(systemName: "waveform").font(.headline).foregroundStyle(.white)
                    .symbolEffect(.variableColor.iterative, options: .repeating)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Chiamata in corso").font(.subheadline.bold()).foregroundStyle(.white)
                    Text((call.activeNames[convId] ?? []).joined(separator: ", ")).font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
                Spacer()
                Button("Entra") { call.join(convId) }
                    .font(.subheadline.bold())
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Capsule().fill(.white))
                    .foregroundStyle(callGreen)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(callGreen)
        }
    }
}

/// Barra in alto, su tutte le schermate, mentre si è in chiamata.
struct CallBar: View {
    @ObservedObject var call: CallManager
    @ObservedObject var chat: ChatStore

    var body: some View {
        if let conv = call.conv {
            HStack(spacing: 10) {
                Button { call.sheetOpen = true } label: {
                    HStack(spacing: 8) {
                        ZStack(alignment: .leading) {
                            ForEach(Array(call.people.prefix(4).enumerated()), id: \.element.id) { i, p in
                                CallAvatar(call: call, person: p, size: 28)
                                    .offset(x: CGFloat(i) * 18)
                            }
                        }
                        .frame(width: 28 + CGFloat(max(0, min(4, call.people.count) - 1)) * 18, alignment: .leading)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(chat.conversation(conv)?.title ?? "Chiamata").font(.subheadline.bold()).lineLimit(1)
                            Text(call.failed ? "Audio non disponibile" : speakingLine)
                                .font(.caption).lineLimit(1).opacity(0.85)
                        }
                        .foregroundStyle(.white)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if call.routes.count > 1 { RouteMenu(call: call, size: 36, onGreen: true) }
                RoundIcon(system: call.muted ? "mic.slash.fill" : "mic.fill", background: call.muted ? .white : .white.opacity(0.22),
                          foreground: call.muted ? .red : .white, label: call.muted ? "Accendi il microfono" : "Spegni il microfono") {
                    call.toggleMute()
                }
                RoundIcon(system: "phone.down.fill", background: .red, foreground: .white, label: "Esci dalla chiamata") {
                    call.leave()
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(Rectangle().fill(callGreen.gradient).ignoresSafeArea(edges: .top))
            .sheet(isPresented: $call.sheetOpen) { CallSheet(call: call, chat: chat) }
        }
    }

    private var speakingLine: String {
        let talking = call.people.filter { call.isSpeaking($0) }.map { $0.id == call.core.myId ? "Tu" : $0.name }
        if !talking.isEmpty { return "Parla: " + talking.joined(separator: ", ") }
        let n = call.people.count
        return n <= 1 ? "Aspetto gli altri…" : "\(n) in chiamata"
    }
}

struct RoundIcon: View {
    let system: String
    var background: Color
    var foreground: Color
    var size: CGFloat = 36
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background(Circle().fill(background))
                .frame(width: max(44, size), height: max(44, size))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Pallina con le iniziali e l'anello verde quando parla.
struct CallAvatar: View {
    @ObservedObject var call: CallManager
    let person: CallParticipant
    var size: CGFloat = 64

    var body: some View {
        let speaking = call.isSpeaking(person)
        Avatar(id: person.id, name: person.name, size: size)
            .overlay(Circle().stroke(callGreen, lineWidth: max(2, size * 0.06)).opacity(speaking ? 1 : 0).scaleEffect(speaking ? 1.12 : 1))
            .overlay(alignment: .bottomTrailing) {
                if person.muted {
                    Image(systemName: "mic.slash.fill")
                        .font(.system(size: size * 0.2, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(size * 0.06)
                        .background(Circle().fill(.red))
                }
            }
            .animation(.easeOut(duration: 0.15), value: speaking)
    }
}

/// Tutti i presenti, grandi, con i comandi della chiamata.
struct CallSheet: View {
    @ObservedObject var call: CallManager
    @ObservedObject var chat: ChatStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 16)], spacing: 20) {
                        ForEach(call.people) { p in
                            VStack(spacing: 8) {
                                CallAvatar(call: call, person: p, size: 72)
                                Text(p.id == call.core.myId ? "Tu" : p.name).font(.subheadline).lineLimit(1)
                            }
                        }
                    }
                    .padding(.top, 20)
                    .padding(.horizontal)
                }
                if call.people.count <= 1 {
                    Text("Gli altri della conversazione vedono la chiamata e possono entrare con un tocco.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                }
                if call.failed {
                    Text("Il microfono non è disponibile: senti gli altri ma loro non sentono te.")
                        .font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center).padding(.horizontal)
                }
                HStack(spacing: 34) {
                    control(call.muted ? "mic.slash.fill" : "mic.fill", call.muted ? "Microfono spento" : "Microfono",
                            active: call.muted, tint: .red) { call.toggleMute() }
                    VStack(spacing: 6) {
                        RouteMenu(call: call, size: 62)
                        Text(call.route?.name ?? "Audio").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            .frame(maxWidth: 90)
                    }
                    control("phone.down.fill", "Esci", active: true, tint: .red) {
                        call.leave()
                        dismiss()
                    }
                }
                .padding(.bottom, 24)
            }
            .navigationTitle(call.conv.flatMap { chat.conversation($0)?.title } ?? "Chiamata")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Chiudi") { dismiss() } }
            .onChange(of: call.conv) { _, c in if c == nil { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }

    private func control(_ icon: String, _ title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        VStack(spacing: 6) {
            RoundIcon(system: icon, background: active ? tint : Color(.systemGray5), foreground: active ? .white : .primary,
                      size: 62, label: title, action: action)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// «Luca ha avviato una chiamata»: in alto quando non sono in chiamata.
struct IncomingCallBanner: View {
    @ObservedObject var call: CallManager
    @ObservedObject var chat: ChatStore

    var body: some View {
        // Nella chat della chiamata c'è già l'avviso con «Entra»
        if let inc = call.incoming, call.conv == nil, chat.openConversation != inc.conv {
            HStack(spacing: 12) {
                Image(systemName: "phone.arrow.down.left.fill").font(.title3).foregroundStyle(.white)
                    .symbolEffect(.pulse)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(inc.by) ti chiama").font(.subheadline.bold()).lineLimit(1)
                    Text(chat.conversation(inc.conv)?.title ?? "").font(.caption).opacity(0.85).lineLimit(1)
                }
                .foregroundStyle(.white)
                Spacer(minLength: 0)
                Button { call.incoming = nil } label: {
                    Image(systemName: "xmark").font(.subheadline.bold()).foregroundStyle(.white.opacity(0.8))
                        .frame(width: 36, height: 44)
                }
                .accessibilityLabel("Ignora")
                Button("Entra") { call.join(inc.conv) }
                    .font(.subheadline.bold())
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Capsule().fill(.white))
                    .foregroundStyle(callGreen)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color(white: 0.12)))
            .shadow(radius: 10, y: 4)
            .padding(.horizontal, 10)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// Microfono piccolo sopra le partite: si accende di verde quando qualcuno parla.
struct CallMicButton: View {
    @ObservedObject var call: CallManager

    var body: some View {
        if call.conv != nil {
            let someone = call.people.contains { $0.id != call.core.myId && call.isSpeaking($0) }
            Button { call.toggleMute() } label: {
                Image(systemName: call.muted ? "mic.slash.fill" : "mic.fill")
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(call.muted ? Color.red : .white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(someone ? callGreen.opacity(0.9) : .black.opacity(0.35)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(call.muted ? "Accendi il microfono" : "Spegni il microfono")
        }
    }
}

/// Cornetta verde accanto al nome nella lista delle chat quando lì c'è una chiamata.
struct CallActiveBadge: View {
    @ObservedObject var call: CallManager
    let convId: String

    var body: some View {
        if call.active.contains(convId) {
            Image(systemName: call.isInCall(convId) ? "waveform" : "phone.fill")
                .font(.caption.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Capsule().fill(callGreen))
                .accessibilityLabel("Chiamata in corso")
        }
    }
}

/// Sopra tutta l'app: l'avviso di chiamata e il messaggio se manca il permesso del microfono.
struct CallOverlay: View {
    @ObservedObject var call: CallManager
    @ObservedObject var chat: ChatStore

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear.frame(height: 1).allowsHitTesting(false)
            IncomingCallBanner(call: call, chat: chat)
        }
        .animation(.spring(duration: 0.35), value: call.incoming)
        .alert("Microfono non disponibile", isPresented: $call.micDenied) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Per parlare in chiamata consenti il microfono in Impostazioni → Giochi in volo.")
        }
    }
}

/// Scelta di dove sentire e da dove parlare: AirPods e altre cuffie, auto, iPhone all'orecchio, vivavoce.
struct RouteMenu: View {
    @ObservedObject var call: CallManager
    var size: CGFloat = 62
    var onGreen = false

    var body: some View {
        let icon = call.route?.icon ?? "speaker.wave.2.fill"
        let external = call.route?.isExternal ?? false
        Menu {
            Picker("Audio", selection: Binding(get: { call.route?.id ?? "" },
                                               set: { id in if let r = call.routes.first(where: { $0.id == id }) { call.selectRoute(r) } })) {
                ForEach(call.routes) { r in
                    Label(r.name, systemImage: r.icon).tag(r.id)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: icon)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(onGreen ? .white : external ? .white : .primary)
                .frame(width: size, height: size)
                .background(Circle().fill(onGreen ? Color.white.opacity(0.22) : external ? callGreen : Color(.systemGray5)))
                .frame(width: max(44, size), height: max(44, size))
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Audio: \(call.route?.name ?? "scegli")")
    }
}
