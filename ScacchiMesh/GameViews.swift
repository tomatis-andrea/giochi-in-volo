import SwiftUI

// MARK: - Quattro in fila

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
                                    .fill(game.grid[idx].map { playerColor($0) } ?? Color(.systemBackground))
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

// MARK: - Dama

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
                                (r + c) % 2 == 0 ? boardDark : boardLight
                                if path.contains(sq) { Color.blue.opacity(0.35) }
                                if canMove && path.isEmpty && starts.contains(sq) { Color.yellow.opacity(0.25) }
                                if let p = game.board[sq] {
                                    Circle()
                                        .fill(playerColor(p.player))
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

// MARK: - Punti e quadratini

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
                            .fill(playerColor(owner).opacity(0.35))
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
                    Circle().fill(playerColor(p)).frame(width: 12, height: 12)
                    Text("\(game.scores[p])").font(.headline.monospacedDigit())
                }
            }
        }
    }

    // Area da toccare più grande della linea disegnata (dita in aereo…)
    private func line(owner: Int?, last: Bool, horizontal: Bool, length: CGFloat) -> some View {
        let thickness: CGFloat = owner == nil ? 3 : 7
        let color: Color = owner.map { playerColor($0) } ?? Color.secondary.opacity(0.25)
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

// MARK: - Dadi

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
                        .foregroundStyle(playerColor(p))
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
