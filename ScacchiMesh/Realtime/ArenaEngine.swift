import Foundation

// Rissa in Arena: il motore che gira sul telefono host.

struct ArenaRect {
    let x: Double, y: Double, w: Double, h: Double
    func contains(_ px: Double, _ py: Double) -> Bool { px >= x && px <= x + w && py >= y && py <= y + h }
}

enum ArenaC {
    static let w = 600.0, h = 900.0, r = 20.0, speed = 230.0
    static let bulletSpeed = 650.0, range = 430.0, damage = 25.0, matchTime = 120.0, koToWin = 10
    static let blocks: [ArenaRect] = [
        ArenaRect(x: 90, y: 180, w: 140, h: 36), ArenaRect(x: 370, y: 180, w: 140, h: 36),
        ArenaRect(x: 250, y: 400, w: 100, h: 100),
        ArenaRect(x: 0, y: 432, w: 110, h: 36), ArenaRect(x: 490, y: 432, w: 110, h: 36),
        ArenaRect(x: 90, y: 684, w: 140, h: 36), ArenaRect(x: 370, y: 684, w: 140, h: 36),
    ]
    static let spawns: [(Double, Double)] = [(60, 840), (540, 60), (540, 840), (60, 60)]
}

struct ArenaFrame: Codable {
    var p: [[Double]]     // x, y, vita, vivo(1/0), colpi, super, KO, direzione
    var b: [[Double]]     // proiettili: x, y, proprietario, velocità x, velocità y
    var t: Double
    var m: String?
    var o: Bool
}

final class ArenaEngine: RealtimeEngine {
    struct Fighter {
        var x: Double, y: Double
        var hp = 100.0
        var alive = true
        var respawn = 0.0
        var ammo = 3.0
        var superCharge = 0.0
        var kos = 0
        var face = 0.0
        var sinceHit = 10.0
        var prevA = false
        var prevB = false
    }

    struct Bullet {
        var x: Double, y: Double, vx: Double, vy: Double
        var owner: Int
        var left: Double
        var damage: Double
    }

    let players: Int
    var fighters: [Fighter]
    var bullets: [Bullet] = []
    var time = ArenaC.matchTime
    var msg: String? = "Combattete!"
    var msgTimer = 1.5
    var over = false

    init(players: Int, seed: UInt64) {
        self.players = max(2, min(4, players))
        fighters = (0..<self.players).map { i in
            let s = ArenaC.spawns[i]
            return Fighter(x: s.0, y: s.1, face: s.1 > 450 ? -Double.pi / 2 : Double.pi / 2)
        }
    }

    var isOver: Bool { over }
    var wantsFrame: Bool { true }

    static func blocked(_ x: Double, _ y: Double) -> Bool {
        x < 0 || y < 0 || x > ArenaC.w || y > ArenaC.h || ArenaC.blocks.contains { $0.contains(x, y) }
    }

    // Spinge un cerchio fuori dai blocchi e dentro l'arena.
    static func resolve(_ x: inout Double, _ y: inout Double, _ r: Double) {
        x = min(max(x, r), ArenaC.w - r)
        y = min(max(y, r), ArenaC.h - r)
        for b in ArenaC.blocks {
            let cx = min(max(x, b.x), b.x + b.w), cy = min(max(y, b.y), b.y + b.h)
            let dx = x - cx, dy = y - cy
            let d = hypot(dx, dy)
            if d < r {
                if d > 0.001 {
                    x = cx + dx / d * r
                    y = cy + dy / d * r
                } else {
                    // centro dentro il blocco: esce dal lato più vicino
                    let opts = [(x - b.x, -1.0, 0.0), (b.x + b.w - x, 1.0, 0.0), (y - b.y, 0.0, -1.0), (b.y + b.h - y, 0.0, 1.0)]
                    let best = opts.min { $0.0 < $1.0 }!
                    x += best.1 * (best.0 + r)
                    y += best.2 * (best.0 + r)
                }
            }
        }
    }

