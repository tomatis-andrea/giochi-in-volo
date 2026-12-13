import SwiftUI

// Griglia di Quattro in fila: tocca una colonna per far cadere il gettone.

struct Connect4View: View {
    let game: Connect4
    let canMove: Bool
    let onMove: (String) -> Void

    var body: some View {
        GeometryReader { geo in
            let cell = geo.size.width / CGFloat(Connect4.cols)
            HStack(spacing: 0) {
                ForEach(0..<Connect4.cols, id: \.self) { c in
                    VStack(spacing: 0) {
                        ForEach((0..<Connect4.rows).reversed(), id: \.self) { r in
                            let idx = r * Connect4.cols + c
                            ZStack {
                                Circle()
                                    .fill(game.grid[idx].map { Palette.player($0) } ?? Color(.systemBackground))
                                    .padding(cell * 0.08)
                                if game.winLine.contains(idx) {
                                    Circle().stroke(Color.primary, lineWidth: 3).padding(cell * 0.08)
                                }
                            }
                            .frame(width: cell, height: cell)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if canMove && game.dropRow(c) != nil { onMove("\(c)") }
                    }
                }
            }
            .background(Color.secondary.opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .aspectRatio(CGFloat(Connect4.cols) / CGFloat(Connect4.rows), contentMode: .fit)
    }
}
