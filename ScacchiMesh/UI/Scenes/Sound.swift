import AVFoundation

// Effetti sonori dei giochi in tempo reale, sintetizzati all'avvio (nessun file audio).
// Sessione «ambient»: si mescola alla musica degli altri e tace col tasto silenzioso.

final class Sound {
    static let shared = Sound()

    enum Effect: CaseIterable {
        case kick, bigKick, boom, goal, jump, boost, pickup, shot, bigShot, hit, ko, zap, crash, beep, go, whistle
    }

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var buffers: [Effect: AVAudioPCMBuffer] = [:]
    private var lastPlayed: [Effect: TimeInterval] = [:]
    private let queue = DispatchQueue(label: "giochi.suoni", qos: .userInitiated)
    private var next = 0
    private var running = false
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!

    func start() {
        queue.async { [self] in
            guard !running else { return }
            // In chiamata la sessione è quella della voce (microfono e cancellazione dell'eco): non si tocca
            if !CallManager.busy {
                let session = AVAudioSession.sharedInstance()
                try? session.setCategory(.ambient, options: [.mixWithOthers])
                try? session.setActive(true)
            }
            if players.isEmpty {
                for _ in 0..<10 {
                    let p = AVAudioPlayerNode()
                    engine.attach(p)
                    engine.connect(p, to: engine.mainMixerNode, format: format)
                    players.append(p)
                }
                for e in Effect.allCases { buffers[e] = Self.render(e, format) }
            }
            engine.mainMixerNode.outputVolume = 0.85
            do {
                try engine.start()
                players.forEach { $0.play() }
                running = true
            } catch {
                running = false
            }
        }
    }

    /// Una chiamata è cominciata o finita: la sessione audio è cambiata e il motore va rimesso in moto.
    func audioSessionChanged() {
        queue.async { [self] in
            guard running else { return }
            if !CallManager.busy {
                try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
                try? AVAudioSession.sharedInstance().setActive(true)
            }
            if !engine.isRunning {
                try? engine.start()
                players.forEach { $0.play() }
            }
        }
    }

    func stop() {
        queue.async { [self] in
            guard running else { return }
            players.forEach { $0.stop() }
            engine.stop()
            running = false
        }
    }

    /// Suona un effetto; lo stesso effetto non si ripete prima di 45 millisecondi (raffiche di colpi).
    func play(_ e: Effect, volume: Float = 1) {
        queue.async { [self] in
            guard running, let b = buffers[e] else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if let t = lastPlayed[e], now - t < 0.045 { return }
            lastPlayed[e] = now
            let p = players[next]
            next = (next + 1) % players.count
            p.volume = volume
            p.scheduleBuffer(b, at: nil, options: .interrupts)
            if !p.isPlaying { p.play() }
        }
    }

    // MARK: - Sintesi

    private enum Wave { case sine, square, saw, triangle }

    private struct Synth {
        static let rate = 44100.0
        var s: [Double]
        var rng = SplitMix(state: 4242)

        init(_ seconds: Double) { s = [Double](repeating: 0, count: Int(seconds * Synth.rate)) }

        /// Nota che scivola da f0 a f1, con attacco rapido e coda che si spegne.
        mutating func tone(_ f0: Double, _ f1: Double, at start: Double = 0, dur: Double, vol: Double, decay: Double,
                           wave: Wave = .sine, attack: Double = 0.004) {
            var phase = 0.0
            let i0 = Int(start * Synth.rate), n = Int(dur * Synth.rate)
            for i in 0..<n where i0 + i < s.count {
                let t = Double(i) / Synth.rate
                let f = f0 * pow(f1 / f0, t / dur)
                phase += 2 * .pi * f / Synth.rate
                let x: Double
                switch wave {
                case .sine: x = sin(phase)
                case .square: x = sin(phase) >= 0 ? 0.7 : -0.7
                case .saw: x = (phase / .pi).truncatingRemainder(dividingBy: 2) - 1
                case .triangle: x = asin(sin(phase)) * 2 / .pi
                }
                let env = min(1, t / attack) * exp(-decay * t)
                s[i0 + i] += x * env * vol
            }
        }

