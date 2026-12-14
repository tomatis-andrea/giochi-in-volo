import Foundation

// Motore sul telefono host: fa girare la partita 30 volte al secondo e manda le scene a tutti.

final class RealtimeHost {
    private(set) var engine: RealtimeEngine?
    private var inputs: [Int: RTInput] = [:]
    private var timer: Timer?
    private weak var mesh: Mesh?
    private var gameId = ""

    func start(mesh: Mesh) {
        guard engine == nil || gameId != mesh.state.gameId else { return }
        stop()
        guard let e = makeEngine(mesh.state.kind, players: mesh.state.players.count, seed: stableSeed(mesh.state.gameId)) else { return }
        self.mesh = mesh
        e.names = mesh.state.players
        // Anteprime e video automatici: il computer guida anche i posti delle persone
        if UserDefaults.standard.bool(forKey: "giochi.autopilot") { e.autopilot = Set(0..<mesh.state.players.count) }
        engine = e
        gameId = mesh.state.gameId
        inputs = [:]
        mesh.onInput = { [weak self] i in self?.inputs[i.p] = i }
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        engine = nil
        mesh?.onInput = nil
    }

    private func tick() {
        guard let e = engine, let mesh else { return }
        guard mesh.state.gameId == gameId, mesh.isRealtimeRunning else { stop(); return }
        e.step(dt: 1.0 / 30, inputs: inputs)
        if e.wantsFrame || e.isOver { mesh.sendFrame(e.frameData()) }
        if e.isOver {
            let text = e.result(names: mesh.state.players)
            // Lascia vedere la scena finale per un attimo, poi registra il risultato per tutti.
            timer?.invalidate()
            timer = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                self?.mesh?.finishRealtime(text)
                self?.engine = nil
            }
        }
    }
}
