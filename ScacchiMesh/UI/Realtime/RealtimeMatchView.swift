import SwiftUI

// Schermata della partita in tempo reale: campo del gioco, joystick e pulsanti.
// Il campo si disegna dalle scene che arrivano dall'host; i comandi partono 30 volte al secondo.

struct RealtimeMatchView: View {
    @ObservedObject var mesh: Mesh
    @ObservedObject var feed: RTFeed

    @State private var stick = CGPoint.zero
    @State private var buttonA = false
    @State private var buttonB = false
    @State private var confirmQuit = false
    @State private var stale = false
    private let ticker = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Label(mesh.state.kind.title, systemImage: mesh.state.kind.icon).font(.headline)
                Spacer()
                Button { confirmQuit = true } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).frame(width: 44, height: 44)
                }
                .foregroundStyle(.secondary)
            }
            ZStack {
                field
                if stale {
                    VStack(spacing: 6) {
                        ProgressView()
                        Text("Aspetto \(mesh.state.players.first ?? "l'host")…").font(.headline)
                        Text("La partita gira sul suo telefono: tienilo vicino e con l'app aperta.")
                            .font(.caption).multilineTextAlignment(.center)
                    }
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding()
                }
            }
            .frame(maxHeight: .infinity)
            if mesh.mySeat != nil {
                controls
            } else {
                Text("Stai guardando la partita.").foregroundStyle(.secondary).frame(height: 60)
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
        .onReceive(ticker) { _ in
            if let seat = mesh.mySeat {
                mesh.sendInput(RTInput(p: seat, x: Float(stick.x), y: Float(stick.y), a: buttonA, b: buttonB))
            }
            let late = Date().timeIntervalSince(feed.lastAt) > 2
            if late != stale { stale = late }
        }
        .confirmationDialog("Chiudere la partita?", isPresented: $confirmQuit) {
            Button("Chiudi la partita per tutti", role: .destructive) { mesh.newGame(rotate: false) }
        } message: {
            Text("Si torna alla scelta dei giocatori.")
        }
    }

    @ViewBuilder
    private var field: some View {
        switch mesh.state.kind {
        case .soccer:
            SoccerField(frame: decodeFrame(SoccerFrame.self, feed.frame), prev: decodeFrame(SoccerFrame.self, feed.prev),
                        prevAt: feed.prevAt, lastAt: feed.lastAt, mySeat: mesh.mySeat)
        case .arena:
            ArenaField(frame: decodeFrame(ArenaFrame.self, feed.frame), prev: decodeFrame(ArenaFrame.self, feed.prev),
                       prevAt: feed.prevAt, lastAt: feed.lastAt, mySeat: mesh.mySeat, names: mesh.state.players)
        case .trails:
            TrailsField(frame: decodeFrame(TrailsFrame.self, feed.frame), prev: decodeFrame(TrailsFrame.self, feed.prev),
                        prevAt: feed.prevAt, lastAt: feed.lastAt, mySeat: mesh.mySeat, names: mesh.state.players)
        case .snake:
            SnakeField(feed: feed, mySeat: mesh.mySeat, names: mesh.state.players)
        default:
            EmptyView()
        }
    }

    private var controls: some View {
        HStack(alignment: .center) {
            Joystick(value: $stick)
            Spacer()
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(mesh.state.kind.buttons) { button in
                    HoldButton(title: button.title, systemImage: button.icon, color: button.color,
                               pressed: button.slot == .a ? $buttonA : $buttonB, size: button.size)
                }
            }
        }
        .frame(height: 150)
    }
}

// MARK: - Attesa prima della partita

struct RealtimeLobby: View {
    @ObservedObject var mesh: Mesh

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: mesh.state.kind.icon).font(.system(size: 54)).foregroundStyle(Color.accentColor)
            Text(mesh.state.kind.rules).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if mesh.mySeat != nil && mesh.hasEnoughPlayers && mesh.state.moves.isEmpty {
                Button {
                    mesh.startRealtime()
                } label: {
                    Text("Inizia la partita").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                Text("La partita gira sul telefono di \(mesh.state.players.first ?? "chi si è seduto per primo"): tenetelo vicino.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.secondary.opacity(0.1)))
    }
}
