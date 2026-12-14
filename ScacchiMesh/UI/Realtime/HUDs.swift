import SwiftUI

// Scritte sopra i giochi in tempo reale: punteggi, tempo, classifiche e messaggi grandi.
// Si aggiornano con le scene che arrivano dall'host (30 al secondo); non ricevono tocchi.

/// Messaggio grande al centro: conto alla rovescia («3», «2», «1»), «VIA!», gol, round, fine.
struct BigBanner: View {
    let text: String
    var color: Color = .black

    var body: some View {
        Group {
            if text.count <= 1 {
                Text(text)
                    .font(.system(size: 120, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 10)
                    .transition(.scale(scale: 1.8).combined(with: .opacity))
            } else {
                let go = text == "VIA!"
                Text(text.uppercased())
                    .font(.system(size: go ? 88 : 44, weight: .black, design: .rounded))
                    .foregroundStyle(go ? Color.yellow : .white)
                    .shadow(color: .black.opacity(0.55), radius: 6)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 48)
                    .padding(.vertical, 10)
                    .background(
                        LinearGradient(colors: [color.opacity(0), color.opacity(go ? 0 : 0.85), color.opacity(0)],
                                       startPoint: .leading, endPoint: .trailing)
                    )
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .id(text)
        .animation(.spring(duration: 0.4, bounce: 0.4), value: text)
    }
}

/// Pastiglia scura con testo bianco (tempo, avvisi).
private struct Pill: View {
    let text: String
    var size: CGFloat = 20
    var color: Color = .white

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(Capsule().fill(.black.opacity(0.55)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1))
    }
}

// MARK: - Turbo Calcio

struct SoccerHUD: View {
    @ObservedObject var feed: RTFeed
    @ObservedObject var controls: GameControls
    let seat: Int?

    var body: some View {
        let f = decodeFrame(SoccerFrame.self, feed.frame)
        let boost = seat.flatMap { s in f.flatMap { s < $0.c.count ? $0.c[s][4] : nil } }
        ZStack {
            if let f {
                VStack {
                    scoreboard(f)
                    Spacer()
                }
                .padding(.top, 8)
                if let m = f.m { BigBanner(text: m, color: f.g >= 0 ? Color(uiColor: SoccerScene.team(f.g)) : .black) }
            }
            if seat != nil { ControlsOverlay(controls: controls, boost: boost ?? 0) }
        }
        .allowsHitTesting(false)
    }

