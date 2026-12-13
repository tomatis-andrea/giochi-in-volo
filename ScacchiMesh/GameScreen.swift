import SwiftUI

// Colori dei giocatori, nell'ordine dei posti.
let playerColors: [Color] = [.blue, .red, .green, .orange, .purple, .pink]

func playerColor(_ i: Int) -> Color { playerColors[i % playerColors.count] }

struct GameScreen: View {
    @ObservedObject var mesh: Mesh
    var onChangeName: () -> Void
    @State private var confirmNewGame = false
    @State private var pendingKind: GameKind? = nil
    @State private var showRules = false

    var body: some View {
        NavigationStack {
            if mesh.isRealtimeRunning {
                RealtimeMatchView(mesh: mesh, feed: mesh.feed)
                    .toolbar(.hidden, for: .navigationBar)
                    .toolbar(.hidden, for: .tabBar)
            } else {
                lobby
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .confirmationDialog("Invito a giocare", isPresented: Binding(
            get: { mesh.pendingInvite != nil },
            set: { if !$0 { mesh.pendingInvite = nil } }
        )) {
            if let k = mesh.pendingInvite {
                Button("Chiudi la partita e passa a \(k.title)") {
                    mesh.selectGame(k)
                    mesh.join()
                    mesh.pendingInvite = nil
                }
            }
        } message: {
            Text("C'è una partita in corso: chiuderla per tutti?")
        }
        .confirmationDialog("Nuova partita", isPresented: $confirmNewGame) {
            Button("Stesso ordine") { mesh.newGame(rotate: false) }
            Button(mesh.state.players.count == 2 ? "Scambia chi inizia" : "Cambia chi inizia") { mesh.newGame(rotate: true) }
        } message: {
            Text("La partita in corso verrà chiusa per tutti.")
        }
        .confirmationDialog("Cambiare gioco?", isPresented: Binding(
            get: { pendingKind != nil },
            set: { if !$0 { pendingKind = nil } }
        )) {
            if let k = pendingKind {
                Button("Passa a \(k.title)") { mesh.selectGame(k); pendingKind = nil }
            }
        } message: {
            Text("La partita in corso verrà chiusa per tutti.")
        }
        .sheet(isPresented: $showRules) {
            NavigationStack {
                Text(mesh.state.kind.rules)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .navigationTitle(mesh.state.kind.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Chiudi") { showRules = false } }
            }
            .presentationDetents([.medium])
        }
    }

    private var lobby: some View {
            ScrollView {
                VStack(spacing: 14) {
                    connectionBar
                    gamePicker
                    seats
                    board
                    Text(mesh.snapshot.status(names: mesh.state.players))
                        .font(.headline)
                        .multilineTextAlignment(.center)
                    if let hint { Text(hint).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    controls
                }
                .padding()
            }
            .navigationTitle("Giochi in volo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Text("Sei \(mesh.myName) · stanza «\(mesh.room)»")
                        Button("Cambia nome o stanza", action: onChangeName)
                    } label: {
                        Image(systemName: "person.circle")
                    }
                }
            }
    }

    private var hint: String? {
        if !mesh.hasEnoughPlayers {
            return "Servono almeno \(mesh.state.kind.minPlayers) giocatori: toccate «Siediti e gioca»."
        }
        if mesh.state.kind.isRealtime { return mesh.mySeat == nil ? "Siediti per giocare (massimo \(mesh.state.kind.maxPlayers))." : nil }
        if mesh.mySeat == nil { return "Stai guardando la partita." }
        if mesh.canMove { return "Tocca a te!" }
        return nil
    }

    // MARK: - Parti della schermata

    private var connectionBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(mesh.connected.isEmpty ? Color.orange : Color.green)
                .frame(width: 10, height: 10)
            Text(mesh.connected.isEmpty
                 ? "Cerco amici vicini…"
                 : "Collegato con " + mesh.connected.joined(separator: ", "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private var gamePicker: some View {
        HStack {
            Menu {
                ForEach(GameKind.allCases) { k in
                    Button {
                        if k == mesh.state.kind { return }
                        if mesh.isStarted { pendingKind = k } else { mesh.selectGame(k) }
                    } label: {
                        Label("\(k.title) · \(k.playersLabel)", systemImage: k.icon)
                    }
                }
            } label: {
                HStack {
                    Image(systemName: mesh.state.kind.icon)
                    Text(mesh.state.kind.title).font(.title3.bold())
                    Image(systemName: "chevron.down").font(.caption)
                }
                .frame(minHeight: 44)
            }
            Spacer()
            Button { showRules = true } label: {
                Image(systemName: "questionmark.circle").font(.title3).frame(width: 44, height: 44)
            }
        }
    }

    private var seats: some View {
        let players = mesh.state.players
        let current = mesh.hasEnoughPlayers ? mesh.snapshot.currentPlayer : nil
        return VStack(spacing: 6) {
            ForEach(Array(players.enumerated()), id: \.offset) { i, p in
                seatRow(i, p, isCurrent: current == i)
            }
            if mesh.mySeat == nil && !mesh.isStarted && players.count < mesh.state.kind.maxPlayers {
                Button {
                    mesh.join()
                } label: {
                    Text("Siediti e gioca").frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func seatRow(_ i: Int, _ p: String, isCurrent: Bool) -> some View {
        let away = p != mesh.myName && !mesh.connected.contains(p)
        return HStack(spacing: 8) {
            Circle().fill(playerColor(i)).frame(width: 14, height: 14)
            if mesh.state.kind == .chess {
                Text(i == 0 ? "♔" : "♚")
            }
            Text(p == mesh.myName ? "\(p) (tu)" : p)
                .font(isCurrent ? .headline : .body)
            if isCurrent {
                Image(systemName: "arrowtriangle.left.fill").font(.caption).foregroundStyle(playerColor(i))
            }
            if away { Text("non collegato").font(.caption).foregroundStyle(.secondary) }
            Spacer()
            if away && mesh.mySeat == nil {
                Button("Prendi il posto") { mesh.takeOver(i) }.buttonStyle(.bordered)
            } else if away && !mesh.isStarted {
                Button("Togli") { mesh.removePlayer(i) }.buttonStyle(.bordered)
            }
        }
        .frame(minHeight: 36)
    }

    @ViewBuilder
    private var board: some View {
        let canMove = mesh.canMove
        switch mesh.snapshot {
        case .chess(let pos):
            ChessBoardView(position: pos, lastMove: mesh.state.moves.last, flipped: mesh.mySeat == 1,
                           canMove: canMove, onMove: mesh.play)
        case .connect4(let g):
            Connect4View(game: g, canMove: canMove, onMove: mesh.play)
        case .checkers(let g):
            CheckersView(game: g, flipped: mesh.mySeat == 1, canMove: canMove, onMove: mesh.play)
        case .dots(let g):
            DotsView(game: g, canMove: canMove, onMove: mesh.play)
        case .dice(let g):
            DiceView(game: g, names: mesh.state.players, canMove: canMove, onMove: mesh.play)
        case .realtime:
            RealtimeLobby(mesh: mesh)
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            if mesh.mySeat != nil {
                HStack(spacing: 8) {
                    if !mesh.state.kind.isRealtime {
                        Button { mesh.undo() } label: {
                            Text("Annulla mossa").lineLimit(1).frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .disabled(mesh.state.moves.isEmpty)
                    }
                    Button { confirmNewGame = true } label: {
                        Text("Nuova partita").lineLimit(1).frame(maxWidth: .infinity, minHeight: 32)
                    }
                }
                .buttonStyle(.bordered)
                if !mesh.isStarted {
                    Button("Lascia il posto") { mesh.leave() }
                        .font(.subheadline)
                        .frame(minHeight: 44)
                }
            }
        }
    }
}
