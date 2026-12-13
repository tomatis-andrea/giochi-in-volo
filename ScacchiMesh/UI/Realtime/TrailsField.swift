import SwiftUI

// Scie di luce: il campo, disegnato dalle scene dell'host.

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
                        ScoreChip(name: shortName(names, i), score: w, color: Palette.player(i), isMe: i == mySeat)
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
            let color = Palette.player(owner)
            ctx.stroke(path, with: .color(color.opacity(0.22)), lineWidth: cell * 0.5)   // alone luminoso
            ctx.fill(path, with: .color(color))
            ctx.fill(path, with: .color(.white.opacity(0.18)))
        }
        // Teste luminose
        for (i, h) in f.h.enumerated() {
            guard let pos = heads[i] else { continue }
            let c = CGPoint(x: pos.x * cell + cell / 2, y: pos.y * cell + cell / 2)
            let color = Palette.player(i)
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
