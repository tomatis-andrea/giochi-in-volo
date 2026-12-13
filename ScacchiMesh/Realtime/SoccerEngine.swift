import Foundation

// Turbo Calcio: il motore che gira sul telefono host.

enum SoccerC {
    static let w = 600.0, h = 900.0, goalW = 200.0, carR = 22.0, ballR = 18.0, matchTime = 120.0
}

struct SoccerFrame: Codable {
    var c: [[Double]]     // macchine: x, y, angolo, turbo
    var b: [Double]       // palla: x, y
    var s: [Int]          // punteggio [blu, arancio]
    var t: Double         // secondi rimasti
    var m: String?        // messaggio grande al centro
    var o: Bool           // finita
    var ot: Bool          // golden gol
}

final class SoccerEngine: RealtimeEngine {
    struct Car {
        var x: Double
        var y: Double
        var a: Double
        var vx = 0.0
        var vy = 0.0
        var boost = 100.0
    }

    let players: Int
    var cars: [Car] = []
    var bx = SoccerC.w / 2, by = SoccerC.h / 2, bvx = 0.0, bvy = 0.0
    var score = [0, 0]
    var time = SoccerC.matchTime
    var overtime = false
    var pause = 2.0
    var msg: String? = "Pronti… via!"
    var over = false

    init(players: Int) {
        self.players = max(2, min(4, players))
        kickoff()
    }

    static func team(_ i: Int) -> Int { i % 2 }   // 0 = blu (difende in basso), 1 = arancio

    func kickoff() {
        cars = (0..<players).map { i in
            let t = SoccerEngine.team(i)
            let slot = i / 2
            let teamSize = t == 0 ? (players + 1) / 2 : players / 2
            let x = teamSize == 1 ? SoccerC.w / 2 : (slot == 0 ? SoccerC.w * 0.3 : SoccerC.w * 0.7)
            let y = t == 0 ? SoccerC.h * 0.8 : SoccerC.h * 0.2
            return Car(x: x, y: y, a: t == 0 ? -Double.pi / 2 : Double.pi / 2)
        }
        bx = SoccerC.w / 2; by = SoccerC.h / 2; bvx = 0; bvy = 0
    }

    var isOver: Bool { over }
    var wantsFrame: Bool { true }

    func step(dt: Double, inputs: [Int: RTInput]) {
        if over { return }
        if pause > 0 {
            pause -= dt
            if pause <= 0 { msg = nil }
            return
        }
        if !overtime {
            time -= dt
            if time <= 0 {
                time = 0
                if score[0] != score[1] { finish(); return }
                overtime = true
                msg = "Golden gol!"
                pause = 1.5
                kickoff()
                return
            }
        }
        for i in cars.indices { drive(i, inputs[i], dt) }
        for i in cars.indices { for j in cars.indices where j > i { collideCars(i, j) } }
        moveBall(dt)
    }

    private func drive(_ i: Int, _ input: RTInput?, _ dt: Double) {
        var c = cars[i]
        let ix = Double(input?.x ?? 0), iy = Double(input?.y ?? 0)
        let m = min(1, hypot(ix, iy))
        let boosting = (input?.b ?? false) && c.boost > 1
        if m > 0.15 {
            var d = atan2(iy, ix) - c.a
            while d > Double.pi { d -= 2 * Double.pi }
            while d < -Double.pi { d += 2 * Double.pi }
            let turn = 6.0 * dt
            c.a += max(-turn, min(turn, d))
        }
        let throttle = boosting ? 1.0 : (m > 0.15 ? m : 0)
        let acc = (boosting ? 1500.0 : 800.0) * throttle
        c.vx += cos(c.a) * acc * dt
        c.vy += sin(c.a) * acc * dt
        c.boost = boosting ? max(0, c.boost - 45 * dt) : min(100, c.boost + 12 * dt)

        // Aderenza: la macchina va dove punta, non scivola di lato.
        let fx = cos(c.a), fy = sin(c.a)
        let fwd = (c.vx * fx + c.vy * fy) * exp(-1.2 * dt)
        let side = (-c.vx * fy + c.vy * fx) * exp(-7 * dt)
        c.vx = fwd * fx - side * fy
        c.vy = fwd * fy + side * fx
        let maxS = boosting ? 680.0 : 430.0
        let sp = hypot(c.vx, c.vy)
        if sp > maxS {
            let k = max(maxS / sp, exp(-3 * dt))
            c.vx *= k; c.vy *= k
        }
        c.x += c.vx * dt
        c.y += c.vy * dt
        let r = SoccerC.carR
        if c.x < r { c.x = r; c.vx = abs(c.vx) * 0.3 }
        if c.x > SoccerC.w - r { c.x = SoccerC.w - r; c.vx = -abs(c.vx) * 0.3 }
        if c.y < r { c.y = r; c.vy = abs(c.vy) * 0.3 }
        if c.y > SoccerC.h - r { c.y = SoccerC.h - r; c.vy = -abs(c.vy) * 0.3 }
        cars[i] = c
    }