    func step(dt: Double, inputs: [Int: RTInput]) {
        if over { return }
        if msgTimer > 0 { msgTimer -= dt; if msgTimer <= 0 { msg = nil } }
        time -= dt
        if time <= 0 { time = 0; finish(); return }

        for i in fighters.indices {
            var f = fighters[i]
            let input = inputs[i]
            if !f.alive {
                f.respawn -= dt
                if f.respawn <= 0 {
                    let s = ArenaC.spawns[i]
                    f.x = s.0; f.y = s.1; f.hp = 100; f.alive = true; f.ammo = 3; f.sinceHit = 10
                }
                f.prevA = input?.a ?? false
                f.prevB = input?.b ?? false
                fighters[i] = f
                continue
            }
            let ix = Double(input?.x ?? 0), iy = Double(input?.y ?? 0)
            let m = min(1, hypot(ix, iy))
            if m > 0.12 {
                let a = atan2(iy, ix)
                f.face = a
                f.x += cos(a) * ArenaC.speed * m * dt
                f.y += sin(a) * ArenaC.speed * m * dt
                ArenaEngine.resolve(&f.x, &f.y, ArenaC.r)
            }
            f.ammo = min(3, f.ammo + 0.9 * dt)
            f.sinceHit += dt
            if f.sinceHit > 3 && f.hp < 100 { f.hp = min(100, f.hp + 20 * dt) }

            let a = input?.a ?? false, b = input?.b ?? false
            if a && !f.prevA && f.ammo >= 1 {
                f.ammo -= 1
                let aim = aimAngle(i, f)
                f.face = aim
                for spread in [-0.07, 0.0, 0.07] {
                    bullets.append(Bullet(x: f.x + cos(aim + spread) * 24, y: f.y + sin(aim + spread) * 24,
                                          vx: cos(aim + spread) * ArenaC.bulletSpeed, vy: sin(aim + spread) * ArenaC.bulletSpeed,
                                          owner: i, left: ArenaC.range, damage: ArenaC.damage / 2))
                }
            }
            if b && !f.prevB && f.superCharge >= 100 {
                f.superCharge = 0
                for k in 0..<12 {
                    let ang = Double(k) / 12 * 2 * Double.pi
                    bullets.append(Bullet(x: f.x, y: f.y, vx: cos(ang) * ArenaC.bulletSpeed * 0.8, vy: sin(ang) * ArenaC.bulletSpeed * 0.8,
                                          owner: i, left: ArenaC.range * 0.8, damage: 30))
                }
            }
            f.prevA = a
            f.prevB = b
            fighters[i] = f
        }
        moveBullets(dt)
    }

    // Mira automatica: il nemico vivo più vicino a portata, altrimenti dove guardi.
    private func aimAngle(_ i: Int, _ f: Fighter) -> Double {
        var best: (Double, Double)? = nil
        for (j, o) in fighters.enumerated() where j != i && o.alive {
            let d = hypot(o.x - f.x, o.y - f.y)
            if d < ArenaC.range + 40, best == nil || d < best!.0 { best = (d, atan2(o.y - f.y, o.x - f.x)) }
        }
        return best?.1 ?? f.face
    }

    private func moveBullets(_ dt: Double) {
        var keep: [Bullet] = []
        for var b in bullets {
            b.x += b.vx * dt
            b.y += b.vy * dt
            b.left -= hypot(b.vx, b.vy) * dt
            if b.left <= 0 || ArenaEngine.blocked(b.x, b.y) { continue }
            var hit = false
            for j in fighters.indices where j != b.owner && fighters[j].alive {
                if hypot(fighters[j].x - b.x, fighters[j].y - b.y) < ArenaC.r + 6 {
                    hit = true
                    fighters[j].hp -= b.damage
                    fighters[j].sinceHit = 0
                    fighters[b.owner].superCharge = min(100, fighters[b.owner].superCharge + 10)
                    if fighters[j].hp <= 0 {
                        fighters[j].alive = false
                        fighters[j].respawn = 3
                        fighters[b.owner].kos += 1
                        if fighters[b.owner].kos >= ArenaC.koToWin { finish() }
                    }
                    break
                }
            }
            if !hit { keep.append(b) }
        }
        bullets = keep
    }

    private func finish() {
        over = true
        msg = "Fine!"
        msgTimer = 0
    }

    func frameData() -> Data {
        encodeFrame(ArenaFrame(
            p: fighters.map { [round1($0.x), round1($0.y), round1($0.hp), $0.alive ? 1 : 0, round1($0.ammo), round1($0.superCharge), Double($0.kos), (($0.face * 100).rounded() / 100)] },
            b: bullets.map { [round1($0.x), round1($0.y), Double($0.owner), round1($0.vx), round1($0.vy)] },
            t: round1(time), m: msg, o: over))
    }

    func result(names: [String]) -> String {
        let top = fighters.map(\.kos).max() ?? 0
        let winners = fighters.indices.filter { fighters[$0].kos == top }
        let list = fighters.indices.map { "\(playerName(names, $0)) \(fighters[$0].kos)" }.joined(separator: " · ")
        if winners.count == 1 { return "Vince \(playerName(names, winners[0]))! KO: \(list)" }
        return "Pareggio! KO: \(list)"
    }
}
