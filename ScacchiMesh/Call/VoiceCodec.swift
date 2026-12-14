import Foundation

// Voce delle chiamate: 16 000 campioni al secondo, mono, compressi a 8 bit con la curva μ-law
// (quella dei telefoni fissi digitali). 128 kbit/s quando si parla, niente quando si sta zitti:
// poco per il Wi-Fi tra telefoni e nessun codec da cui dipendere.
enum VoiceC {
    static let sampleRate = 16_000.0
    static let frame = 320                 // 20 ms
    static let packetSamples = 640         // un pacchetto ogni 40 ms
    static let startBuffer = 960           // si comincia ad ascoltare con 60 ms in coda (assorbe i ritardi)
    static let maxBuffer = 6_400           // oltre 400 ms di ritardo si salta avanti
    static let catchUpTo = 1_600
    static let silence: Float = 0.012      // sotto questo livello non si manda niente
    static let hangover = 0.35             // …ma si continua per un attimo, per non tagliare le fini delle parole
}

enum VoiceCodec {
    private static let bias: Int32 = 0x84
    private static let clip: Int32 = 32_635

    static func encode(_ samples: [Float]) -> Data {
        var out = Data(count: samples.count)
        out.withUnsafeMutableBytes { raw in
            let p = raw.bindMemory(to: UInt8.self)
            for (i, s) in samples.enumerated() { p[i] = encode(s) }
        }
        return out
    }

    static func decode(_ data: Data) -> [Float] {
        data.map { decodeTable[Int($0)] }
    }

    static func encode(_ s: Float) -> UInt8 {
        var pcm = Int32((max(-1, min(1, s.isFinite ? s : 0)) * 32_767).rounded())
        let sign: Int32 = pcm < 0 ? 0x80 : 0
        if pcm < 0 { pcm = -pcm }
        pcm = min(pcm, clip) + bias
        var exponent: Int32 = 7
        var mask: Int32 = 0x4000
        while exponent > 0 && pcm & mask == 0 {
            exponent -= 1
            mask >>= 1
        }
        let mantissa = (pcm >> (exponent + 3)) & 0x0F
        return UInt8(truncatingIfNeeded: ~(sign | (exponent << 4) | mantissa))
    }

    private static let decodeTable: [Float] = (0..<256).map { i in
        let u = ~Int32(i) & 0xFF
        let sign = u & 0x80
        let exponent = (u >> 4) & 0x07
        let mantissa = u & 0x0F
        var pcm = ((mantissa << 3) + bias) << exponent
        pcm -= bias
        return Float(sign != 0 ? -pcm : pcm) / 32_768
    }

    /// Volume medio (RMS) da 0 a 1.
    static func level(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for s in samples { sum += s * s }
        return (sum / Float(samples.count)).squareRoot()
    }
}
