import Foundation

// Giochi in tempo reale: il telefono del primo giocatore seduto ("host") fa girare la partita
// 30 volte al secondo e manda a tutti la scena; gli altri mandano solo il joystick e i pulsanti.

struct RTInput: Codable, Equatable {
    var p: Int          // posto del giocatore
    var x: Float        // joystick, da -1 a 1 (y verso il basso)
    var y: Float
    var a: Bool         // pulsante principale
    var b: Bool         // pulsante secondario
}

struct RTPacket: Codable {
    var g: String       // gameId: i pacchetti di partite vecchie si ignorano
    var s: Int          // numero progressivo delle scene (millisecondi), per scartare quelle vecchie
    var i: RTInput?
    var f: Data?
}

protocol RealtimeEngine: AnyObject {
    func step(dt: Double, inputs: [Int: RTInput])
    func frameData() -> Data
    var isOver: Bool { get }
    var wantsFrame: Bool { get }
    func result(names: [String]) -> String
}

func makeEngine(_ kind: GameKind, players: Int, seed: UInt64) -> RealtimeEngine? {
    switch kind {
    case .soccer: return SoccerEngine(players: players)
    case .arena: return ArenaEngine(players: players, seed: seed)
    case .trails: return TrailsEngine(players: players)
    case .snake: return SnakeEngine(players: players, seed: seed)
    default: return nil
    }
}

// Aiuti comuni a tutti i motori.

/// Una cifra decimale: le scene viaggiano 30 volte al secondo, meglio leggere.
func round1(_ v: Double) -> Double { (v * 10).rounded() / 10 }

func playerName(_ names: [String], _ i: Int) -> String { i < names.count ? names[i] : "Giocatore \(i + 1)" }

func encodeFrame<T: Encodable>(_ v: T) -> Data { (try? JSONEncoder().encode(v)) ?? Data() }

// MARK: - Motore sul telefono host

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
