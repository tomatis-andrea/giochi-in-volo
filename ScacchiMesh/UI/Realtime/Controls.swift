import SwiftUI

// Comandi a schermo: joystick a sinistra, pulsanti del gioco a destra.

/// Un pulsante da tenere premuto. Ogni gioco usa al massimo due pulsanti, A e B.
struct ActionButton: Identifiable {
    enum Slot { case a, b }
    let slot: Slot
    let title: String
    let icon: String
    let color: Color
    var size: CGFloat = 96

    var id: String { title }
}

extension GameKind {
    var buttons: [ActionButton] {
        switch self {
        case .soccer, .snake:
            return [ActionButton(slot: .b, title: "Turbo", icon: "flame.fill", color: .orange)]
        case .arena:
            return [ActionButton(slot: .b, title: "Super", icon: "sparkles", color: .purple, size: 72),
                    ActionButton(slot: .a, title: "Attacca", icon: "scope", color: .red)]
        default:
            return []
        }
    }
}

struct Joystick: View {
    @Binding var value: CGPoint

    var body: some View {
        GeometryReader { g in
            let r = min(g.size.width, g.size.height) / 2
            ZStack {
                Circle().fill(Color.secondary.opacity(0.18))
                Circle().stroke(Color.secondary.opacity(0.35), lineWidth: 2)
                Circle()
                    .fill(Color.accentColor.opacity(0.85))
                    .frame(width: r * 0.8, height: r * 0.8)
                    .offset(x: value.x * r * 0.6, y: value.y * r * 0.6)
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let dx = (v.location.x - g.size.width / 2) / (r * 0.6)
                        let dy = (v.location.y - g.size.height / 2) / (r * 0.6)
                        let len = hypot(dx, dy)
                        value = len > 1 ? CGPoint(x: dx / len, y: dy / len) : CGPoint(x: dx, y: dy)
                    }
                    .onEnded { _ in value = .zero }
            )
        }
        .frame(width: 140, height: 140)
    }
}

struct HoldButton: View {
    let title: String
    let systemImage: String
    let color: Color
    @Binding var pressed: Bool
    var size: CGFloat = 96

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: systemImage).font(.system(size: size * 0.3, weight: .bold))
            Text(title).font(.caption.bold())
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(Circle().fill(color.opacity(pressed ? 1 : 0.75)))
        .scaleEffect(pressed ? 0.92 : 1)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressed { pressed = true; Haptics.tap() } }
                .onEnded { _ in pressed = false }
        )
    }
}
