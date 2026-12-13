import SwiftUI

// MARK: - Schermata della partita in tempo reale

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
            switch mesh.state.kind {
            case .soccer, .snake:
                HoldButton(title: "Turbo", systemImage: "flame.fill", color: .orange, pressed: $buttonB)
            case .arena:
                HStack(alignment: .bottom, spacing: 10) {
                    HoldButton(title: "Super", systemImage: "sparkles", color: .purple, pressed: $buttonB, size: 72)
                    HoldButton(title: "Attacca", systemImage: "scope", color: .red, pressed: $buttonA)
                }
            default:
                EmptyView()
            }
        }
        .frame(height: 150)
    }
}

// MARK: - Comandi

struct Joystick: View {
    @Binding var value: CGPoint

    var body: some View {
        GeometryReader { g in
            let r = min(g.size.width, g.size.height) / 2
            ZStack {
                Circle().fill(Color.secondary.opacity(0.18))
                Circle().stroke(Color.secondary.opacity(0.35), lineWidth: 2)
                Circle()
                    .fill(Color.accentColor.opacity(0.85))
                    .frame(width: r * 0.8, height: r * 0.8)
                    .offset(x: value.x * r * 0.6, y: value.y * r * 0.6)
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let dx = (v.location.x - g.size.width / 2) / (r * 0.6)
                        let dy = (v.location.y - g.size.height / 2) / (r * 0.6)
                        let len = hypot(dx, dy)
                        value = len > 1 ? CGPoint(x: dx / len, y: dy / len) : CGPoint(x: dx, y: dy)
                    }
                    .onEnded { _ in value = .zero }
            )
        }
        .frame(width: 140, height: 140)
    }
}

struct HoldButton: View {
    let title: String
    let systemImage: String
    let color: Color
    @Binding var pressed: Bool
    var size: CGFloat = 96

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: systemImage).font(.system(size: size * 0.3, weight: .bold))
            Text(title).font(.caption.bold())
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(Circle().fill(color.opacity(pressed ? 1 : 0.75)))
        .scaleEffect(pressed ? 0.92 : 1)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressed { pressed = true; Haptics.tap() } }
                .onEnded { _ in pressed = false }
        )
    }
}

private func timeText(_ t: Double) -> String {
    let s = max(0, Int(t.rounded(.up)))
    return String(format: "%d:%02d", s / 60, s % 60)
}

private func bigMessage(_ ctx: GraphicsContext, _ text: String, _ size: CGSize) {
    let rect = CGRect(x: size.width * 0.1, y: size.height * 0.42, width: size.width * 0.8, height: size.height * 0.16)
    ctx.fill(Path(roundedRect: rect, cornerRadius: 14), with: .color(.black.opacity(0.55)))
    ctx.draw(Text(text).font(.system(size: size.width * 0.075, weight: .heavy)).foregroundColor(.white),
             at: CGPoint(x: rect.midX, y: rect.midY))
}

// MARK: - Movimento fluido

// Le scene arrivano 30 volte al secondo; lo schermo ne disegna 60-120 passando dolcemente
// dalla scena precedente all'ultima (si vede con un trentesimo di secondo di ritardo, ma liscio).
enum Smooth {
    static func alpha(_ now: Date, _ prevAt: Date, _ lastAt: Date) -> Double {
        let interval = min(0.12, max(0.016, lastAt.timeIntervalSince(prevAt)))
        return min(1, max(0, now.timeIntervalSince(lastAt) / interval))
    }

    static func interval(_ prevAt: Date, _ lastAt: Date) -> Double {
        min(0.12, max(0.016, lastAt.timeIntervalSince(prevAt)))
    }

    static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    static func angle(_ a: Double, _ b: Double, _ t: Double) -> Double {
        var d = (b - a).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
        return a + d * t
    }

    /// Punto tra la scena precedente e l'ultima; se il salto è troppo grande (rimessa, rientro) niente scivolata.
    static func point(_ prev: [Double]?, _ cur: [Double], _ t: Double, maxJump: Double) -> CGPoint {
        guard let prev, prev.count >= 2, hypot(cur[0] - prev[0], cur[1] - prev[1]) < maxJump else {
            return CGPoint(x: cur[0], y: cur[1])
        }
        return CGPoint(x: mix(prev[0], cur[0], t), y: mix(prev[1], cur[1], t))
    }
}

