import Foundation

// Dove si sente e da dove si parla in chiamata: cuffie Bluetooth (AirPods…), cuffie col filo, auto,
// iPhone all'orecchio, vivavoce. Qui solo la scelta di cosa mostrare e di cosa è attivo, senza audio
// (così si prova con i test); a cambiare davvero ci pensa VoiceEngine.

/// Una porta audio come la vede iOS, ridotta a ciò che serve.
struct AudioPort: Equatable {
    enum Kind: Equatable {
        case builtInMic, receiver, speaker
        case bluetooth          // cuffie con microfono (profilo per le telefonate): si sente e si parla da lì
        case bluetoothListen    // cuffie Bluetooth solo per ascoltare: si parla dal microfono del telefono
        case wiredHeadset       // microfono delle cuffie col filo
        case headphones         // uscita delle cuffie col filo
        case car, usb, other
    }
    let kind: Kind
    let uid: String
    let name: String
}

struct AudioRoute: Identifiable, Equatable {
    enum Kind: Equatable { case receiver, speaker, bluetooth, wired, car, other }
    let id: String
    let name: String
    let kind: Kind

    var icon: String {
        switch kind {
        case .receiver: return "iphone"
        case .speaker: return "speaker.wave.3.fill"
        case .wired: return "headphones"
        case .car: return "car.fill"
        case .other: return "hifispeaker.fill"
        case .bluetooth:
            let n = name.lowercased()
            if n.contains("airpods max") { return "airpodsmax" }
            if n.contains("airpods pro") { return "airpodspro" }
            if n.contains("airpods") { return "airpods" }
            return "headphones"
        }
    }

    /// Cuffie o auto: la voce non esce dall'altoparlante del telefono.
    var isExternal: Bool { kind != .receiver && kind != .speaker }
}

enum AudioRoutes {
    static let receiverId = "iphone"
    static let speakerId = "vivavoce"

    /// Scelte da mostrare: prima cuffie e auto collegate, poi iPhone all'orecchio e vivavoce.
    /// `inputs` sono i microfoni disponibili, `outputs` le uscite del percorso di adesso.
    static func list(inputs: [AudioPort], outputs: [AudioPort]) -> [AudioRoute] {
        var routes: [AudioRoute] = []
        func add(_ r: AudioRoute?) {
            guard let r, !routes.contains(where: { $0.id == r.id }) else { return }
            routes.append(r)
        }
        for p in inputs { add(route(for: p)) }
        // Uscite senza microfono (cuffie solo per ascoltare, cuffie col filo senza microfono)
        for p in outputs where !inputs.contains(where: { same($0, p) }) { add(route(for: p)) }
        // Con le cuffie col filo attaccate iOS non usa l'altoparlante all'orecchio
        let wired = inputs.contains { $0.kind == .wiredHeadset } || outputs.contains { $0.kind == .headphones }
        if !wired { add(AudioRoute(id: receiverId, name: "iPhone", kind: .receiver)) }
        add(AudioRoute(id: speakerId, name: "Vivavoce", kind: .speaker))
        return routes
    }

    /// Quale scelta è attiva adesso, dal percorso corrente (microfono e uscita in uso).
    static func current(input: AudioPort?, output: AudioPort?, in routes: [AudioRoute]) -> String? {
        guard let output else { return nil }
        switch output.kind {
        case .speaker: return speakerId
        case .receiver: return receiverId
        default: break
        }
        if routes.contains(where: { $0.id == output.uid }) { return output.uid }
        // Stesse cuffie viste come microfono: l'identificativo dell'uscita può essere un po' diverso
        if let input, same(input, output), routes.contains(where: { $0.id == input.uid }) { return input.uid }
        return nil
    }

    /// Microfono e uscita dello stesso apparecchio (cuffie Bluetooth, cuffie col filo).
    private static func same(_ input: AudioPort, _ output: AudioPort) -> Bool {
        if input.uid == output.uid { return true }
        let bt: [AudioPort.Kind] = [.bluetooth, .bluetoothListen]
        if bt.contains(input.kind) && bt.contains(output.kind) { return input.name == output.name }
        return input.kind == .wiredHeadset && output.kind == .headphones
    }

    private static func route(for p: AudioPort) -> AudioRoute? {
        switch p.kind {
        case .builtInMic, .receiver, .speaker: return nil
        case .bluetooth, .bluetoothListen: return AudioRoute(id: p.uid, name: p.name, kind: .bluetooth)
        case .wiredHeadset, .headphones: return AudioRoute(id: p.uid, name: "Cuffie col filo", kind: .wired)
        case .car: return AudioRoute(id: p.uid, name: p.name.isEmpty ? "Auto" : p.name, kind: .car)
        case .usb, .other: return AudioRoute(id: p.uid, name: p.name, kind: .other)
        }
    }
}
