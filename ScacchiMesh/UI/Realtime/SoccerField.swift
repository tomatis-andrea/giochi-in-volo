import SwiftUI

// Turbo Calcio: il campo, disegnato dalle scene dell'host.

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
                ScoreChip(name: "Blu", score: frame?.s[0] ?? 0, color: Palette.teams[0], large: true)
                ScoreChip(name: "Arancio", score: frame?.s[1] ?? 0, color: Palette.teams[1], large: true)
                Spacer()
                Text(frame?.ot == true ? "Golden gol" : clockText(frame?.t ?? SoccerC.matchTime, roundUp: true))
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
            let team = Palette.teams[SoccerEngine.team(i)]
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
            let color = Palette.teams[goalTeam]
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