// Coriandoli e schegge: posizioni calcolate dal tempo, senza stato da aggiornare.
private func burst(_ ctx: GraphicsContext, at c: CGPoint, age: Double, life: Double, count: Int, speed: CGFloat,
                   colors: [Color], seed: UInt64, gravity: CGFloat = 0, size: CGFloat = 5) {
    guard age >= 0, age < life else { return }
    var rng = SplitMix(state: seed)
    let t = CGFloat(age)
    let fade = 1 - age / life
    for i in 0..<count {
        let ang = CGFloat(Double(rng.next() % 6283) / 1000)
        let v = speed * (0.4 + CGFloat(rng.next() % 600) / 1000)
        let x = c.x + cos(ang) * v * t
        let y = c.y + sin(ang) * v * t + gravity * t * t
        let sz = size * (0.6 + CGFloat(rng.next() % 800) / 1000)
        ctx.fill(Path(roundedRect: CGRect(x: x - sz / 2, y: y - sz / 2, width: sz, height: sz * 0.7), cornerRadius: 1.5),
                 with: .color(colors[i % colors.count].opacity(fade)))
    }
}

private func decodeFrame<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
    data.flatMap { try? JSONDecoder().decode(T.self, from: $0) }
}

// MARK: - Turbo Calcio

let soccerTeamColors: [Color] = [.blue, .orange]

struct SoccerField: View {
    let frame: SoccerFrame?
    let prev: SoccerFrame?
    let prevAt: Date
    let lastAt: Date
    let mySeat: Int?

