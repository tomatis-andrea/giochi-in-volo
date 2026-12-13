import SwiftUI

let boardLight = Color(red: 0.93, green: 0.87, blue: 0.75)
let boardDark = Color(red: 0.55, green: 0.42, blue: 0.30)

struct ChessBoardView: View {
    let position: Position
    let lastMove: String?
    let flipped: Bool
    let canMove: Bool
    let onMove: (String) -> Void

    @State private var selected: Int? = nil
    @State private var pendingPromotion: [Move] = []

    var body: some View {
        let legalFromSelected = selected.map { s in position.legalMoves().filter { $0.from == s } } ?? []
        let last = lastMove.flatMap { Move(uci: $0) }
        let checkedKing: Int? = position.inCheck(position.turn) ? position.kingSquare(position.turn) : nil

        GeometryReader { geo in
            let size = geo.size.width / 8
            VStack(spacing: 0) {
                ForEach(0..<8, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<8, id: \.self) { col in
                            let rank = flipped ? row : 7 - row
                            let file = flipped ? 7 - col : col
                            let sq = rank * 8 + file
                            square(sq, size: size,
                                   isTarget: legalFromSelected.contains { $0.to == sq },
                                   isLast: last.map { $0.from == sq || $0.to == sq } ?? false,
                                   isCheck: checkedKing == sq,
                                   showFile: row == 7, showRank: col == 0)
                        }
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onChange(of: lastMove) { _, _ in selected = nil }
        .confirmationDialog("Promozione", isPresented: Binding(
            get: { !pendingPromotion.isEmpty },
            set: { if !$0 { pendingPromotion = [] } }
        )) {
            ForEach(pendingPromotion, id: \.self) { m in
                Button(promotionName(m.promotion)) { onMove(m.uci); pendingPromotion = [] }
            }
        } message: {
            Text("In cosa trasformi il pedone?")
        }
    }

    private func square(_ sq: Int, size: CGFloat, isTarget: Bool, isLast: Bool, isCheck: Bool, showFile: Bool, showRank: Bool) -> some View {
        let light = (Board.file(sq) + Board.rank(sq)) % 2 == 1
        let piece = position.board[sq]
        let labelColor = light ? boardDark : boardLight

        return ZStack {
            light ? boardLight : boardDark
            if isLast { Color.yellow.opacity(0.35) }
            if selected == sq { Color.blue.opacity(0.35) }
            if isCheck { Color.red.opacity(0.5) }
            if showFile {
                Text(String(Array("abcdefgh")[Board.file(sq)]))
                    .font(.system(size: size * 0.2, weight: .semibold))
                    .foregroundStyle(labelColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(2)
            }
            if showRank {
                Text("\(Board.rank(sq) + 1)")
                    .font(.system(size: size * 0.2, weight: .semibold))
                    .foregroundStyle(labelColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(2)
            }
            if let piece {
                Text(piece.symbol)
                    .font(.system(size: size * 0.78))
                    .foregroundStyle(piece.side == .white ? Color.white : Color.black)
                    .shadow(color: piece.side == .white ? .black : .white.opacity(0.4), radius: 0.8)
            }
            if isTarget {
                Circle()
                    .fill(Color.black.opacity(0.25))
                    .frame(width: piece == nil ? size * 0.3 : size * 0.9)
                    .opacity(piece == nil ? 1 : 0.6)
            }
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .onTapGesture { tap(sq) }
    }

    private func tap(_ sq: Int) {
        guard canMove else { selected = nil; return }
        if let from = selected {
            let candidates = position.legalMoves().filter { $0.from == from && $0.to == sq }
            if candidates.count > 1 {
                pendingPromotion = candidates
                return
            }
            if let m = candidates.first {
                onMove(m.uci)
                selected = nil
                return
            }
        }
        if let p = position.board[sq], p.side == position.turn {
            selected = (selected == sq) ? nil : sq
        } else {
            selected = nil
        }
    }

    private func promotionName(_ kind: PieceKind?) -> String {
        switch kind {
        case .queen: return "Donna"
        case .rook: return "Torre"
        case .bishop: return "Alfiere"
        case .knight: return "Cavallo"
        default: return "?"
        }
    }
}