        /// Rumore filtrato (più basso il filtro, più cupo): colpi, esplosioni, folla.
        mutating func noise(at start: Double = 0, dur: Double, vol: Double, decay: Double, filter: Double, attack: Double = 0.002) {
            var y = 0.0
            let i0 = Int(start * Synth.rate), n = Int(dur * Synth.rate)
            for i in 0..<n where i0 + i < s.count {
                let t = Double(i) / Synth.rate
                let x = Double(rng.next() % 20001) / 10000 - 1
                y += filter * (x - y)
                let env = min(1, t / attack) * exp(-decay * t)
                s[i0 + i] += y * env * vol * (1.2 / max(0.2, sqrt(filter)))
            }
        }
    }

    private static func render(_ e: Effect, _ format: AVAudioFormat) -> AVAudioPCMBuffer? {
        var x: Synth
        switch e {
        case .kick:
            x = Synth(0.2)
            x.tone(150, 55, dur: 0.18, vol: 0.9, decay: 22)
            x.noise(dur: 0.04, vol: 0.3, decay: 80, filter: 0.6)
        case .bigKick:
            x = Synth(0.3)
            x.tone(190, 48, dur: 0.26, vol: 1, decay: 13)
            x.noise(dur: 0.09, vol: 0.45, decay: 40, filter: 0.5)
        case .boom:
            x = Synth(1.0)
            x.noise(dur: 0.95, vol: 0.85, decay: 4.5, filter: 0.1)
            x.tone(75, 28, dur: 0.7, vol: 0.8, decay: 5.5)
            x.noise(dur: 0.06, vol: 0.5, decay: 60, filter: 0.8)
        case .goal:
            x = Synth(1.8)
            for (k, f) in [523.25, 659.25, 783.99, 1046.5].enumerated() {
                x.tone(f, f, at: Double(k) * 0.09, dur: 0.6, vol: 0.2, decay: 3, wave: .square)
            }
            x.noise(dur: 1.75, vol: 0.3, decay: 1.4, filter: 0.05, attack: 0.25)
        case .jump:
            x = Synth(0.14)
            x.tone(260, 640, dur: 0.13, vol: 0.4, decay: 12, wave: .triangle)
        case .boost:
            x = Synth(0.4)
            x.noise(dur: 0.38, vol: 0.45, decay: 6, filter: 0.18, attack: 0.04)
            x.tone(90, 170, dur: 0.38, vol: 0.18, decay: 5, wave: .saw)
        case .pickup:
            x = Synth(0.25)
            x.tone(880, 880, dur: 0.09, vol: 0.3, decay: 18)
            x.tone(1320, 1320, at: 0.07, dur: 0.17, vol: 0.3, decay: 12)
        case .shot:
            x = Synth(0.11)
            x.tone(1150, 300, dur: 0.1, vol: 0.3, decay: 22, wave: .square)
        case .bigShot:
            x = Synth(0.45)
            x.tone(620, 110, dur: 0.4, vol: 0.4, decay: 5, wave: .saw)
            x.noise(dur: 0.3, vol: 0.3, decay: 9, filter: 0.3)
        case .hit:
            x = Synth(0.1)
            x.noise(dur: 0.07, vol: 0.5, decay: 50, filter: 0.5)
            x.tone(230, 120, dur: 0.09, vol: 0.4, decay: 30)
        case .ko:
            x = Synth(0.6)
            x.tone(720, 90, dur: 0.55, vol: 0.28, decay: 4, wave: .square)
            x.noise(dur: 0.35, vol: 0.3, decay: 8, filter: 0.25)
        case .zap:
            x = Synth(0.07)
            x.tone(900, 1350, dur: 0.06, vol: 0.18, decay: 35)
        case .crash:
            x = Synth(0.7)
            x.noise(dur: 0.65, vol: 0.7, decay: 6, filter: 0.35)
            x.tone(420, 60, dur: 0.45, vol: 0.3, decay: 7, wave: .saw)
        case .beep:
            x = Synth(0.16)
            x.tone(660, 660, dur: 0.15, vol: 0.32, decay: 9, wave: .square)
        case .go:
            x = Synth(0.45)
            x.tone(990, 990, dur: 0.42, vol: 0.38, decay: 4, wave: .square)
        case .whistle:
            x = Synth(0.7)
            x.tone(2050, 2150, dur: 0.65, vol: 0.22, decay: 2.2)
            x.tone(2300, 2350, dur: 0.65, vol: 0.1, decay: 2.2)
        }
        guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(x.s.count)),
              let ch = b.floatChannelData?[0] else { return nil }
        b.frameLength = AVAudioFrameCount(x.s.count)
        let peak = max(1, x.s.map { abs($0) }.max() ?? 1)
        for i in x.s.indices { ch[i] = Float(x.s[i] / peak * 0.95) }
        return b
    }
}