    @State private var goalAt = Date.distantPast
    @State private var goalTeam = 0
    @State private var lastBallStep = CGVector.zero

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                scoreChip("Blu", frame?.s[0] ?? 0, .blue)
                scoreChip("Arancio", frame?.s[1] ?? 0, .orange)
                Spacer()
                Text(frame?.ot == true ? "Golden gol" : timeText(frame?.t ?? SoccerC.matchTime))
                    .monospacedDigit()
                    .foregroundStyle(frame?.ot == true ? Color.red : .primary)
            }
            .font(.headline)
            TimelineView(.animation) { tl in
                Canvas { ctx, size in
                    draw(ctx, size, tl.date)
                }
            }
            .aspectRatio(CGFloat(SoccerC.w / SoccerC.h), contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            if let seat = mySeat, let f = frame, seat < f.c.count {
                ProgressView(value: f.c[seat][3], total: 100) { Text("Turbo").font(.caption.bold()) }
                    .tint(.orange)
            }
        }
        .onChange(of: frame?.s ?? []) { old, new in
            guard old.count == 2, new.count == 2, new.reduce(0, +) > old.reduce(0, +) else { return }
            goalTeam = new[0] > old[0] ? 0 : 1
            goalAt = Date()
            if let seat = mySeat, SoccerEngine.team(seat) != goalTeam { Haptics.warning() } else { Haptics.success() }
        }
        .onChange(of: frame?.b ?? []) { _, b in
            // Vibrazione leggera quando la tua macchina colpisce la palla
            guard let f = frame, let p = prev, let seat = mySeat, seat < f.c.count, b.count >= 2, p.b.count >= 2 else { return }
            let step = CGVector(dx: b[0] - p.b[0], dy: b[1] - p.b[1])
            let change = hypot(step.dx - lastBallStep.dx, step.dy - lastBallStep.dy)
            lastBallStep = step
            if change > 5, hypot(f.c[seat][0] - b[0], f.c[seat][1] - b[1]) < SoccerC.carR + SoccerC.ballR + 14 { Haptics.tap() }
        }
    }

    private func scoreChip(_ name: String, _ n: Int, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Text(name).font(.subheadline.bold())
            Text("\(n)").font(.title3.weight(.heavy)).monospacedDigit()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10).padding(.vertical, 3)
        .background(Capsule().fill(color.gradient))
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ now: Date) {
        let k: CGFloat = size.width / CGFloat(SoccerC.w)
        // Prato a strisce con bordo scuro
        for i in 0..<9 {
            let rect = CGRect(x: 0, y: CGFloat(i) * 100 * k, width: size.width, height: 100 * k)
            ctx.fill(Path(rect), with: .color(i % 2 == 0 ? Color(red: 0.20, green: 0.60, blue: 0.29) : Color(red: 0.24, green: 0.66, blue: 0.33)))
        }
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .radialGradient(Gradient(colors: [.clear, .black.opacity(0.22)]), center: CGPoint(x: size.width / 2, y: size.height / 2),
                                       startRadius: size.width * 0.45, endRadius: size.height * 0.75))
        let line = GraphicsContext.Shading.color(.white.opacity(0.8))
        ctx.stroke(Path(roundedRect: CGRect(x: 3, y: 3, width: size.width - 6, height: size.height - 6), cornerRadius: 8), with: line, lineWidth: 3)
        ctx.stroke(Path { p in p.move(to: CGPoint(x: 0, y: size.height / 2)); p.addLine(to: CGPoint(x: size.width, y: size.height / 2)) }, with: line, lineWidth: 3)
        ctx.stroke(Path(ellipseIn: CGRect(x: size.width / 2 - 70 * k, y: size.height / 2 - 70 * k, width: 140 * k, height: 140 * k)), with: line, lineWidth: 3)
        ctx.fill(Path(ellipseIn: CGRect(x: size.width / 2 - 5, y: size.height / 2 - 5, width: 10, height: 10)), with: line)
        let gw = CGFloat(SoccerC.goalW) * k
        for (top, color) in [(true, Color.orange), (false, Color.blue)] {
            let y0: CGFloat = top ? 0 : size.height - 70 * k
            ctx.stroke(Path(CGRect(x: size.width / 2 - gw / 2, y: y0, width: gw, height: 70 * k)), with: line, lineWidth: 2)
            let arcY: CGFloat = top ? 70 * k : size.height - 70 * k
            ctx.stroke(Path { p in
                p.addArc(center: CGPoint(x: size.width / 2, y: arcY), radius: 50 * k,
                         startAngle: .degrees(top ? 0 : 180), endAngle: .degrees(top ? 180 : 360), clockwise: false)
            }, with: line, lineWidth: 2)
            // Rete
            let net = CGRect(x: size.width / 2 - gw / 2, y: top ? 0 : size.height - 12, width: gw, height: 12)
            ctx.fill(Path(net), with: .color(color.opacity(0.9)))
            var x = net.minX
            while x < net.maxX {
                ctx.fill(Path(CGRect(x: x, y: net.minY, width: 1, height: net.height)), with: .color(.white.opacity(0.5)))
                x += 8
            }
        }

        guard let f = frame else { return }
        let a = Smooth.alpha(now, prevAt, lastAt)
        let p = prev

        // Palla con scia
        let bp = Smooth.point(p?.b, f.b, a, maxJump: 120)
        let bc = CGPoint(x: bp.x * k, y: bp.y * k)
        let br = CGFloat(SoccerC.ballR) * k
        if let pb = p?.b, pb.count >= 2 {
            let vx = CGFloat(f.b[0] - pb[0]) * k, vy = CGFloat(f.b[1] - pb[1]) * k
            if hypot(vx, vy) > 3 && hypot(vx, vy) < 120 {
                for j in 1...4 {
                    let t = CGFloat(j) * 0.55
                    let r = br * (1 - CGFloat(j) * 0.16)
                    ctx.fill(Path(ellipseIn: CGRect(x: bc.x - vx * t - r, y: bc.y - vy * t - r, width: r * 2, height: r * 2)),
                             with: .color(.white.opacity(0.22 - Double(j) * 0.045)))
                }
            }
        }
        ctx.fill(Path(ellipseIn: CGRect(x: bc.x - br + 2, y: bc.y - br + 5, width: br * 2, height: br * 2)), with: .color(.black.opacity(0.25)))
        ctx.fill(Path(ellipseIn: CGRect(x: bc.x - br, y: bc.y - br, width: br * 2, height: br * 2)),
                 with: .radialGradient(Gradient(colors: [.white, Color(white: 0.78)]), center: CGPoint(x: bc.x - br * 0.3, y: bc.y - br * 0.3),
                                       startRadius: 0, endRadius: br * 1.4))
        ctx.stroke(Path(ellipseIn: CGRect(x: bc.x - br, y: bc.y - br, width: br * 2, height: br * 2)), with: .color(.black.opacity(0.55)), lineWidth: 1.5)
        let spin = CGFloat(bp.x + bp.y) / 18
        for j in 0..<3 {
            let ang = spin + CGFloat(j) * 2.094
            let px = bc.x + cos(ang) * br * 0.5, py = bc.y + sin(ang) * br * 0.5
            ctx.fill(Path(ellipseIn: CGRect(x: px - br * 0.22, y: py - br * 0.22, width: br * 0.44, height: br * 0.44)), with: .color(.black.opacity(0.7)))
        }

        // Macchine
        for (i, c) in f.c.enumerated() {
            let pc = p.flatMap { i < $0.c.count ? $0.c[i] : nil }
            let pos = Smooth.point(pc, c, a, maxJump: 120)
            let ang = pc.map { Smooth.angle($0[2], c[2], a) } ?? c[2]
            let boosting = (pc.map { c[3] < $0[3] - 0.01 } ?? false)
            var car = ctx
            car.translateBy(x: pos.x * k, y: pos.y * k)
            car.rotate(by: .radians(ang))
            let L = 46 * k, W = 28 * k
            let body = CGRect(x: -L / 2, y: -W / 2, width: L, height: W)
            let team = soccerTeamColors[SoccerEngine.team(i)]
            if boosting {
                let flick = CGFloat(0.75 + 0.25 * sin(now.timeIntervalSinceReferenceDate * 40 + Double(i)))
                let fl = L * 0.7 * flick
                car.fill(Path { q in
                    q.move(to: CGPoint(x: -L / 2, y: -W * 0.28))
                    q.addLine(to: CGPoint(x: -L / 2 - fl, y: 0))
                    q.addLine(to: CGPoint(x: -L / 2, y: W * 0.28))
                }, with: .linearGradient(Gradient(colors: [.yellow, .orange, .red.opacity(0)]),
                                         startPoint: CGPoint(x: -L / 2, y: 0), endPoint: CGPoint(x: -L / 2 - fl, y: 0)))
            }
            car.fill(Path(roundedRect: body.offsetBy(dx: 2, dy: 4), cornerRadius: 8), with: .color(.black.opacity(0.28)))
            // Ruote
            for wx in [-L * 0.32, L * 0.22] {
                for wy in [-W / 2 - 2, W / 2 - 4] {
                    car.fill(Path(roundedRect: CGRect(x: wx, y: wy, width: L * 0.2, height: 6), cornerRadius: 2), with: .color(.black.opacity(0.85)))
                }
            }
            if i == mySeat {
                car.stroke(Path(roundedRect: body.insetBy(dx: -5, dy: -5), cornerRadius: 11), with: .color(.yellow), lineWidth: 3)
            }
            car.fill(Path(roundedRect: body, cornerRadius: 8),
                     with: .linearGradient(Gradient(colors: [team.opacity(0.75), team]), startPoint: CGPoint(x: 0, y: -W / 2), endPoint: CGPoint(x: 0, y: W / 2)))
            car.fill(Path(roundedRect: CGRect(x: -L * 0.42, y: -W * 0.08, width: L * 0.84, height: W * 0.16), cornerRadius: 2), with: .color(.white.opacity(0.35)))
            car.fill(Path(roundedRect: CGRect(x: L * 0.05, y: -W * 0.34, width: L * 0.24, height: W * 0.68), cornerRadius: 4), with: .color(Color(red: 0.75, green: 0.9, blue: 1).opacity(0.95)))
            car.fill(Path(roundedRect: CGRect(x: -L * 0.36, y: -W * 0.3, width: L * 0.14, height: W * 0.6), cornerRadius: 3), with: .color(Color(red: 0.6, green: 0.8, blue: 0.95).opacity(0.8)))
            for hy in [-W * 0.36, W * 0.22] {
                car.fill(Path(ellipseIn: CGRect(x: L / 2 - 6, y: hy, width: 5, height: W * 0.14)), with: .color(.yellow))
            }
            car.stroke(Path(roundedRect: body, cornerRadius: 8), with: .color(.black.opacity(0.45)), lineWidth: 1.5)
        }

        // Gol: lampo del colore della squadra e coriandoli
        let age = now.timeIntervalSince(goalAt)
        if age < 1.8 {
            let color = soccerTeamColors[goalTeam]
            if age < 0.5 {
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color.opacity(0.35 * (1 - age / 0.5))))
            }
            // Gol dei Blu = porta in alto; degli Arancio = porta in basso
            let origin = CGPoint(x: size.width / 2, y: goalTeam == 0 ? 30 * k : size.height - 30 * k)
            burst(ctx, at: origin, age: age, life: 1.8, count: 60, speed: size.width * 0.75,
                  colors: [color, .white, .yellow, color.opacity(0.7)], seed: UInt64(goalAt.timeIntervalSince1970 * 10), gravity: size.height * 0.5, size: 8)
        }
        if let m = f.m { bigMessage(ctx, m, size) }
    }
}

