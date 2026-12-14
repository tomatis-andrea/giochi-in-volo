import SwiftUI

// Partita in tempo reale a schermo intero e in orizzontale: il gioco disegnato in 3D,
// i comandi a tocco sopra (più dita insieme) e le scritte del gioco (punteggio, tempo, messaggi).
// I comandi partono verso l'host 30 volte al secondo.

struct RealtimeMatchView: View {
    @ObservedObject var mesh: Mesh
    @StateObject private var controls: GameControls
    @StateObject private var stage: SceneBox
    @State private var confirmQuit = false
    @State private var stale = false
    @AppStorage("arena.kind") private var arenaKind = 0
    private let kind: GameKind
    private let seat: Int?
    private let names: [String]
    private let call: CallManager?
    private let ticker = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()

    init(mesh: Mesh, call: CallManager? = nil) {
        self.call = call
        let kind = mesh.state.kind
        _mesh = ObservedObject(wrappedValue: mesh)
        let controls = GameControls(scheme: kind.controlScheme)
        _controls = StateObject(wrappedValue: controls)
        _stage = StateObject(wrappedValue: SceneBox(Self.makeScene(mesh, controls: controls)))
        self.kind = kind
        seat = mesh.mySeat
        names = mesh.state.players
    }

    private static func makeScene(_ mesh: Mesh, controls: GameControls) -> GameScene3D? {
        switch mesh.state.kind {
        case .soccer: return SoccerScene(feed: mesh.feed, seat: mesh.mySeat, names: mesh.state.players)
        case .arena: return ArenaScene(feed: mesh.feed, seat: mesh.mySeat, names: mesh.state.players, controls: controls)
        case .trails: return TrailsScene(feed: mesh.feed, seat: mesh.mySeat)
        default: return nil
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let game = stage.game {
                    SceneHost(game: game)
                } else if kind == .snake {
                    SnakeField(feed: mesh.feed, mySeat: seat, names: names, insets: geo.safeAreaInsets)
                }
                if seat != nil { TouchPad(controls: controls) }
                hud(geo.safeAreaInsets)
                topBar(geo.safeAreaInsets)
                if stale { waiting }
            }
            .onAppear { layout(geo) }
            .onChange(of: geo.size) { _, _ in layout(geo) }
        }
        .ignoresSafeArea()
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .onAppear {
            Orientation.lock(.landscape)
            UIApplication.shared.isIdleTimerDisabled = true
            Sound.shared.start()
        }
        .onDisappear {
            Orientation.lock(.portrait)
            Sound.shared.stop()
        }
        .onReceive(ticker) { _ in
            if let seat { mesh.sendInput(controls.input(seat: seat, character: arenaKind)) }
            let late = Date().timeIntervalSince(mesh.feed.lastAt) > 2
            if late != stale { stale = late }
        }
        .confirmationDialog("Chiudere la partita?", isPresented: $confirmQuit) {
            Button("Chiudi la partita per tutti", role: .destructive) { mesh.newGame(rotate: false) }
        } message: {
            Text("Si torna alla scelta dei giocatori.")
        }
    }

    private func layout(_ geo: GeometryProxy) {
        let e = geo.safeAreaInsets
        controls.setLayout(size: geo.size, insets: UIEdgeInsets(top: e.top, left: e.leading, bottom: e.bottom, right: e.trailing))
    }

    @ViewBuilder
    private func hud(_ insets: EdgeInsets) -> some View {
        switch kind {
        case .soccer:
            SoccerHUD(feed: mesh.feed, controls: controls, seat: seat)
        case .arena:
            ArenaHUD(feed: mesh.feed, controls: controls, seat: seat, names: names, insets: insets)
        case .trails:
            TrailsHUD(feed: mesh.feed, controls: controls, seat: seat, names: names)
        default:
            if seat != nil { ControlsOverlay(controls: controls) }
        }
    }

    private func topBar(_ insets: EdgeInsets) -> some View {
        VStack {
            HStack {
                Button { confirmQuit = true } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(.black.opacity(0.35)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                if let call { CallMicButton(call: call) }
                Spacer()
            }
            Spacer()
        }
        .padding(.leading, max(insets.leading, 10))
        .padding(.top, max(insets.top, 6))
    }

    private var waiting: some View {
        VStack(spacing: 6) {
            ProgressView().tint(.white)
            Text("Aspetto \(names.first ?? "l'host")…").font(.headline)
            Text("La partita gira sul suo telefono: tienilo vicino e con l'app aperta.")
                .font(.caption).multilineTextAlignment(.center)
        }
        .foregroundStyle(.white)
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .frame(maxWidth: 360)
    }
}

extension GameKind {
    var controlScheme: GameControls.Scheme {
        switch self {
        case .soccer: return .drive
        case .arena: return .brawl
        case .trails: return .swipe
        default: return .steer
        }
    }
}

// MARK: - Attesa prima della partita

struct RealtimeLobby: View {
    @ObservedObject var mesh: Mesh
    @AppStorage("arena.kind") private var arenaKind = 0

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: mesh.state.kind.icon).font(.system(size: 54)).foregroundStyle(Color.accentColor)
            Text(mesh.state.kind.rules).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if mesh.state.kind == .arena { characterPicker }
            if mesh.mySeat != nil && mesh.hasEnoughPlayers && mesh.state.moves.isEmpty {
                Button {
                    mesh.startRealtime()
                } label: {
                    Text("Inizia la partita").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                Text("Si gioca in orizzontale. I posti liberi li prende il computer. La partita gira sul telefono di \(mesh.state.players.first ?? "chi si è seduto per primo"): tenetelo vicino.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.secondary.opacity(0.1)))
    }

    private var characterPicker: some View {
        VStack(spacing: 8) {
            Text("Il tuo personaggio").font(.headline)
            HStack(spacing: 8) {
                ForEach(Array(ArenaC.kinds.enumerated()), id: \.offset) { i, k in
                    Button {
                        arenaKind = i
                        Haptics.tap()
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: ["sparkles", "burst.fill", "scope", "flame.fill"][i % 4])
                                .font(.title2)
                            Text(k.name).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .foregroundStyle(arenaKind == i ? Color.white : Color.primary)
                        .background(RoundedRectangle(cornerRadius: 12).fill(arenaKind == i ? Color.accentColor : Color.secondary.opacity(0.15)))
                    }
                    .buttonStyle(.plain)
                }
            }
            let k = ArenaC.kinds[min(arenaKind, ArenaC.kinds.count - 1)]
            Text("\(k.attack). Super — \(k.superName).")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}
