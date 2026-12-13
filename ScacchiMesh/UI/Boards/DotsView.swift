import SwiftUI

// Griglia di punti e quadratini: tocca lo spazio tra due punti per tracciare la linea.

struct DotsView: View {
    let game: Dots
    let canMove: Bool
    let onMove: (String) -> Void

    var body: some View {
        VStack(spacing: 10) {
            grid
            scores
        }
    }

    private var grid: some View {
        GeometryReader { geo in
            let n = game.n
            let margin: CGFloat = 16
            let cell = (geo.size.width - 2 * margin) / CGFloat(n)
            ZStack(alignment: .topLeading) {
                // Quadratini conquistati
                ForEach(0..<(n * n), id: \.self) { i in
                    if let owner = game.boxes[i] {
                        Rectangle()
                            .fill(Palette.player(owner).opacity(0.35))
                            .frame(width: cell, height: cell)
                            .position(x: margin + (CGFloat(i % n) + 0.5) * cell, y: margin + (CGFloat(i / n) + 0.5) * cell)
                    }
                }
                // Linee orizzontali
                ForEach(0..<((n + 1) * n), id: \.self) { i in
                    let r = i / n, c = i % n
                    line(owner: game.h[i], last: game.lastLine == "h:\(r):\(c)", horizontal: true, length: cell)
                        .onTapGesture { if canMove && game.h[i] == nil { onMove("h:\(r):\(c)") } }
                        .position(x: margin + (CGFloat(c) + 0.5) * cell, y: margin + CGFloat(r) * cell)
                }
                // Linee verticali
                ForEach(0..<(n * (n + 1)), id: \.self) { i in
                    let r = i / (n + 1), c = i % (n + 1)
                    line(owner: game.v[i], last: game.lastLine == "v:\(r):\(c)", horizontal: false, length: cell)
                        .onTapGesture { if canMove && game.v[i] == nil { onMove("v:\(r):\(c)") } }
                        .position(x: margin + CGFloat(c) * cell, y: margin + (CGFloat(r) + 0.5) * cell)
                }
                // Punti
                ForEach(0..<((n + 1) * (n + 1)), id: \.self) { i in
                    Circle()
                        .fill(Color.primary)
                        .frame(width: 10, height: 10)
                        .position(x: margin + CGFloat(i % (n + 1)) * cell, y: margin + CGFloat(i / (n + 1)) * cell)
                        .allowsHitTesting(false)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var scores: some View {
        HStack(spacing: 14) {
            ForEach(0..<game.players, id: \.self) { p in
                HStack(spacing: 4) {
                    Circle().fill(Palette.player(p)).frame(width: 12, height: 12)
                    Text("\(game.scores[p])").font(.headline.monospacedDigit())
                }
            }
        }
    }

    // Area da toccare più grande della linea disegnata (dita in aereo…)
    private func line(owner: Int?, last: Bool, horizontal: Bool, length: CGFloat) -> some View {
        let thickness: CGFloat = owner == nil ? 3 : 7
        let color: Color = owner.map { Palette.player($0) } ?? Color.secondary.opacity(0.25)
        return ZStack {
            Color.clear
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: horizontal ? length - 12 : thickness, height: horizontal ? thickness : length - 12)
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Color.primary, lineWidth: last ? 1.5 : 0)
                )
        }
        .frame(width: horizontal ? length - 10 : 34, height: horizontal ? 34 : length - 10)
        .contentShape(Rectangle())
    }
}
