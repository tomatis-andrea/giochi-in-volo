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
    /// L'audio si è fermato da solo (telefonata vera…): chi usa il motore decide cosa fare.
    var onStopped: (() -> Void)?
    /// Cuffie collegate o staccate, o scelta cambiata: le schermate rileggono `routes` e `currentRoute`.
    var onRouteChange: (() -> Void)?
    /// Scelta fatta a mano (id di AudioRoute); nil = decide iOS (cuffie appena collegate, se no vivavoce).
    private var chosen: String?

    init(mixer: VoiceMixer) {
        self.mixer = mixer
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(interrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(configurationChanged), name: .AVAudioEngineConfigurationChange, object: engine)
        nc.addObserver(self, selector: #selector(routeChanged(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func start() throws {
        guard !running else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: Self.options(speaker: chosen == nil || chosen == AudioRoutes.speakerId))
        try? session.setPreferredIOBufferDuration(0.01)
        try session.setActive(true)
        applyChoice()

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

    /// Bluetooth in due modi: con il microfono delle cuffie (profilo delle telefonate) e, per le cuffie che
    /// sanno solo ascoltare, in alta qualità con il microfono del telefono. iOS preferisce il primo.
    private static func options(speaker: Bool) -> AVAudioSession.CategoryOptions {
        var o: AVAudioSession.CategoryOptions = [.allowBluetooth, .allowBluetoothA2DP, .mixWithOthers]
        if speaker { o.insert(.defaultToSpeaker) }
        return o
    }

    // MARK: - Cuffie, auto, iPhone, vivavoce

    /// Le scelte possibili adesso (cuffie collegate prima).
    var routes: [AudioRoute] {
        let s = AVAudioSession.sharedInstance()
        return AudioRoutes.list(inputs: (s.availableInputs ?? []).map(Self.port), outputs: s.currentRoute.outputs.map(Self.port))
    }

    /// Quella in uso adesso.
    var currentRoute: AudioRoute? {
        let r = AVAudioSession.sharedInstance().currentRoute
        let list = routes
        let id = AudioRoutes.current(input: r.inputs.first.map(Self.port), output: r.outputs.first.map(Self.port), in: list)
        return list.first { $0.id == id }
    }

    /// Sceglie dove sentire e da dove parlare. Le cuffie Bluetooth si scelgono dal loro microfono:
    /// iOS porta lì anche l'audio.
    func select(_ route: AudioRoute) {
        chosen = route.id
        applyChoice()
        onRouteChange?()
    }

    private func applyChoice() {
        let s = AVAudioSession.sharedInstance()
        let inputs = s.availableInputs ?? []
        let builtIn = inputs.first { $0.portType == .builtInMic }
        switch chosen {
        case nil:
            return
        case AudioRoutes.speakerId?:
            try? s.setCategory(.playAndRecord, mode: .voiceChat, options: Self.options(speaker: true))
            try? s.setPreferredInput(builtIn)
            try? s.overrideOutputAudioPort(.speaker)
        case AudioRoutes.receiverId?:
            try? s.setCategory(.playAndRecord, mode: .voiceChat, options: Self.options(speaker: false))
            try? s.setPreferredInput(builtIn)
            try? s.overrideOutputAudioPort(.none)
        case let id?:
            try? s.setCategory(.playAndRecord, mode: .voiceChat, options: Self.options(speaker: false))
            try? s.overrideOutputAudioPort(.none)
            if let port = inputs.first(where: { $0.uid == id }) {
                try? s.setPreferredInput(port)
            } else if s.currentRoute.outputs.contains(where: { $0.uid == id }) {
                // Cuffie solo per ascoltare: il microfono resta quello del telefono
                try? s.setPreferredInput(builtIn)
            } else {
                chosen = nil   // non c'è più (staccata): decide iOS
            }
        }
    }

    private static func port(_ p: AVAudioSessionPortDescription) -> AudioPort {
        let kind: AudioPort.Kind
        switch p.portType {
        case .builtInMic: kind = .builtInMic
        case .builtInReceiver: kind = .receiver
        case .builtInSpeaker: kind = .speaker
        case .bluetoothHFP: kind = .bluetooth
        case .bluetoothA2DP, .bluetoothLE: kind = .bluetoothListen
        case .headsetMic: kind = .wiredHeadset
        case .headphones: kind = .headphones
        case .carAudio: kind = .car
        case .usbAudio: kind = .usb
        default: kind = .other
        }
        return AudioPort(kind: kind, uid: p.uid, name: p.portName)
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
                try self.start()
            } catch {
                self.onStopped?()
            }
        }
    }
}

extension VoiceEngine {
    @objc fileprivate func routeChanged(_ n: Notification) {
        let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
        let reason = raw.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
        DispatchQueue.main.async {
            // Cuffie scelte a mano e poi staccate: si torna a quello che decide iOS
            if reason == .oldDeviceUnavailable, let c = self.chosen, c != AudioRoutes.speakerId, c != AudioRoutes.receiverId,
               !self.routes.contains(where: { $0.id == c }) {
                self.chosen = nil
            }
            // Cuffie appena collegate: vincono loro, come in una telefonata
            if reason == .newDeviceAvailable { self.chosen = nil }
            self.onRouteChange?()
        }
    }
}

enum CallError: Error { case noMicrophone }
