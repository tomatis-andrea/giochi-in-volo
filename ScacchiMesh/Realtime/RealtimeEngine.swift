import Foundation

// Giochi in tempo reale: il telefono del primo giocatore seduto ("host") fa girare la partita
// 30 volte al secondo e manda a tutti la scena; gli altri mandano solo i comandi.
// I posti liberi li prende il computer, così si gioca anche da soli.

struct RTInput: Codable, Equatable {
    var p: Int              // posto del giocatore
    var x: Float = 0        // joystick di movimento, da -1 a 1 (y verso il basso, come lo schermo)
    var y: Float = 0
    var a: Bool = false     // pulsante A tenuto premuto
    var b: Bool = false     // pulsante B tenuto premuto
    var ax: Float = 0       // mira (joystick di destra), da -1 a 1
    var ay: Float = 0
    var na: Int = 0         // pressioni di A contate dall'inizio: un colpo non si perde anche se salta un pacchetto
    var nb: Int = 0         // pressioni di B
    var c: Int = 0          // personaggio scelto (Rissa in Arena)

    /// Joystick con la y verso l'alto (per i giochi visti di lato).
    var stickUp: V2 { V2(Double(x), -Double(y)) }
    var stick: V2 { V2(Double(x), Double(y)) }
    var aim: V2 { V2(Double(ax), Double(ay)) }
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
    /// Posti guidati dal computer anche se seduti (anteprime e video automatici).
    var autopilot: Set<Int> { get set }
    /// Nomi delle persone sedute, per i messaggi («GOL di Luca!»).
    var names: [String] { get set }
}

func makeEngine(_ kind: GameKind, players: Int, seed: UInt64) -> RealtimeEngine? {
    switch kind {
    case .soccer: return SoccerEngine(players: players, seed: seed)
    case .arena: return ArenaEngine(players: players, seed: seed)
    case .trails: return TrailsEngine(players: players, seed: seed)
    case .snake: return SnakeEngine(players: players, seed: seed)
    default: return nil
    }
}

// MARK: - Aiuti comuni a tutti i motori

/// Una cifra decimale: le scene viaggiano 30 volte al secondo, meglio leggere.
func round1(_ v: Double) -> Double { (v * 10).rounded() / 10 }
func round2(_ v: Double) -> Double { (v * 100).rounded() / 100 }

func playerName(_ names: [String], _ i: Int) -> String { i < names.count ? names[i] : "Giocatore \(i + 1)" }

func encodeFrame<T: Encodable>(_ v: T) -> Data { (try? JSONEncoder().encode(v)) ?? Data() }

/// Riconosce le nuove pressioni di un pulsante dai contatori che arrivano con i comandi.
struct PressCounter {
    private var seen: [Int: Int] = [:]

    /// true una volta per ogni nuova pressione (al massimo una per passo: niente raffiche arretrate).
    mutating func pressed(_ seat: Int, _ count: Int) -> Bool {
        let last = seen[seat] ?? 0
        seen[seat] = count
        return count > last
    }
}

/// Generatore pseudo-casuale con seme: tutti i motori lo usano per essere ripetibili nei test.
extension SplitMix {
    mutating func unit() -> Double { Double(next() % 1_000_000) / 1_000_000 }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
}

// MARK: - Vettori 2D

struct V2: Equatable, Codable {
    var x: Double
    var y: Double

    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }

    static let zero = V2(0, 0)
    static func + (a: V2, b: V2) -> V2 { V2(a.x + b.x, a.y + b.y) }
    static func - (a: V2, b: V2) -> V2 { V2(a.x - b.x, a.y - b.y) }
    static func * (a: V2, k: Double) -> V2 { V2(a.x * k, a.y * k) }
    static func / (a: V2, k: Double) -> V2 { V2(a.x / k, a.y / k) }
    static prefix func - (a: V2) -> V2 { V2(-a.x, -a.y) }
    static func += (a: inout V2, b: V2) { a = a + b }
    static func -= (a: inout V2, b: V2) { a = a - b }

    func dot(_ b: V2) -> Double { x * b.x + y * b.y }
    func cross(_ b: V2) -> Double { x * b.y - y * b.x }
    var len: Double { (x * x + y * y).squareRoot() }
    var len2: Double { x * x + y * y }
    var normalized: V2 { let l = len; return l > 1e-9 ? self / l : .zero }
    var angle: Double { atan2(y, x) }
    /// Perpendicolare a sinistra (ruotato di 90° in senso antiorario).
    var perp: V2 { V2(-y, x) }
    static func dir(_ a: Double) -> V2 { V2(cos(a), sin(a)) }
    func dist(_ b: V2) -> Double { (self - b).len }
    func clamped(_ maxLen: Double) -> V2 { let l = len; return l > maxLen ? self * (maxLen / l) : self }
}

/// Differenza tra due angoli nel verso più corto, tra -π e π.
func angleDiff(_ to: Double, _ from: Double) -> Double {
    var d = (to - from).truncatingRemainder(dividingBy: 2 * .pi)
    if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
    return d
}

func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, v)) }

/// Punto del segmento a-b più vicino a p.
func closestOnSegment(_ a: V2, _ b: V2, _ p: V2) -> V2 {
    let ab = b - a
    let l2 = ab.len2
    if l2 < 1e-12 { return a }
    return a + ab * clamp((p - a).dot(ab) / l2, 0, 1)
}

/// Punti più vicini tra due segmenti (p1-q1 e p2-q2).
func closestBetweenSegments(_ p1: V2, _ q1: V2, _ p2: V2, _ q2: V2) -> (V2, V2) {
    let d1 = q1 - p1, d2 = q2 - p2, r = p1 - p2
    let a = d1.len2, e = d2.len2, f = d2.dot(r)
    var s = 0.0, t = 0.0
    if a <= 1e-9 && e <= 1e-9 {
        return (p1, p2)
    } else if a <= 1e-9 {
        t = clamp(f / e, 0, 1)
    } else {
        let c = d1.dot(r)
        if e <= 1e-9 {
            s = clamp(-c / a, 0, 1)
        } else {
            let b = d1.dot(d2)
            let denom = a * e - b * b
            s = denom > 1e-9 ? clamp((b * f - c * e) / denom, 0, 1) : 0
            t = (b * s + f) / e
            if t < 0 { t = 0; s = clamp(-c / a, 0, 1) } else if t > 1 { t = 1; s = clamp((b - c) / a, 0, 1) }
        }
    }
    return (p1 + d1 * s, p2 + d2 * t)
}