// MARK: - Rissa in Arena

struct ArenaField: View {
    let frame: ArenaFrame?
    let prev: ArenaFrame?
    let prevAt: Date
    let lastAt: Date
    let mySeat: Int?
    let names: [String]

    @State private var hitAt: [Int: Date] = [:]
    @State private var koAt: [Int: Date] = [:]
    @State private var koPos: [Int: CGPoint] = [:]

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                if let f = frame {
                    ForEach(Array(f.p.enumerated()), id: \.offset) { i, p in
                        HStack(spacing: 4) {
                            Text(i < names.count ? String(names[i].prefix(6)) : "G\(i + 1)").font(.caption.bold()).lineLimit(1)
                            Text("\(Int(p[6]))").font(.subheadline.weight(.heavy)).monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(playerColor(i).gradient))
                        .overlay(Capsule().stroke(Color.yellow, lineWidth: i == mySeat ? 2 : 0))
                    }
                }
                Spacer(minLength: 0)
                Text(timeText(frame?.t ?? ArenaC.matchTime)).monospacedDigit().font(.headline)
            }
            TimelineView(.animation) { tl in
                Canvas { ctx, size in draw(ctx, size, tl.date) }
            }
            .aspectRatio(CGFloat(ArenaC.w / ArenaC.h), contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            if let seat = mySeat, let f = frame, seat < f.p.count {
                let p = f.p[seat]
                HStack(spacing: 8) {
                    HStack(spacing: 3) {
                        ForEach(0..<3, id: \.self) { j in
                            Capsule().fill(Double(j) < p[4].rounded(.down) ? Color.orange : Color.secondary.opacity(0.3))
                                .frame(width: 18, height: 8)
                        }
                    }
                    Text(p[3] > 0 ? "Colpi" : "KO! Rientri tra poco…").font(.caption.bold())
                    ProgressView(value: p[5], total: 100) { EmptyView() }.tint(.purple)
                    Text(p[5] >= 100 ? "Super pronto!" : "Super").font(.caption.bold())
                        .foregroundStyle(p[5] >= 100 ? Color.purple : .primary)
                }
            }
        }
        .onChange(of: frame?.p.map { [$0[2], $0[3], $0[6]] } ?? []) { old, new in
            guard old.count == new.count else { return }
            let now = Date()
            for i in new.indices {
                if new[i][0] < old[i][0] - 0.5 && new[i][1] > 0 {
                    hitAt[i] = now
                    if i == mySeat { Haptics.tap() }
                }
                if old[i][1] > 0 && new[i][1] == 0, let f = frame, i < f.p.count {
                    koAt[i] = now
                    koPos[i] = CGPoint(x: f.p[i][0], y: f.p[i][1])
                    if i == mySeat { Haptics.warning() }
                }
                if i == mySeat && new[i][2] > old[i][2] { Haptics.success() }
            }
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ now: Date) {
        let k: CGFloat = size.width / CGFloat(ArenaC.w)
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [Color(red: 0.88, green: 0.80, blue: 0.62), Color(red: 0.80, green: 0.70, blue: 0.52)]),
                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        for x in stride(from: 0.0, to: ArenaC.w, by: 60) {
            for y in stride(from: 0.0, to: ArenaC.h, by: 60) where (Int(x / 60) + Int(y / 60)) % 2 == 0 {
                ctx.fill(Path(CGRect(x: CGFloat(x) * k, y: CGFloat(y) * k, width: 60 * k, height: 60 * k)), with: .color(.black.opacity(0.045)))
            }
        }
        // Erba ai bordi dei blocchi e blocchi in pietra
        for b in ArenaC.blocks {
            let r = CGRect(x: CGFloat(b.x) * k, y: CGFloat(b.y) * k, width: CGFloat(b.w) * k, height: CGFloat(b.h) * k)
            ctx.fill(Path(roundedRect: r.insetBy(dx: -5, dy: -5), cornerRadius: 10), with: .color(Color(red: 0.42, green: 0.62, blue: 0.30).opacity(0.55)))
            ctx.fill(Path(roundedRect: r.offsetBy(dx: 0, dy: 5), cornerRadius: 7), with: .color(.black.opacity(0.28)))
            ctx.fill(Path(roundedRect: r, cornerRadius: 7),
                     with: .linearGradient(Gradient(colors: [Color(red: 0.58, green: 0.53, blue: 0.48), Color(red: 0.40, green: 0.36, blue: 0.33)]),
                                           startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.minX, y: r.maxY)))
            ctx.stroke(Path(roundedRect: r, cornerRadius: 7), with: .color(.black.opacity(0.35)), lineWidth: 2)
            ctx.fill(Path(roundedRect: CGRect(x: r.minX + 4, y: r.minY + 3, width: r.width - 8, height: 3), cornerRadius: 1.5), with: .color(.white.opacity(0.25)))
        }
        guard let f = frame else { return }
        let a = Smooth.alpha(now, prevAt, lastAt)
        let back = (1 - a) * Smooth.interval(prevAt, lastAt)

        // Proiettili con scia (si muovono in linea retta: si disegnano lungo la loro velocità)
        for b in f.b {
            let vx = b.count >= 5 ? b[3] : 0, vy = b.count >= 5 ? b[4] : 0
            let c = CGPoint(x: CGFloat(b[0] - vx * back) * k, y: CGFloat(b[1] - vy * back) * k)
            let tail = CGPoint(x: c.x - CGFloat(vx) * 0.045 * k, y: c.y - CGFloat(vy) * 0.045 * k)
            let color = playerColor(Int(b[2]))
            ctx.stroke(Path { p in p.move(to: tail); p.addLine(to: c) },
                       with: .linearGradient(Gradient(colors: [color.opacity(0), color.opacity(0.8)]), startPoint: tail, endPoint: c),
                       style: StrokeStyle(lineWidth: 6, lineCap: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 5.5, y: c.y - 5.5, width: 11, height: 11)), with: .color(color))
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 5.5, y: c.y - 5.5, width: 11, height: 11)), with: .color(.white), lineWidth: 2)
        }

        let pulse = 0.5 + 0.5 * sin(now.timeIntervalSinceReferenceDate * 6)
        for (i, p) in f.p.enumerated() where p[3] > 0 {
            let pp = prev.flatMap { i < $0.p.count && $0.p[i][3] > 0 ? $0.p[i] : nil }
            let pos = Smooth.point(pp, p, a, maxJump: 80)
            let face = pp.map { Smooth.angle($0[7], p[7], a) } ?? p[7]
            let c = CGPoint(x: pos.x * k, y: pos.y * k)
            let r = CGFloat(ArenaC.r) * k
            let color = playerColor(i)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 0.4 + r, width: r * 2, height: r * 0.8)), with: .color(.black.opacity(0.25)))
            if i == mySeat {
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r - 6, y: c.y - r - 6, width: r * 2 + 12, height: r * 2 + 12)), with: .color(.yellow), lineWidth: 3)
            }
            if p[5] >= 100 {
                let g = r + 10 + CGFloat(pulse) * 4
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - g, y: c.y - g, width: g * 2, height: g * 2)), with: .color(.purple.opacity(0.18 + 0.12 * pulse)))
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - g, y: c.y - g, width: g * 2, height: g * 2)), with: .color(.purple), lineWidth: 2)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                     with: .radialGradient(Gradient(colors: [color.opacity(0.75), color]), center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.4),
                                           startRadius: 0, endRadius: r * 1.3))
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(.black.opacity(0.5)), lineWidth: 2)
            // Colpito: lampo bianco
            if let h = hitAt[i] {
                let age = now.timeIntervalSince(h)
                if age < 0.18 {
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.75 * (1 - age / 0.18))))
                }
            }
            // Occhi che guardano nella direzione di marcia
            let fx = CGFloat(cos(face)), fy = CGFloat(sin(face))
            for side in [CGFloat(-1), CGFloat(1)] {
                let ex = c.x + (fx * 0.35 - fy * 0.38 * side) * r
                let ey = c.y + (fy * 0.35 + fx * 0.38 * side) * r
                ctx.fill(Path(ellipseIn: CGRect(x: ex - r * 0.22, y: ey - r * 0.22, width: r * 0.44, height: r * 0.44)), with: .color(.white))
                ctx.fill(Path(ellipseIn: CGRect(x: ex + fx * r * 0.08 - r * 0.1, y: ey + fy * r * 0.08 - r * 0.1, width: r * 0.2, height: r * 0.2)), with: .color(.black))
            }
            // Barra della vita
            let barW = r * 2.2
            let barY = c.y - r - 14 < 4 ? c.y + r + 8 : c.y - r - 14
            let barRect = CGRect(x: c.x - barW / 2, y: barY, width: barW, height: 6)
            ctx.fill(Path(roundedRect: barRect.insetBy(dx: -1, dy: -1), cornerRadius: 3.5), with: .color(.black.opacity(0.5)))
            ctx.fill(Path(roundedRect: CGRect(x: barRect.minX, y: barRect.minY, width: barW * CGFloat(max(0, p[2])) / 100, height: 6), cornerRadius: 3),
                     with: .color(p[2] > 60 ? .green : p[2] > 30 ? .yellow : .red))
            let label = i < names.count ? String(names[i].prefix(8)) : "G\(i + 1)"
            ctx.draw(Text(label).font(.system(size: 11, weight: .bold)).foregroundColor(.black.opacity(0.75)),
                     at: CGPoint(x: c.x, y: c.y - r - 24 < 8 ? c.y + r + 22 : c.y - r - 24))
        }
        // KO: schegge e scritta che sale
        for (i, t) in koAt {
            let age = now.timeIntervalSince(t)
            guard age < 0.9, let pos = koPos[i] else { continue }
            let c = CGPoint(x: pos.x * k, y: pos.y * k)
            burst(ctx, at: c, age: age, life: 0.9, count: 22, speed: 160 * k, colors: [playerColor(i), .white, .black.opacity(0.6)],
                  seed: UInt64(i + 1) &* 977 &+ UInt64(t.timeIntervalSince1970 * 10), size: 7)
            ctx.draw(Text("KO!").font(.system(size: 22, weight: .heavy)).foregroundColor(.red.opacity(1 - age / 0.9)),
                     at: CGPoint(x: c.x, y: c.y - 20 - CGFloat(age) * 40))
        }
        if let m = f.m { bigMessage(ctx, m, size) }
    }
}

