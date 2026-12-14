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
    private let ticker = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()

    init(mesh: Mesh) {
        let kind = mesh.state.kind
        _mesh = ObservedObject(wrappedValue: mesh)
        _controls = StateObject(wrappedValue: GameControls(scheme: kind.controlScheme))
        _stage = StateObject(wrappedValue: SceneBox(Self.makeScene(mesh)))
        self.kind = kind
        seat = mesh.mySeat
        names = mesh.state.players
    }

    private static func makeScene(_ mesh: Mesh) -> GameScene3D? {
        switch mesh.state.kind {
        case .soccer: return SoccerScene(feed: mesh.feed, seat: mesh.mySeat, names: mesh.state.players)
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
                    SnakeField(feed: mesh.feed, mySeat: seat, names: names)
                }
                if seat != nil { TouchPad(controls: controls) }
                hud
                topBar(geo.safeAreaInsets)
                if stale { waiting }
            }
        }
        .ignoresSafeArea()
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .onAppear {
            Orientation.lock(.landscape)
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear { Orientation.lock(.portrait) }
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

    @ViewBuilder
    private var hud: some View {
        switch kind {
        case .soccer:
            SoccerHUD(feed: mesh.feed, controls: controls, seat: seat)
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

// MARK: - Scritte di Turbo Calcio

struct SoccerHUD: View {
    @ObservedObject var feed: RTFeed
    @ObservedObject var controls: GameControls
    let seat: Int?

    var body: some View {
        let f = decodeFrame(SoccerFrame.self, feed.frame)
        let boost = seat.flatMap { s in f.flatMap { s < $0.c.count ? $0.c[s][4] : nil } }
        ZStack {
            if let f {
                VStack {
                    scoreboard(f)
                    Spacer()
                }
                .padding(.top, 8)
                if let m = f.m { banner(m, f) }
            }
            if seat != nil { ControlsOverlay(controls: controls, boost: boost ?? 0) }
        }
        .allowsHitTesting(false)
    }

    private func scoreboard(_ f: SoccerFrame) -> some View {
        HStack(spacing: 0) {
            teamScore(f.s[0], team: 0)
            Text(f.ot ? "GOLDEN GOL" : clockText(f.t, roundUp: true))
                .font(.system(size: f.ot ? 13 : 22, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(f.ot ? Color.yellow : .white)
                .frame(width: 96, height: 40)
                .background(Color.black.opacity(0.6))
            teamScore(f.s[1], team: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 8, y: 3)
    }

    private func teamScore(_ score: Int, team: Int) -> some View {
        let color = Color(uiColor: SoccerScene.team(team))
        return Text("\(score)")
            .font(.system(size: 28, weight: .black, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: 62, height: 40)
            .background(LinearGradient(colors: [color, color.opacity(0.7)], startPoint: .top, endPoint: .bottom))
            .contentTransition(.numericText())
            .animation(.spring(duration: 0.4), value: score)
    }

    @ViewBuilder
    private func banner(_ m: String, _ f: SoccerFrame) -> some View {
        if m.count <= 1 {
            // Conto alla rovescia del calcio d'inizio
            Text(m)
                .font(.system(size: 120, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 10)
                .id(m)
                .transition(.scale(scale: 1.8).combined(with: .opacity))
                .animation(.spring(duration: 0.35), value: m)
        } else {
            let color: Color = f.g >= 0 ? Color(uiColor: SoccerScene.team(f.g)) : .black
            Text(m.uppercased())
                .font(.system(size: m == "VIA!" ? 88 : 46, weight: .black, design: .rounded))
                .foregroundStyle(m == "VIA!" ? Color.yellow : .white)
                .shadow(color: .black.opacity(0.5), radius: 6)
                .padding(.horizontal, 40)
                .padding(.vertical, 10)
                .background(
                    LinearGradient(colors: [color.opacity(0), color.opacity(m == "VIA!" ? 0 : 0.85), color.opacity(0)],
                                   startPoint: .leading, endPoint: .trailing)
                )
                .id(m)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
                .animation(.spring(duration: 0.4, bounce: 0.4), value: m)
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
