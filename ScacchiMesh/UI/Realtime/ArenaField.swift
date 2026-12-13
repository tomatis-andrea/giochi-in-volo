import SwiftUI

// Rissa in Arena: il campo, disegnato dalle scene dell'host.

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
                        ScoreChip(name: shortName(names, i), score: Int(p[6]), color: Palette.player(i), isMe: i == mySeat)
                    }
                }
                Spacer(minLength: 0)
                Text(clockText(frame?.t ?? ArenaC.matchTime, roundUp: true)).monospacedDigit().font(.headline)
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
            let color = Palette.player(Int(b[2]))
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
            let color = Palette.player(i)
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
            burst(ctx, at: c, age: age, life: 0.9, count: 22, speed: 160 * k, colors: [Palette.player(i), .white, .black.opacity(0.6)],
                  seed: UInt64(i + 1) &* 977 &+ UInt64(t.timeIntervalSince1970 * 10), size: 7)
            ctx.draw(Text("KO!").font(.system(size: 22, weight: .heavy)).foregroundColor(.red.opacity(1 - age / 0.9)),
                     at: CGPoint(x: c.x, y: c.y - 20 - CGFloat(age) * 40))
        }
        if let m = f.m { bigMessage(ctx, m, size) }
    }
}
