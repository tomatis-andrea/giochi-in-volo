import Foundation

// Mescola le voci di chi parla. Ogni persona ha la sua coda: si comincia ad ascoltarla solo quando
// ci sono 60 ms di voce pronti (così i pacchetti in ritardo non fanno singhiozzare), se resta vuota
// si aspetta di nuovo, se si accumula troppo ritardo si salta avanti. I doppioni (la stessa voce
// arriva da Multipeer e dal Wi-Fi) e i pacchetti vecchi si scartano col numero progressivo.
// Lo legge il thread dell'audio, lo scrive la rete: tutto sotto lucchetto.
final class VoiceMixer {
    private struct Stream {
        var samples: [Float] = []
        var read = 0
        var lastSeq = -1
        var playing = false
        var lastPush = Date.distantPast
        var available: Int { samples.count - read }

        mutating func compact() {
            if read > 8_000 { samples.removeFirst(read); read = 0 }
        }
    }

    private var streams: [String: Stream] = [:]
    private let lock = NSLock()
    var volume: Float = 1

    func push(from sender: String, seq: Int, samples new: [Float], now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        var s = streams[sender] ?? Stream()
        // Numero già visto: doppione o pacchetto vecchio. Se però è molto più basso, o arriva dopo
        // un silenzio lungo, l'altro è rientrato nella chiamata e ha ricominciato a contare da capo.
        let restarted = s.lastSeq - seq >= 500 || now.timeIntervalSince(s.lastPush) > 2
        if seq <= s.lastSeq && !restarted { return }
        s.lastSeq = seq
        s.samples.append(contentsOf: new)
        s.lastPush = now
        if !s.playing && s.available >= VoiceC.startBuffer { s.playing = true }
        if s.available > VoiceC.maxBuffer { s.read = s.samples.count - VoiceC.catchUpTo }
        s.compact()
        streams[sender] = s
    }

    /// Riempie `count` campioni con la somma delle voci (silenzio se nessuno parla).
    func pull(into out: UnsafeMutablePointer<Float>, count: Int) {
        for i in 0..<count { out[i] = 0 }
        lock.lock()
        defer { lock.unlock() }
        for key in streams.keys {
            guard var s = streams[key], s.playing else { continue }
            let n = min(count, s.available)
            s.samples.withUnsafeBufferPointer { src in
                for i in 0..<n { out[i] += src[s.read + i] }
            }
            s.read += n
            if s.available == 0 { s.playing = false }   // finita la voce o ritardo: si riaspetta la coda
            s.compact()
            streams[key] = s
        }
        let v = volume
        for i in 0..<count {
            // Due voci forti insieme non gracchiano: si arrotonda invece di tagliare
            let x = out[i] * v
            out[i] = abs(x) < 0.6 ? x : (x > 0 ? 1 : -1) * (0.6 + 0.4 * tanh((abs(x) - 0.6) / 0.4))
        }
    }

    func pull(_ count: Int) -> [Float] {
        var out = [Float](repeating: 0, count: count)
        out.withUnsafeMutableBufferPointer { pull(into: $0.baseAddress!, count: count) }
        return out
    }

    func forget(_ sender: String) {
        lock.lock()
        streams[sender] = nil
        lock.unlock()
    }

    func reset() {
        lock.lock()
        streams = [:]
        lock.unlock()
    }

    /// Campioni in coda per una persona (per i test).
    func buffered(_ sender: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return streams[sender]?.available ?? 0
    }
}
