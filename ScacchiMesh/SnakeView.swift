import SwiftUI

// Colori dei serpenti: le persone hanno il colore del loro posto, il computer gli altri.
private let extraSnakeColors: [Color] = [.teal, .yellow, .mint, .cyan, .indigo, .brown]
func snakeColor(_ i: Int) -> Color { i < playerColors.count ? playerColors[i] : extraSnakeColors[(i - playerColors.count) % extraSnakeColors.count] }

private let foodColors: [Color] = [
    Color(red: 1.0, green: 0.35, blue: 0.45), Color(red: 1.0, green: 0.75, blue: 0.2), Color(red: 0.4, green: 1.0, blue: 0.5),
    Color(red: 0.35, green: 0.8, blue: 1.0), Color(red: 0.75, green: 0.5, blue: 1.0), Color(red: 1.0, green: 0.5, blue: 0.95),
]

// Copia locale del mondo, ricostruita dalle scene dell'host. Le scene portano solo le teste:
// i corpi si ridisegnano seguendo la strada fatta dalle teste (come fa l'host).
final class SnakeWorld {
    struct S: Equatable {
        var x: Double, y: Double, a: Double, len: Double
        var alive: Bool, boost: Bool
        var gen: Int, kills: Int
        var best: Double
    }
    struct Effect { var x: Double; var y: Double; var color: Int; var at: Date; var kind: Int }   // 0 = fuori, 1 = rinascita
    struct Eaten { var x: Double; var y: Double; var v: Int; var color: Int; var snake: Int; var at: Date }

    private(set) var cur: [S] = []
    private(set) var prev: [S] = []
    private(set) var curAt = Date.distantPast
    private(set) var prevAt = Date.distantPast
    private(set) var trails: [[CGPoint]] = []
    private(set) var odometer: [Double] = []
    private(set) var prevOdometer: [Double] = []
    private(set) var foodX = [Int](repeating: 0, count: SnakeC.foodSlots)
    private(set) var foodY = [Int](repeating: 0, count: SnakeC.foodSlots)
    private(set) var foodV = [Int](repeating: 0, count: SnakeC.foodSlots)
    private(set) var eaten: [Eaten] = []
    private(set) var effects: [Effect] = []
    private(set) var time = SnakeC.matchTime
    private(set) var message: String? = nil
    var camera = CGPoint.zero
    var view: Double = 0
    private var lastData: Data?

    func reset() {
        cur = []; prev = []; trails = []; odometer = []; prevOdometer = []
        foodV = [Int](repeating: 0, count: SnakeC.foodSlots)
        eaten = []; effects = []; lastData = nil
    }

