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
    /// Copia per il disegno 3D, che lavora su un altro thread.
    let buffer = FrameBuffer()

    func push(_ data: Data) {
        prev = frame
        prevAt = lastAt
        lastAt = Date()
        frame = data
        buffer.store(frame: data, prev: prev, at: lastAt, prevAt: prevAt)
    }

    func reset() {
        prev = nil
        frame = nil
        buffer.clear()
    }
}

/// Ultime due scene protette da un lucchetto: le scrive il thread principale, le legge chi disegna.
final class FrameBuffer {
    struct Snapshot {
        var frame: Data?
        var prev: Data?
        var at = Date.distantPast
        var prevAt = Date.distantPast
        var version = 0
    }

    private let lock = NSLock()
    private var snap = Snapshot()

    func store(frame: Data, prev: Data?, at: Date, prevAt: Date) {
        lock.lock()
        snap = Snapshot(frame: frame, prev: prev, at: at, prevAt: prevAt, version: snap.version + 1)
        lock.unlock()
    }

    func clear() {
        lock.lock()
        snap = Snapshot(version: snap.version + 1)
        lock.unlock()
    }

    func read() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return snap
    }
}

/// Decodifica le scene solo quando cambiano (il disegno chiede 60-120 volte al secondo).
final class FrameDecoder<F: Decodable> {
    private var version = -1
    private(set) var cur: F?
    private(set) var prev: F?
    private(set) var at = Date.distantPast
    private(set) var prevAt = Date.distantPast

    /// true se è arrivata una scena nuova.
    @discardableResult
    func update(from buffer: FrameBuffer) -> Bool {
        let s = buffer.read()
        guard s.version != version else { return false }
        version = s.version
        let dec = JSONDecoder()
        cur = s.frame.flatMap { try? dec.decode(F.self, from: $0) }
        prev = s.prev.flatMap { try? dec.decode(F.self, from: $0) }
        at = s.at
        prevAt = s.prevAt
        return true
    }

    /// Da 0 (scena precedente) a 1 (ultima): dove disegnare adesso.
    func alpha(_ now: Date = Date()) -> Double {
        let interval = min(0.12, max(0.016, at.timeIntervalSince(prevAt)))
        return min(1, max(0, now.timeIntervalSince(at) / interval))
    }
}