    private func collideCars(_ i: Int, _ j: Int) {
        let dx = cars[j].x - cars[i].x, dy = cars[j].y - cars[i].y
        let dist = hypot(dx, dy), minD = 2 * SoccerC.carR
        guard dist < minD, dist > 0.001 else { return }
        let nx = dx / dist, ny = dy / dist
        let push = (minD - dist) / 2
        cars[i].x -= nx * push; cars[i].y -= ny * push
        cars[j].x += nx * push; cars[j].y += ny * push
        let rel = (cars[i].vx - cars[j].vx) * nx + (cars[i].vy - cars[j].vy) * ny
        if rel > 0 {
            cars[i].vx -= nx * rel; cars[i].vy -= ny * rel
            cars[j].vx += nx * rel; cars[j].vy += ny * rel
        }
    }

    private func moveBall(_ dt: Double) {
        bvx *= exp(-0.45 * dt)
        bvy *= exp(-0.45 * dt)
        bx += bvx * dt
        by += bvy * dt
        for i in cars.indices { hitBall(i) }
        let sp = hypot(bvx, bvy)
        if sp > 1100 { bvx *= 1100 / sp; bvy *= 1100 / sp }

        let r = SoccerC.ballR
        let left = SoccerC.w / 2 - SoccerC.goalW / 2, right = SoccerC.w / 2 + SoccerC.goalW / 2
        let inMouth = bx > left && bx < right
        if bx < r { bx = r; bvx = abs(bvx) * 0.85 }
        if bx > SoccerC.w - r { bx = SoccerC.w - r; bvx = -abs(bvx) * 0.85 }
        if by < r {
            if inMouth {
                bx = min(max(bx, left + r), right - r)
                if by < -r { goal(0); return }
            } else { by = r; bvy = abs(bvy) * 0.85 }
        }
        if by > SoccerC.h - r {
            if inMouth {
                bx = min(max(bx, left + r), right - r)
                if by > SoccerC.h + r { goal(1); return }
            } else { by = SoccerC.h - r; bvy = -abs(bvy) * 0.85 }
        }
    }

    private func hitBall(_ i: Int) {
        let c = cars[i]
        let dx = bx - c.x, dy = by - c.y
        let dist = hypot(dx, dy), minD = SoccerC.carR + SoccerC.ballR
        guard dist < minD, dist > 0.001 else { return }
        let nx = dx / dist, ny = dy / dist
        bx = c.x + nx * minD
        by = c.y + ny * minD
        let rel = (c.vx - bvx) * nx + (c.vy - bvy) * ny
        if rel > 0 {
            let j = rel * 1.6 + 60
            bvx += nx * j; bvy += ny * j
            cars[i].vx -= nx * rel * 0.25
            cars[i].vy -= ny * rel * 0.25
        }
    }

    // team = squadra che segna (0 = blu segna in alto)
    func goal(_ team: Int) {
        score[team] += 1
        msg = team == 0 ? "GOL dei Blu!" : "GOL degli Arancio!"
        if overtime { finish(); return }
        pause = 2.5
        kickoff()
    }

    private func finish() {
        over = true
        if score[0] == score[1] { msg = "Pareggio!" } else { msg = score[0] > score[1] ? "Vincono i Blu!" : "Vincono gli Arancio!" }
    }

    func frameData() -> Data {
        encodeFrame(SoccerFrame(c: cars.map { [round1($0.x), round1($0.y), (($0.a * 100).rounded() / 100), round1($0.boost)] },
                           b: [round1(bx), round1(by)], s: score, t: round1(time), m: msg, o: over, ot: overtime))
    }

    func result(names: [String]) -> String {
        func team(_ t: Int) -> String {
            (0..<players).filter { SoccerEngine.team($0) == t }.map { playerName(names, $0) }.joined(separator: " e ")
        }
        let line = "Blu \(score[0]) – \(score[1]) Arancio"
        if score[0] == score[1] { return "Pareggio! \(line)" }
        let w = score[0] > score[1] ? 0 : 1
        return "Vince \(team(w))! \(line)"
    }
}