    func ingest(_ data: Data?, now: Date = Date()) {
        guard let data else { reset(); return }
        if data == lastData { return }
        lastData = data
        guard let f = try? JSONDecoder().decode(SnakeFrame.self, from: data) else { return }
        let list = f.s.compactMap { v -> S? in
            guard v.count >= 9 else { return nil }
            return S(x: v[0], y: v[1], a: v[2], len: v[3], alive: v[4] > 0, boost: v[5] > 0, gen: Int(v[6]), kills: Int(v[7]), best: v[8])
        }
        prev = cur
        prevAt = curAt
        cur = list
        curAt = now
        time = f.t
        message = f.m
        if trails.count != list.count {
            trails = Array(repeating: [], count: list.count)
            odometer = Array(repeating: 0, count: list.count)
        }
        prevOdometer = odometer
        for (i, s) in list.enumerated() {
            let old: S? = i < prev.count ? prev[i] : nil
            if !s.alive {
                if let old, old.alive { effects.append(Effect(x: old.x, y: old.y, color: i, at: now, kind: 0)) }
                trails[i] = []
                continue
            }
            if old == nil || old?.gen != s.gen || old?.alive == false {
                trails[i] = SnakeWorld.straightTail(s)
                if old != nil { effects.append(Effect(x: s.x, y: s.y, color: i, at: now, kind: 1)) }
            } else if let old {
                odometer[i] += hypot(s.x - old.x, s.y - old.y)
            }
            let head = CGPoint(x: s.x, y: s.y)
            if let first = trails[i].first {
                if hypot(head.x - first.x, head.y - first.y) >= 3 { trails[i].insert(head, at: 0) }
            } else {
                trails[i].insert(head, at: 0)
            }
            SnakeWorld.trim(&trails[i], to: SnakeC.bodyLength(s.len) + 30)
        }
        for e in f.f where e.count >= 4 {
            let k = e[0]
            guard k >= 0 && k < SnakeC.foodSlots else { continue }
            if foodV[k] > 0 && (e[3] == 0 || e[1] != foodX[k] || e[2] != foodY[k]) {
                // Mangiata: vola dentro la bocca del serpente più vicino
                var who = -1
                var bestD = 100.0
                for (i, s) in list.enumerated() where s.alive {
                    let d = hypot(Double(foodX[k]) - s.x, Double(foodY[k]) - s.y)
                    if d < bestD { bestD = d; who = i }
                }
                if who >= 0 {
                    eaten.append(Eaten(x: Double(foodX[k]), y: Double(foodY[k]), v: foodV[k], color: k % foodColors.count, snake: who, at: now))
                }
            }
            foodX[k] = e[1]
            foodY[k] = e[2]
            foodV[k] = e[3]
        }
        eaten.removeAll { now.timeIntervalSince($0.at) > 0.3 }
        effects.removeAll { now.timeIntervalSince($0.at) > 1 }
    }

    static func straightTail(_ s: S) -> [CGPoint] {
        var out: [CGPoint] = []
        var d = 0.0
        while d <= SnakeC.bodyLength(s.len) {
            out.append(CGPoint(x: s.x - cos(s.a) * d, y: s.y - sin(s.a) * d))
            d += SnakeC.spacing
        }
        return out
    }

    static func trim(_ pts: inout [CGPoint], to length: Double) {
        guard pts.count > 1 else { return }
        var acc = 0.0
        for k in 1..<pts.count {
            acc += Double(hypot(pts[k].x - pts[k - 1].x, pts[k].y - pts[k - 1].y))
            if acc > length {
                pts.removeSubrange((k + 1)...)
                return
            }
        }
    }

    /// Posizione della testa tra la scena precedente e l'ultima.
    func head(_ i: Int, _ t: Double) -> (p: CGPoint, a: Double)? {
        guard i < cur.count, cur[i].alive else { return nil }
        let c = cur[i]
        if i < prev.count, prev[i].alive, prev[i].gen == c.gen, hypot(prev[i].x - c.x, prev[i].y - c.y) < 60 {
            let p = prev[i]
            return (CGPoint(x: Smooth.mix(p.x, c.x, t), y: Smooth.mix(p.y, c.y, t)), Smooth.angle(p.a, c.a, t))
        }
        return (CGPoint(x: c.x, y: c.y), c.a)
    }

    func distance(_ i: Int, _ t: Double) -> Double {
        guard i < odometer.count else { return 0 }
        let p = i < prevOdometer.count ? prevOdometer[i] : odometer[i]
        return Smooth.mix(p, odometer[i], t)
    }

    /// Punti del corpo a partire dalla testa disegnata (i punti più avanti della testa si saltano).
    func body(_ i: Int, head: CGPoint) -> [CGPoint] {
        guard i < trails.count, i < cur.count else { return [head] }
        let c = CGPoint(x: cur[i].x, y: cur[i].y)
        let ahead = hypot(head.x - c.x, head.y - c.y)
        var out = [head]
        var acc = 0.0
        let maxLen = SnakeC.bodyLength(cur[i].len)
        for p in trails[i] {
            if hypot(p.x - c.x, p.y - c.y) <= ahead + 0.01 { continue }
            let last = out[out.count - 1]
            acc += Double(hypot(p.x - last.x, p.y - last.y))
            out.append(p)
            if acc > maxLen { break }
        }
        return out
    }

    /// Chi è più lungo adesso (per la corona e per chi guarda senza giocare).
    var leader: Int? {
        cur.indices.filter { cur[$0].alive }.max { cur[$0].len < cur[$1].len }
    }
}

