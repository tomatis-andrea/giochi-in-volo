import SwiftUI

// Tavoliere della dama: tocca un pezzo, poi la casa dove portarlo.

struct CheckersView: View {
    let game: Checkers
    let flipped: Bool
    let canMove: Bool
    let onMove: (String) -> Void

    @State private var path: [Int] = []

    var body: some View {
        let legal = game.legalMoves()
        let starts = Set(legal.map { $0[0] })
        let nextSteps = Set(legal.filter { $0.count > path.count && Array($0.prefix(path.count)) == path && !path.isEmpty }
            .map { $0[path.count] })

        GeometryReader { geo in
            let size = geo.size.width / 8
            VStack(spacing: 0) {
                ForEach(0..<8, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<8, id: \.self) { col in
                            let r = flipped ? row : 7 - row
                            let c = flipped ? 7 - col : col
                            let sq = r * 8 + c
                            ZStack {
                                (r + c) % 2 == 0 ? Palette.boardDark : Palette.boardLight
                                if path.contains(sq) { Color.blue.opacity(0.35) }
                                if canMove && path.isEmpty && starts.contains(sq) { Color.yellow.opacity(0.25) }
                                if let p = game.board[sq] {
                                    Circle()
                                        .fill(Palette.player(p.player))
                                        .overlay(Circle().stroke(Color.black.opacity(0.4), lineWidth: 1.5))
                                        .padding(size * 0.12)
                                    if p.king {
                                        Image(systemName: "crown.fill")
                                            .font(.system(size: size * 0.32))
                                            .foregroundStyle(.white)
                                    }
                                }
                                if nextSteps.contains(sq) {
                                    Circle().fill(Color.black.opacity(0.3)).frame(width: size * 0.3)
                                }
                            }
                            .frame(width: size, height: size)
                            .contentShape(Rectangle())
                            .onTapGesture { tap(sq, legal: legal) }
                        }
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onChange(of: game.turn) { _, _ in path = [] }
    }

    private func tap(_ sq: Int, legal: [[Int]]) {
        guard canMove else { path = []; return }
        let candidate = path + [sq]
        if !path.isEmpty, legal.contains(where: { $0.count >= candidate.count && Array($0.prefix(candidate.count)) == candidate }) {
            if legal.contains(candidate) {
                onMove(Checkers.encode(candidate))
                path = []
            } else {
                path = candidate   // presa multipla: si continua a saltare
            }
            return
        }
        path = legal.contains(where: { $0[0] == sq }) ? (path == [sq] ? [] : [sq]) : []
    }
}
