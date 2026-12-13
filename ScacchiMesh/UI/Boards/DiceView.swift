import SwiftUI

// Tavolo dei dadi: i cinque dadi, i tiri rimasti e la tabella dei punti.

struct DiceView: View {
    let game: DiceGame
    let names: [String]
    let canMove: Bool
    let onMove: (String) -> Void

    @State private var held = [false, false, false, false, false]

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(0..<5, id: \.self) { i in
                    let isHeld = game.rollsThisTurn > 0 && held[i]
                    Image(systemName: "die.face.\(game.dice[i]).fill")
                        .resizable()
                        .aspectRatio(1, contentMode: .fit)
                        .foregroundStyle(isHeld ? Color.accentColor : Color.primary)
                        .opacity(game.rollsThisTurn == 0 ? 0.25 : 1)
                        .padding(4)
                        .background(RoundedRectangle(cornerRadius: 10).stroke(isHeld ? Color.accentColor : .clear, lineWidth: 3))
                        .onTapGesture {
                            if canMove && game.rollsThisTurn > 0 && game.rollsThisTurn < 3 { held[i].toggle() }
                        }
                }
            }
            if canMove && game.rollsThisTurn > 0 && game.rollsThisTurn < 3 {
                Text("Tocca i dadi da tenere").font(.caption).foregroundStyle(.secondary)
            }
            if canMove && game.rollsThisTurn < 3 {
                Button {
                    onMove("r" + held.map { $0 ? "1" : "0" }.joined())
                } label: {
                    Text(game.rollsThisTurn == 0 ? "Tira i dadi" : "Tira ancora (\(3 - game.rollsThisTurn))")
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.borderedProminent)
            }
            scoreCard
        }
        .onChange(of: game.totalRolls) { _, _ in held = game.held }
        .onChange(of: game.turn) { _, _ in held = [false, false, false, false, false] }
    }

    private func name(_ p: Int) -> String {
        let n = p < names.count ? names[p] : "G\(p + 1)"
        return String(n.prefix(game.players > 3 ? 3 : 6))
    }

    private var scoreCard: some View {
        Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 4) {
            GridRow {
                Text("")
                ForEach(0..<game.players, id: \.self) { p in
                    Text(name(p))
                        .font(.caption.bold())
                        .foregroundStyle(Palette.player(p))
                        .frame(maxWidth: .infinity)
                }
            }
            Divider()
            ForEach(DiceCategory.allCases, id: \.rawValue) { cat in
                GridRow {
                    Text(cat.name).font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
                    ForEach(0..<game.players, id: \.self) { p in
                        cell(cat, p)
                    }
                }
                if cat == .sixes {
                    GridRow {
                        Text("Bonus (≥63)").font(.caption).foregroundStyle(.secondary)
                        ForEach(0..<game.players, id: \.self) { p in
                            Text(game.bonus(p) > 0 ? "35" : "\(game.upper(p))/63")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    Divider()
                }
            }
            Divider()
            GridRow {
                Text("Totale").font(.headline)
                ForEach(0..<game.players, id: \.self) { p in
                    Text("\(game.total(p))").font(.headline.monospacedDigit()).frame(maxWidth: .infinity)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.12)))
    }

    @ViewBuilder
    private func cell(_ cat: DiceCategory, _ p: Int) -> some View {
        if let v = game.scores[p][cat.rawValue] {
            Text("\(v)").font(.subheadline.monospacedDigit()).frame(maxWidth: .infinity, minHeight: 30)
        } else if canMove && p == game.turn && game.rollsThisTurn > 0 {
            Button {
                onMove("s:\(cat.rawValue)")
            } label: {
                Text("\(cat.score(game.dice))")
                    .font(.subheadline.monospacedDigit().bold())
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.15)))
            }
        } else {
            Text("–").foregroundStyle(.tertiary).frame(maxWidth: .infinity, minHeight: 30)
        }
    }
}
