import AVFoundation

// Microfono e altoparlante della chiamata. Sessione «voiceChat»: iOS toglie l'eco (come in FaceTime),
// così si può parlare a vivavoce senza che gli altri sentano sé stessi. La voce esce a 16 kHz mono
// verso `onCapture`; quella degli altri la prende il motore dal mixer, a pezzetti, quando serve.
final class VoiceEngine {
    private let engine = AVAudioEngine()
    private let mixer: VoiceMixer
    private var source: AVAudioSourceNode?
    private var converter: AVAudioConverter?
    private let voiceFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: VoiceC.sampleRate,
                                            channels: 1, interleaved: false)!
    private(set) var running = false
    var onCapture: (([Float]) -> Void)?
    /// L'audio si è fermato da solo (telefonata vera, cuffie staccate…): chi usa il motore decide cosa fare.
    var onStopped: (() -> Void)?

    init(mixer: VoiceMixer) {
        self.mixer = mixer
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(interrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(configurationChanged), name: .AVAudioEngineConfigurationChange, object: engine)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    private var speaker = true

    func start(speaker: Bool) throws {
        guard !running else { return }
        self.speaker = speaker
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: Self.options(speaker: speaker))
        try? session.setPreferredIOBufferDuration(0.01)
        try session.setActive(true)

        let input = engine.inputNode
        try? input.setVoiceProcessingEnabled(true)
        let inFormat = input.outputFormat(forBus: 0)
        guard inFormat.sampleRate > 0, inFormat.channelCount > 0 else { throw CallError.noMicrophone }
        converter = AVAudioConverter(from: inFormat, to: voiceFormat)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: inFormat) { [weak self] buffer, _ in
            self?.capture(buffer)
        }

        if source == nil {
            let mixer = self.mixer
            let node = AVAudioSourceNode(format: voiceFormat) { _, _, frames, list -> OSStatus in
                let buffers = UnsafeMutableAudioBufferListPointer(list)
                guard let data = buffers.first?.mData else { return noErr }
                mixer.pull(into: data.assumingMemoryBound(to: Float.self), count: Int(frames))
                return noErr
            }
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: voiceFormat)
            source = node
        }
        engine.prepare()
        try engine.start()
        running = true
    }

    func stop() {
        guard running else { return }
        running = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func options(speaker: Bool) -> AVAudioSession.CategoryOptions {
        var o: AVAudioSession.CategoryOptions = [.allowBluetooth, .mixWithOthers]
        if speaker { o.insert(.defaultToSpeaker) }
        return o
    }

    /// Vivavoce o auricolare (con le cuffie collegate vanno comunque le cuffie). Con «defaultToSpeaker»
    /// iOS tornerebbe sempre all'altoparlante: l'opzione va tolta, non basta l'override.
    func setSpeaker(_ on: Bool) {
        speaker = on
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .voiceChat, options: Self.options(speaker: on))
        try? session.overrideOutputAudioPort(on ? .speaker : .none)
    }

    private func capture(_ buffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let ratio = voiceFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 32)
        guard let out = AVAudioPCMBuffer(pcmFormat: voiceFormat, frameCapacity: capacity) else { return }
        var given = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let ch = out.floatChannelData, out.frameLength > 0 else { return }
        onCapture?(Array(UnsafeBufferPointer(start: ch[0], count: Int(out.frameLength))))
    }

    @objc private func interrupted(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: raw) == .began, running else { return }
        DispatchQueue.main.async { self.stop(); self.onStopped?() }
    }

    @objc private func configurationChanged() {
        // Cambio di uscita (cuffie, AirPods): il motore si ferma e va fatto ripartire
        guard running else { return }
        DispatchQueue.main.async {
            guard self.running else { return }
            self.running = false
            do {
                try self.start(speaker: self.speaker)
            } catch {
                self.onStopped?()
            }
        }
    }
}

enum CallError: Error { case noMicrophone }
