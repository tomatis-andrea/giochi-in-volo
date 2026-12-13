import Foundation

// Scene dei giochi in tempo reale: oggetto separato, così 30 aggiornamenti al secondo
// ridisegnano solo il campo di gioco e non tutta la schermata.
final class RTFeed: ObservableObject {
    @Published private(set) var frame: Data? = nil
    private(set) var lastAt = Date.distantPast
    // Scena precedente: lo schermo disegna il movimento tra le due a 60-120 immagini al secondo,
    // anche se dalla rete ne arrivano 30.
    private(set) var prev: Data? = nil
    private(set) var prevAt = Date.distantPast

    func push(_ data: Data) {
        prev = frame
        prevAt = lastAt
        lastAt = Date()
        frame = data
    }

    func reset() {
        prev = nil
        frame = nil
    }
}