struct SnakeField: View {
    @ObservedObject var feed: RTFeed
    let mySeat: Int?
    let names: [String]

    @State private var world = SnakeWorld()
    @State private var lastKills = 0
    @State private var wasAlive = true

    private func name(_ i: Int) -> String { SnakeC.name(i, humans: max(1, names.count), names: names) }

    var body: some View {
        ZStack {
            TimelineView(.animation) { tl in
                Canvas { ctx, size in draw(ctx, size, tl.date) }
            }
            hud
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .onReceive(feed.$frame) { data in
            world.ingest(data)
            guard let me = mySeat, me < world.cur.count else { return }
            let s = world.cur[me]
            if s.kills > lastKills { Haptics.success() }
            if wasAlive && !s.alive { Haptics.warning() }
            lastKills = s.kills
            wasAlive = s.alive
        }
    }

    // MARK: Scritte sopra il campo

    private var hud: some View {
        let cur = world.cur
        let ranking = cur.indices.sorted { (cur[$0].alive ? cur[$0].len : 0) > (cur[$1].alive ? cur[$1].len : 0) }
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                if let me = mySeat, me < cur.count {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(Int(cur[me].alive ? cur[me].len : 0))")
                            .font(.system(size: 30, weight: .heavy, design: .rounded)).monospacedDigit()
                        Text("#\((ranking.firstIndex(of: me) ?? 0) + 1) di \(cur.count) · record \(Int(cur[me].best))")
                            .font(.caption2.bold()).opacity(0.85)
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 2)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(clock(world.time))
                        .font(.subheadline.weight(.heavy)).monospacedDigit()
                        .foregroundStyle(world.time < 15 ? Color.red : .white)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(.black.opacity(0.35)))
                    ForEach(Array(ranking.prefix(5).enumerated()), id: \.element) { pos, i in
                        HStack(spacing: 4) {
                            Text(pos == 0 ? "👑" : "\(pos + 1).").font(.caption2.bold()).frame(width: 18, alignment: .trailing)
                            Circle().fill(snakeColor(i)).frame(width: 8, height: 8)
                            Text(i == mySeat ? "Tu" : name(i)).font(.caption2.bold()).lineLimit(1)
                            Text(cur[i].alive ? "\(Int(cur[i].len))" : "—").font(.caption2.monospacedDigit()).frame(minWidth: 26, alignment: .trailing)
                        }
                        .foregroundStyle(i == mySeat ? Color.yellow : .white)
                    }
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.28)))
            }
            Spacer(minLength: 0)
            if let m = world.message {
                Text(m)
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(Capsule().fill(.black.opacity(0.45)))
                    .shadow(color: .purple.opacity(0.6), radius: 12)
            } else if let me = mySeat, me < cur.count, !cur[me].alive {
                VStack(spacing: 4) {
                    Text("Sei fuori!").font(.system(size: 28, weight: .heavy, design: .rounded))
                    Text("Rinasci tra poco: il tuo record resta.").font(.subheadline)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 22).padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 18).fill(.black.opacity(0.5)))
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                minimap.frame(width: 86, height: 86)
            }
        }
        .padding(10)
        .allowsHitTesting(false)
    }

    private var minimap: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            ctx.fill(Path(ellipseIn: CGRect(x: 0, y: 0, width: r * 2, height: r * 2)), with: .color(.black.opacity(0.4)))
            ctx.stroke(Path(ellipseIn: CGRect(x: 1, y: 1, width: r * 2 - 2, height: r * 2 - 2)), with: .color(.white.opacity(0.4)), lineWidth: 1.5)
            let k = r / CGFloat(SnakeC.radius)
            for (i, s) in world.cur.enumerated() where s.alive {
                let p = CGPoint(x: c.x + CGFloat(s.x) * k, y: c.y + CGFloat(s.y) * k)
                let d: CGFloat = i == mySeat ? 7 : 4 + CGFloat(min(4, s.len / 100))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)), with: .color(snakeColor(i)))
                if i == mySeat {
                    ctx.stroke(Path(ellipseIn: CGRect(x: p.x - d / 2 - 1.5, y: p.y - d / 2 - 1.5, width: d + 3, height: d + 3)), with: .color(.white), lineWidth: 1.5)
                }
            }
        }
    }

    private func clock(_ t: Double) -> String {
        let s = max(0, Int(t.rounded(.up)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: Disegno del mondo

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ now: Date) {
        let w = world
        let t = Smooth.alpha(now, w.prevAt, w.curAt)
        let clockT = now.timeIntervalSinceReferenceDate

        // Telecamera: segue la tua testa (o il più lungo, se guardi) e allarga la vista mentre cresci
        var followLen = SnakeC.startLength
        if let me = mySeat, let h = w.head(me, t) {
            w.camera = h.p
            followLen = w.cur[me].len
        } else if mySeat == nil, let lead = w.leader, let h = w.head(lead, t) {
            w.camera = h.p
            followLen = w.cur[lead].len
        }
        let wantView = 480 + min(followLen, 900) * 0.45
        w.view = w.view <= 0 ? wantView : w.view + (wantView - w.view) * 0.04
        let scale = size.width / CGFloat(w.view)
        let cam = w.camera
        let mid = CGPoint(x: size.width / 2, y: size.height / 2)
        func screen(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: (CGFloat(x) - cam.x) * scale + mid.x, y: (CGFloat(y) - cam.y) * scale + mid.y)
        }
        let halfW = Double(size.width / 2 / scale) + 40, halfH = Double(size.height / 2 / scale) + 40

        // Spazio profondo, nebulose e stelle che scorrono più lente (profondità)
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [Color(red: 0.02, green: 0.03, blue: 0.10), Color(red: 0.09, green: 0.03, blue: 0.18)]),
                                       startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
        let nebulae: [(Double, Double, Color)] = [(-650, -450, .purple), (750, 450, .blue), (-150, 950, .pink), (500, -900, .teal)]
        for (nx, ny, color) in nebulae {
            let c = screen(nx, ny)
            let r = 1000 * scale
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                     with: .radialGradient(Gradient(colors: [color.opacity(0.20), color.opacity(0)]), center: c, startRadius: 0, endRadius: r))
        }
        stars(ctx, size, cam: cam, scale: scale, depth: 0.3, tile: 380, count: 12, dot: 1.1, opacity: 0.55, seed: 1)
        stars(ctx, size, cam: cam, scale: scale, depth: 0.6, tile: 330, count: 7, dot: 1.7, opacity: 0.85, seed: 2)

        // Puntini fissi nell'arena: fanno sentire la velocità
        var dots = Path()
        let step = 80.0
        let gx0 = ((Double(cam.x) - halfW) / step).rounded(.down) * step
        let gy0 = ((Double(cam.y) - halfH) / step).rounded(.down) * step
        var gx = gx0
        while gx < Double(cam.x) + halfW {
            var gy = gy0
            while gy < Double(cam.y) + halfH {
                if gx * gx + gy * gy < SnakeC.radius * SnakeC.radius {
                    let p = screen(gx, gy)
                    dots.addEllipse(in: CGRect(x: p.x - 1.3, y: p.y - 1.3, width: 2.6, height: 2.6))
                }
                gy += step
            }
            gx += step
        }
        ctx.fill(dots, with: .color(.white.opacity(0.13)))

        // Bordo dell'arena: anello rosso che pulsa, fuori tutto più scuro
        let c0 = screen(0, 0)
        let R = CGFloat(SnakeC.radius) * scale
        let ring = CGRect(x: c0.x - R, y: c0.y - R, width: R * 2, height: R * 2)
        var outside = Path(CGRect(origin: .zero, size: size).insetBy(dx: -20, dy: -20))
        outside.addEllipse(in: ring)
        ctx.fill(outside, with: .color(.black.opacity(0.6)), style: FillStyle(eoFill: true))
        let pulse = 0.5 + 0.5 * sin(clockT * 3)
        ctx.stroke(Path(ellipseIn: ring), with: .color(.red.opacity(0.18 + 0.14 * pulse)), lineWidth: 26 * scale + 8)
        ctx.stroke(Path(ellipseIn: ring), with: .color(Color(red: 1, green: 0.35, blue: 0.45)), lineWidth: 3)

        // Palline: un tracciato per colore (veloce anche con centinaia di palline)
        var glows = Array(repeating: Path(), count: foodColors.count)
        var cores = Array(repeating: Path(), count: foodColors.count)
        var shine = Path()
        for k in 0..<SnakeC.foodSlots where w.foodV[k] > 0 {
            let fx = Double(w.foodX[k]), fy = Double(w.foodY[k])
            if abs(fx - Double(cam.x)) > halfW || abs(fy - Double(cam.y)) > halfH { continue }
            let p = screen(fx, fy)
            let pul = 1 + 0.16 * CGFloat(sin(clockT * 3.2 + Double(k)))
            let r = (4.5 + CGFloat(w.foodV[k]) * 1.5) * scale * pul
            let ci = k % foodColors.count
            glows[ci].addEllipse(in: CGRect(x: p.x - r * 2.4, y: p.y - r * 2.4, width: r * 4.8, height: r * 4.8))
            cores[ci].addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            shine.addEllipse(in: CGRect(x: p.x - r * 0.5, y: p.y - r * 0.6, width: r * 0.6, height: r * 0.45))
        }
        for ci in foodColors.indices {
            ctx.fill(glows[ci], with: .color(foodColors[ci].opacity(0.2)))
            ctx.fill(cores[ci], with: .color(foodColors[ci]))
        }
        ctx.fill(shine, with: .color(.white.opacity(0.65)))

        // Palline che volano in bocca
        for e in w.eaten {
            let age = now.timeIntervalSince(e.at)
            guard age < 0.25, let h = w.head(e.snake, t) else { continue }
            let q = CGFloat(age / 0.25)
            let p0 = screen(e.x, e.y)
            let p1 = screen(Double(h.p.x), Double(h.p.y))
            let p = CGPoint(x: p0.x + (p1.x - p0.x) * q * q, y: p0.y + (p1.y - p0.y) * q * q)
            let r = (4.5 + CGFloat(e.v) * 1.5) * scale * (1 - q * 0.7)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(foodColors[e.color]))
        }

        // Serpenti: i più corti sotto, il tuo sempre sopra
        let order = w.cur.indices.filter { w.cur[$0].alive }.sorted { a, b in
            if a == mySeat { return false }
            if b == mySeat { return true }
            return w.cur[a].len < w.cur[b].len
        }
        let leader = w.leader
        for i in order {
            drawSnake(ctx, i, t: t, clockT: clockT, scale: scale, screen: screen, crown: i == leader && w.cur[i].len > 25)
        }

        // Effetti: esplosione quando uno è fuori, anello quando rinasce
        for e in w.effects {
            let age = now.timeIntervalSince(e.at)
            let p = screen(e.x, e.y)
            let color = snakeColor(e.color)
            if e.kind == 0 {
                guard age < 0.8 else { continue }
                var rng = SplitMix(state: UInt64(e.color + 1) &* 7919 &+ UInt64(e.at.timeIntervalSince1970 * 10))
                let fade = 1 - age / 0.8
                for n in 0..<28 {
                    let ang = CGFloat(Double(rng.next() % 6283) / 1000)
                    let v = CGFloat(120 + Int(rng.next() % 220)) * scale
                    let d = v * CGFloat(age)
                    let s = (3 + CGFloat(rng.next() % 5)) * scale + 1
                    let q = CGPoint(x: p.x + cos(ang) * d, y: p.y + sin(ang) * d)
                    ctx.fill(Path(ellipseIn: CGRect(x: q.x - s, y: q.y - s, width: s * 2, height: s * 2)),
                             with: .color((n % 3 == 0 ? Color.white : color).opacity(fade)))
                }
            } else {
                guard age < 0.6 else { continue }
                let r = CGFloat(20 + age * 160) * scale
                ctx.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                           with: .color(color.opacity(1 - age / 0.6)), lineWidth: 3)
            }
        }
    }

    private func stars(_ ctx: GraphicsContext, _ size: CGSize, cam: CGPoint, scale: CGFloat, depth: CGFloat,
                       tile: CGFloat, count: Int, dot: CGFloat, opacity: Double, seed: UInt64) {
        // Le stelle stanno in uno spazio che scorre più piano dell'arena
        let s = scale * depth
        let ox = cam.x * depth, oy = cam.y * depth
        let halfW = size.width / 2 / s, halfH = size.height / 2 / s
        let tx0 = Int(((ox - halfW) / tile).rounded(.down)), tx1 = Int(((ox + halfW) / tile).rounded(.down))
        let ty0 = Int(((oy - halfH) / tile).rounded(.down)), ty1 = Int(((oy + halfH) / tile).rounded(.down))
        guard tx1 - tx0 < 40, ty1 - ty0 < 60 else { return }
        var path = Path()
        for tx in tx0...tx1 {
            for ty in ty0...ty1 {
                var rng = SplitMix(state: UInt64(bitPattern: Int64(tx &* 73_856_093 ^ ty &* 19_349_663)) &+ seed &* 1_000_003)
                for _ in 0..<count {
                    let x = (CGFloat(tx) + CGFloat(rng.next() % 1000) / 1000) * tile
                    let y = (CGFloat(ty) + CGFloat(rng.next() % 1000) / 1000) * tile
                    let p = CGPoint(x: (x - ox) * s + size.width / 2, y: (y - oy) * s + size.height / 2)
                    let d = dot * (0.6 + CGFloat(rng.next() % 100) / 100)
                    path.addEllipse(in: CGRect(x: p.x - d, y: p.y - d, width: d * 2, height: d * 2))
                }
            }
        }
        ctx.fill(path, with: .color(.white.opacity(opacity)))
    }

    private func drawSnake(_ ctx: GraphicsContext, _ i: Int, t: Double, clockT: Double, scale: CGFloat,
                           screen: (Double, Double) -> CGPoint, crown: Bool) {
        let w = world
        guard let h = w.head(i, t) else { return }
        let s = w.cur[i]
        let pts = w.body(i, head: h.p).map { screen(Double($0.x), Double($0.y)) }
        let width = CGFloat(SnakeC.width(s.len)) * scale
        let color = snakeColor(i)
        var path = Path()
        path.move(to: pts[0])
        if pts.count > 2 {
            for k in 1..<(pts.count - 1) {
                let m = CGPoint(x: (pts[k].x + pts[k + 1].x) / 2, y: (pts[k].y + pts[k + 1].y) / 2)
                path.addQuadCurve(to: m, control: pts[k])
            }
            path.addLine(to: pts[pts.count - 1])
        } else if pts.count == 2 {
            path.addLine(to: pts[1])
        }
        let round = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        if s.boost {
            let glow = 0.3 + 0.12 * sin(clockT * 18)
            ctx.stroke(path, with: .color(color.opacity(glow)), style: StrokeStyle(lineWidth: width * 2.1, lineCap: .round, lineJoin: .round))
        }
        var shadow = ctx
        shadow.translateBy(x: width * 0.12, y: width * 0.3)
        shadow.stroke(path, with: .color(.black.opacity(0.35)), style: round)
        ctx.stroke(path, with: .color(.black.opacity(0.5)), style: StrokeStyle(lineWidth: width + 3, lineCap: .round, lineJoin: .round))
        ctx.stroke(path, with: .color(color), style: round)
        // Motivo che resta fermo sul corpo mentre il serpente avanza
        let travelled = CGFloat(w.distance(i, t)) * scale
        switch i % 3 {
        case 0:
            let period = width * 1.1
            ctx.stroke(path, with: .color(.white.opacity(0.26)),
                       style: StrokeStyle(lineWidth: width * 0.8, lineCap: .butt, lineJoin: .round, dash: [width * 0.5, width * 0.6],
                                          dashPhase: period - travelled.truncatingRemainder(dividingBy: period)))
        case 1:
            let period = width * 0.95
            ctx.stroke(path, with: .color(.white.opacity(0.4)),
                       style: StrokeStyle(lineWidth: width * 0.34, lineCap: .round, lineJoin: .round, dash: [0.1, width * 0.85],
                                          dashPhase: period - travelled.truncatingRemainder(dividingBy: period)))
        default:
            ctx.stroke(path, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: width * 0.3, lineCap: .round, lineJoin: .round))
        }
        ctx.stroke(path, with: .color(.white.opacity(0.1)), style: StrokeStyle(lineWidth: width * 0.18, lineCap: .round, lineJoin: .round))

        // Testa con occhi (e lingua ogni tanto)
        let hp = pts[0]
        let hr = width * 0.62
        let fx = CGFloat(cos(h.a)), fy = CGFloat(sin(h.a))
        if sin(clockT * 2.3 + Double(i) * 1.7) > 0.82 {
            let base = CGPoint(x: hp.x + fx * hr * 0.9, y: hp.y + fy * hr * 0.9)
            let tip = CGPoint(x: base.x + fx * hr * 0.9, y: base.y + fy * hr * 0.9)
            ctx.stroke(Path { p in
                p.move(to: base)
                p.addLine(to: tip)
                p.move(to: tip)
                p.addLine(to: CGPoint(x: tip.x + (fx * 0.35 - fy * 0.35) * hr, y: tip.y + (fy * 0.35 + fx * 0.35) * hr))
                p.move(to: tip)
                p.addLine(to: CGPoint(x: tip.x + (fx * 0.35 + fy * 0.35) * hr, y: tip.y + (fy * 0.35 - fx * 0.35) * hr))
            }, with: .color(Color(red: 0.95, green: 0.2, blue: 0.3)), style: StrokeStyle(lineWidth: max(1.5, hr * 0.14), lineCap: .round))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: hp.x - hr - 1.5, y: hp.y - hr - 1.5, width: hr * 2 + 3, height: hr * 2 + 3)), with: .color(.black.opacity(0.5)))
        ctx.fill(Path(ellipseIn: CGRect(x: hp.x - hr, y: hp.y - hr, width: hr * 2, height: hr * 2)), with: .color(color))
        ctx.fill(Path(ellipseIn: CGRect(x: hp.x - hr * 0.6 - fy * hr * 0.1, y: hp.y - hr * 0.75, width: hr * 0.9, height: hr * 0.6)),
                 with: .color(.white.opacity(0.22)))
        for side in [CGFloat(-1), CGFloat(1)] {
            let ex = hp.x + fx * hr * 0.32 - fy * hr * 0.48 * side
            let ey = hp.y + fy * hr * 0.32 + fx * hr * 0.48 * side
            let er = hr * 0.38
            ctx.fill(Path(ellipseIn: CGRect(x: ex - er, y: ey - er, width: er * 2, height: er * 2)), with: .color(.white))
            let pr = er * 0.55
            ctx.fill(Path(ellipseIn: CGRect(x: ex + fx * er * 0.35 - pr, y: ey + fy * er * 0.35 - pr, width: pr * 2, height: pr * 2)), with: .color(.black))
            ctx.fill(Path(ellipseIn: CGRect(x: ex + fx * er * 0.35 - pr * 0.2, y: ey + fy * er * 0.35 - pr * 0.7, width: pr * 0.6, height: pr * 0.6)),
                     with: .color(.white.opacity(0.9)))
        }
        if crown {
            ctx.draw(Text("👑").font(.system(size: max(14, hr * 1.4))), at: CGPoint(x: hp.x, y: hp.y - hr - max(10, hr * 0.9)))
        }
        if i != mySeat {
            ctx.draw(Text(name(i)).font(.system(size: 12, weight: .bold, design: .rounded)).foregroundColor(.white.opacity(0.85)),
                     at: CGPoint(x: hp.x, y: hp.y + hr + 12))
        }
    }
}