    private func scoreboard(_ f: SoccerFrame) -> some View {
        HStack(spacing: 0) {
            teamScore(f.s[0], team: 0)
            Text(f.ot ? "GOLDEN GOL" : clockText(f.t, roundUp: true))
                .font(.system(size: f.ot ? 13 : 22, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(f.ot ? Color.yellow : .white)
                .frame(width: 96, height: 40)
                .background(Color.black.opacity(0.6))
            teamScore(f.s[1], team: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 8, y: 3)
    }

    private func teamScore(_ score: Int, team: Int) -> some View {
        let color = Color(uiColor: SoccerScene.team(team))
        return Text("\(score)")
            .font(.system(size: 28, weight: .black, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: 62, height: 40)
            .background(LinearGradient(colors: [color, color.opacity(0.7)], startPoint: .top, endPoint: .bottom))
            .contentTransition(.numericText())
            .animation(.spring(duration: 0.4), value: score)
    }
}

// MARK: - Rissa in Arena

struct ArenaHUD: View {
    @ObservedObject var feed: RTFeed
    @ObservedObject var controls: GameControls
    let seat: Int?
    let names: [String]
    let insets: EdgeInsets

    var body: some View {
        let f = decodeFrame(ArenaFrame.self, feed.frame)
        let me = seat.flatMap { s in f.flatMap { s < $0.b.count ? $0.b[s] : nil } }
        ZStack {
            if let f {
                VStack {
                    HStack(alignment: .top) {
                        Spacer()
                        Pill(text: clockText(f.t, roundUp: true), size: 22, color: f.t < 20 ? .red : .white)
                        Spacer()
                    }
                    Spacer()
                }
                .padding(.top, 8)
                VStack {
                    HStack {
                        Spacer()
                        ranking(f)
                    }
                    Spacer()
                }
                .padding(.top, 8)
                .padding(.trailing, max(insets.trailing, 12))
                if let m = f.m {
                    BigBanner(text: m)
                } else if let me, Int(me[8]) & 1 == 0 {
                    VStack(spacing: 4) {
                        Text("KO!").font(.system(size: 52, weight: .black, design: .rounded)).foregroundStyle(.yellow)
                        Text("Rinasci tra \(Int(me[10].rounded(.up)))").font(.headline).foregroundStyle(.white)
                    }
                    .shadow(color: .black.opacity(0.6), radius: 6)
                }
            }
            if seat != nil { ControlsOverlay(controls: controls, superCharge: me?[5] ?? 0) }
        }
        .allowsHitTesting(false)
    }

    private func name(_ f: ArenaFrame, _ i: Int) -> String {
        if i == seat { return "Tu" }
        return i < f.n ? shortName(names, i) : ArenaC.botNames[(i - f.n) % ArenaC.botNames.count]
    }

    private func ranking(_ f: ArenaFrame) -> some View {
        let order = f.b.indices.sorted { f.b[$0][9] > f.b[$1][9] }
        let shown = Array(order.prefix(3)) + (seat.map { s in order.prefix(3).contains(s) ? [] : [s] } ?? [])
        return VStack(alignment: .trailing, spacing: 3) {
            ForEach(shown, id: \.self) { i in
                HStack(spacing: 6) {
                    Circle().fill(Color(uiColor: ArenaScene.kindColors[Int(f.b[i][6]) % 4])).frame(width: 10, height: 10)
                    Text(name(f, i)).font(.caption.bold()).lineLimit(1)
                    Text("\(Int(f.b[i][9]))").font(.subheadline.weight(.heavy)).monospacedDigit()
                    Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(Capsule().fill(i == seat ? Color(uiColor: ArenaScene.me).opacity(0.55) : .black.opacity(0.45)))
            }
        }
    }
}

// MARK: - Scie di luce

struct TrailsHUD: View {
    @ObservedObject var feed: RTFeed
    @ObservedObject var controls: GameControls
    let seat: Int?
    let names: [String]

    var body: some View {
        let f = decodeFrame(TrailsFrame.self, feed.frame)
        let charge = seat.flatMap { s in f.flatMap { s < $0.r.count ? $0.r[s][5] : nil } }
        ZStack {
            if let f {
                VStack {
                    HStack(spacing: 8) {
                        ForEach(f.r.indices, id: \.self) { i in chip(f, i) }
                    }
                    .padding(.top, 8)
                    Spacer()
                }
                if let m = f.m {
                    BigBanner(text: m, color: f.rw.map { Color(uiColor: TrailsScene.color($0)) } ?? .black)
                } else if let s = seat, s < f.r.count, f.r[s][4] == 0 {
                    Text("Sei fuori: guarda come finisce il round")
                        .font(.headline).foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Capsule().fill(.black.opacity(0.5)))
                }
            }
            if seat != nil { ControlsOverlay(controls: controls, boost: (charge ?? 0) * 100) }
        }
        .allowsHitTesting(false)
    }

    private func chip(_ f: TrailsFrame, _ i: Int) -> some View {
        let color = Color(uiColor: TrailsScene.color(i))
        let label = i == seat ? "Tu" : (i < f.n ? shortName(names, i) : TrailsC.botNames[(i - f.n) % TrailsC.botNames.count])
        let wins = i < f.w.count ? f.w[i] : 0
        let alive = i < f.r.count && f.r[i][4] > 0
        return HStack(spacing: 5) {
            Text(label).font(.caption.bold()).lineLimit(1)
            HStack(spacing: 2) {
                ForEach(0..<TrailsC.winsNeeded, id: \.self) { k in
                    Circle().fill(k < wins ? color : Color.white.opacity(0.25)).frame(width: 7, height: 7)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(Capsule().fill(.black.opacity(0.5)))
        .overlay(Capsule().strokeBorder(color, lineWidth: i == seat ? 2.5 : 1.2))
        .opacity(alive || f.k > 0 ? 1 : 0.45)
    }
}
