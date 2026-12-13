import SwiftUI

// Pezzi comuni ai campi dei giochi in tempo reale.

/// Scritta grande al centro del campo («GOL!», «KO!», «Round 2»).
func bigMessage(_ ctx: GraphicsContext, _ text: String, _ size: CGSize) {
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
func burst(_ ctx: GraphicsContext, at c: CGPoint, age: Double, life: Double, count: Int, speed: CGFloat,
                   colors: [Color], seed: UInt64, gravity: CGFloat = 0, size: CGFloat = 5, round: Bool = false) {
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
        let piece = round ? Path(ellipseIn: CGRect(x: x - sz / 2, y: y - sz / 2, width: sz, height: sz))
                          : Path(roundedRect: CGRect(x: x - sz / 2, y: y - sz / 2, width: sz, height: sz * 0.7), cornerRadius: 1.5)
        ctx.fill(piece, with: .color(colors[i % colors.count].opacity(fade)))
    }
}

/// Le scene arrivano come JSON compatto; ogni campo sa che tipo aspettarsi.
func decodeFrame<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
    data.flatMap { try? JSONDecoder().decode(T.self, from: $0) }
}

/// Pastiglia colorata con nome e punteggio, in cima ai campi. La tua ha il bordo giallo.
struct ScoreChip: View {
    let name: String
    let score: Int
    let color: Color
    var isMe = false
    var large = false

    var body: some View {
        HStack(spacing: 4) {
            Text(name).font(large ? .subheadline.bold() : .caption.bold()).lineLimit(1)
            Text("\(score)").font(large ? .title3.weight(.heavy) : .subheadline.weight(.heavy)).monospacedDigit()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, large ? 10 : 7).padding(.vertical, 3)
        .background(Capsule().fill(color.gradient))
        .overlay(Capsule().stroke(Color.yellow, lineWidth: isMe ? 2 : 0))
    }
}

/// Nome corto per le pastiglie: lo spazio in alto è poco.
func shortName(_ names: [String], _ i: Int) -> String { i < names.count ? String(names[i].prefix(6)) : "G\(i + 1)" }
