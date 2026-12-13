import SwiftUI
import UIKit

// Colori, vibrazioni e formati usati in tutta l'app: per cambiarli si tocca solo questo file.

enum Palette {
    /// Un colore per ogni posto al tavolo, nell'ordine dei posti.
    static let players: [Color] = [.blue, .red, .green, .orange, .purple, .pink]

    static func player(_ seat: Int) -> Color { players[seat % players.count] }

    /// Squadre di Turbo Calcio: Blu e Arancio.
    static let teams: [Color] = [.blue, .orange]

    /// Serpentoni: le persone hanno il colore del loro posto, i serpenti del computer questi.
    private static let computer: [Color] = [.teal, .yellow, .mint, .cyan, .indigo, .brown]

    static func snake(_ i: Int) -> Color {
        i < players.count ? players[i] : computer[(i - players.count) % computer.count]
    }

    /// Palline luminose di Serpentoni.
    static let food: [Color] = [
        Color(red: 1.0, green: 0.35, blue: 0.45), Color(red: 1.0, green: 0.75, blue: 0.2), Color(red: 0.4, green: 1.0, blue: 0.5),
        Color(red: 0.35, green: 0.8, blue: 1.0), Color(red: 0.75, green: 0.5, blue: 1.0), Color(red: 1.0, green: 0.5, blue: 0.95),
    ]

    /// Chat: ogni persona ha sempre lo stesso colore, uguale su tutti i telefoni.
    private static let avatars: [Color] = [.blue, .green, .orange, .pink, .purple, .teal, .indigo, .red, .mint, .brown]

    static func avatar(_ id: String) -> Color { avatars[Int(stableSeed(id) % UInt64(avatars.count))] }

    /// Case chiare e scure di scacchiera e dama.
    static let boardLight = Color(red: 0.93, green: 0.87, blue: 0.75)
    static let boardDark = Color(red: 0.55, green: 0.42, blue: 0.30)
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func thump() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

/// «2:05»: durata di un vocale o tempo che resta in una partita (i secondi avviati contano interi).
func clockText(_ seconds: Double, roundUp: Bool = false) -> String {
    let s = max(0, Int(roundUp ? seconds.rounded(.up) : seconds))
    return String(format: "%d:%02d", s / 60, s % 60)
}