// MARK: - Scie di luce

struct TrailsField: View {
    let frame: TrailsFrame?
    let prev: TrailsFrame?
    let prevAt: Date
    let lastAt: Date
    let mySeat: Int?
    let names: [String]

    @State private var crashAt: [Int: Date] = [:]

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                if let f = frame {
                    ForEach(Array(f.w.enumerated()), id: \.offset) { i, w in
                        HStack(spacing: 4) {
                            Text(i < names.count ? String(names[i].prefix(6)) : "G\(i + 1)").font(.caption.bold()).lineLimit(1)
                            Text("\(w)").font(.subheadline.weight(.heavy)).monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(playerColor(i).gradient))
                        .overlay(Capsule().stroke(Color.yellow, lineWidth: i == mySeat ? 2 : 0))
                    }
                }
                Spacer(minLength: 0)
                Text("primo a \(TrailsC.winsNeeded)").font(.caption).foregroundStyle(.secondary)
            }
            TimelineView(.animation) { tl in
                Canvas { ctx, size in draw(ctx, size, tl.date) }
            }
            .aspectRatio(CGFloat(TrailsC.cols) / CGFloat(TrailsC.rows), contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .onChange(of: frame?.h.map { $0[2] } ?? []) { old, new in
            guard old.count == new.count else { return }
            for i in new.indices where old[i] == 1 && new[i] == 0 {
                crashAt[i] = Date()
                if i == mySeat { Haptics.thump() }
            }
        }
        .onChange(of: frame?.m) { _, m in
            guard m == "ROUND", let w = frame?.rw else { return }
            if w == mySeat { Haptics.success() }
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ now: Date) {
        let cell = size.width / CGFloat(TrailsC.cols)
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [Color(red: 0.04, green: 0.05, blue: 0.14), Color(red: 0.08, green: 0.03, blue: 0.16)]),
                                       startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
        var grid = Path()
        for x in 0...TrailsC.cols { grid.addRect(CGRect(x: CGFloat(x) * cell, y: 0, width: 0.6, height: size.height)) }
        for y in 0...TrailsC.rows { grid.addRect(CGRect(x: 0, y: CGFloat(y) * cell, width: size.width, height: 0.6)) }
        ctx.fill(grid, with: .color(Color.cyan.opacity(0.08)))
        guard let f = frame else { return }
        let a = Smooth.alpha(now, prevAt, lastAt)

        // Teste che scivolano dalla casella precedente all'ultima
        var heads: [Int: CGPoint] = [:]
        var skip = Set<Int>()
        for (i, h) in f.h.enumerated() {
            var pos = CGPoint(x: CGFloat(h[0]), y: CGFloat(h[1]))
            if h[2] == 1, let p = prev, i < p.h.count, abs(p.h[i][0] - h[0]) + abs(p.h[i][1] - h[1]) == 1 {
                pos = CGPoint(x: CGFloat(Smooth.mix(Double(p.h[i][0]), Double(h[0]), a)),
                              y: CGFloat(Smooth.mix(Double(p.h[i][1]), Double(h[1]), a)))
                skip.insert(h[1] * TrailsC.cols + h[0])
            }
            heads[i] = pos
        }
        // Scie: un tracciato per colore (veloce anche a 120 immagini al secondo). Ogni casella è
        // un quadrato con un ponte verso la casella vicina dello stesso colore: una striscia continua.
        let cells = Array(f.g.utf8)
        let m = cell * 0.2
        var paths: [Int: Path] = [:]
        for idx in cells.indices where cells[idx] != UInt8(ascii: ".") && !skip.contains(idx) {
            let owner = Int(cells[idx]) - 48
            guard owner >= 0 && owner < 10 else { continue }
            let x = CGFloat(idx % TrailsC.cols) * cell, y = CGFloat(idx / TrailsC.cols) * cell
            var path = paths[owner] ?? Path()
            path.addRect(CGRect(x: x + m, y: y + m, width: cell - 2 * m, height: cell - 2 * m))
            let right = idx + 1, down = idx + TrailsC.cols
            if (idx + 1) % TrailsC.cols != 0, right < cells.count, cells[right] == cells[idx], !skip.contains(right) {
                path.addRect(CGRect(x: x + cell - m, y: y + m, width: 2 * m, height: cell - 2 * m))
            }
            if down < cells.count, cells[down] == cells[idx], !skip.contains(down) {
                path.addRect(CGRect(x: x + m, y: y + cell - m, width: cell - 2 * m, height: 2 * m))
            }
            paths[owner] = path
        }
        // Pezzo di scia tra la casella precedente e la testa
        for (i, h) in f.h.enumerated() where h[2] == 1 {
            guard let pos = heads[i], let p = prev, i < p.h.count else { continue }
            let from = CGPoint(x: CGFloat(p.h[i][0]), y: CGFloat(p.h[i][1]))
            let r = CGRect(x: min(from.x, pos.x) * cell + m, y: min(from.y, pos.y) * cell + m,
                           width: abs(from.x - pos.x) * cell + cell - 2 * m, height: abs(from.y - pos.y) * cell + cell - 2 * m)
            paths[i, default: Path()].addRect(r)
        }
        for (owner, path) in paths {
            let color = playerColor(owner)
            ctx.stroke(path, with: .color(color.opacity(0.22)), lineWidth: cell * 0.5)   // alone luminoso
            ctx.fill(path, with: .color(color))
            ctx.fill(path, with: .color(.white.opacity(0.18)))
        }
        // Teste luminose
        for (i, h) in f.h.enumerated() {
            guard let pos = heads[i] else { continue }
            let c = CGPoint(x: pos.x * cell + cell / 2, y: pos.y * cell + cell / 2)
            let color = playerColor(i)
            if h[2] == 1 {
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - cell * 1.6, y: c.y - cell * 1.6, width: cell * 3.2, height: cell * 3.2)),
                         with: .radialGradient(Gradient(colors: [color.opacity(0.55), color.opacity(0)]), center: c, startRadius: 0, endRadius: cell * 1.6))
            }
            let rect = CGRect(x: c.x - cell / 2 - 2, y: c.y - cell / 2 - 2, width: cell + 4, height: cell + 4)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(h[2] == 1 ? .white : .gray))
            ctx.stroke(Path(roundedRect: rect, cornerRadius: 4), with: .color(color), lineWidth: i == mySeat ? 3 : 1.5)
            if let t = crashAt[i] {
                burst(ctx, at: c, age: now.timeIntervalSince(t), life: 0.8, count: 26, speed: cell * 9,
                      colors: [color, .white, .yellow], seed: UInt64(i + 7) &* 131 &+ UInt64(t.timeIntervalSince1970 * 10), size: cell * 0.5)
            }
        }
        if let m = f.m {
            if m == "ROUND", let w = f.rw {
                bigMessage(ctx, "Round a \(w < names.count ? names[w] : "G\(w + 1)")!", size)
            } else {
                bigMessage(ctx, m, size)
            }
        }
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
