import Foundation

// Rissa in Arena: il motore che gira sul telefono host. Tutti contro tutti su una mappa più grande
// dello schermo, con muri, casse, acqua e cespugli dove nascondersi. Quattro personaggi con
// attacchi diversi: si mira trascinando il joystick di destra (un tocco veloce mira da solo),
// i colpi si ricaricano, colpendo si carica la super. La vita torna da sola se per un po' non si
// spara e non si viene colpiti. Vince chi arriva a 10 KO o ne ha di più allo scadere.
// Coordinate con la y verso il basso, in punti della mappa.

struct BrawlerKind {
    let name: String
    let hp: Double
    let speed: Double
    let range: Double
    let reload: Double          // secondi per ricaricare un colpo
    let superNeeds: Double      // danni da fare per caricare la super
    let attack: String
    let superName: String
}

enum ArenaC {
    static let radius = 36.0
    static let total = 6                    // brawler nell'arena (persone + computer)
    static let matchTime = 150.0
    static let startTime = 3.0
    static let koToWin = 10
    static let respawn = 3.0
    static let shield = 1.5                 // dopo essere rinati: un attimo di protezione
    static let regenDelay = 3.0, regenRate = 0.13
    static let bushSee = 230.0              // da così vicino si vede chi è nel cespuglio
    static let maxAmmo = 3.0
    static let botNames = ["Rocco", "Gina", "Bruno", "Vera", "Ugo", "Nina"]

    static let kinds = [
        BrawlerKind(name: "Scintilla", hp: 3400, speed: 290, range: 820, reload: 1.4, superNeeds: 4200,
                    attack: "Raffica di tre scintille", superName: "Tempesta: un ventaglio di scintille"),
        BrawlerKind(name: "Tuono", hp: 4600, speed: 280, range: 560, reload: 1.7, superNeeds: 4800,
                    attack: "Pallettoni a ventaglio, fortissimi da vicino", superName: "Carica: si lancia e travolge, rompe le casse"),
        BrawlerKind(name: "Ago", hp: 2700, speed: 275, range: 1050, reload: 2.0, superNeeds: 3300,
                    attack: "Un colpo lungo e preciso", superName: "Raggio: attraversa muri e nemici"),
        BrawlerKind(name: "Petardo", hp: 2900, speed: 270, range: 760, reload: 1.9, superNeeds: 4000,
                    attack: "Bombe lanciate oltre i muri", superName: "Botto: una bomba enorme che rompe tutto"),
    ]
}

/// Tipi di colpo (anche per lo schermo).
enum ShotKind: Int {
    case spark = 0, pellet, needle, bomb, storm, beam, megaBomb

    var isLob: Bool { self == .bomb || self == .megaBomb }
}

/// Eventi per gli effetti sullo schermo (numeri dei danni, KO, esplosioni).
enum ArenaEvent: Int {
    case hit = 0, ko, boom, smash, shot, heal, superReady
}

struct ArenaFrame: Codable {
    var b: [[Double]]   // brawler: x, y, vita, vita massima, colpi, super (0-1), personaggio, verso, stato, KO, rinascita, vx, vy
    var s: [[Double]]   // colpi: id, tipo, x, y, vx, vy · bombe: id, tipo, da x, da y, a x, a y, avanzamento (0-1)
    var e: [[Double]]   // eventi recenti: id, tipo, x, y, valore, chi
    var x: [Int]        // tessere rotte (casse e cespugli)
    var t: Double
    var n: Int          // persone (gli altri li guida il computer)
    var m: String?
    var o: Bool
}

final class ArenaEngine: RealtimeEngine {
    struct Brawler {
        var kind: Int
        var p: V2
        var v = V2.zero
        var hp: Double
        var ammo = ArenaC.maxAmmo
        var charge = 0.0
        var facing = 0.0
        var alive = true
        var respawn = 0.0
        var shield = ArenaC.shield
        var sinceHurt = 10.0
        var sinceAttack = 10.0
        var cooldown = 0.0
        var burstLeft = 0
        var burstTimer = 0.0
        var burstAim = 0.0
        var dash = 0.0
        var dashDir = V2.zero
        var dashHit: Set<Int> = []
        var kos = 0
        var damage = 0.0
        var wantKind: Int
        var spawn: Int

        var info: BrawlerKind { ArenaC.kinds[kind] }
    }

    struct Shot {
        var id: Int
        var owner: Int
        var kind: ShotKind
        var p: V2
        var v = V2.zero
        var left = 0.0
        var dmg: Double
        var r = 18.0
        var hit: Set<Int> = []
        var from = V2.zero
        var to = V2.zero
        var t = 0.0
        var dur = 0.0
        var boomR = 0.0
    }

    struct Event { var id: Int; var type: ArenaEvent; var p: V2; var value: Double; var who: Int; var age = 0.0 }

    struct Command { var move = V2.zero; var attack: V2? = nil; var superAim: V2? = nil; var kind: Int? = nil }

    let humans: Int
    var map = ArenaMap()
    var brawlers: [Brawler] = []
    var shots: [Shot] = []
    var events: [Event] = []
    var time = ArenaC.matchTime
    var start = ArenaC.startTime
    var message: String?
    var autopilot: Set<Int> = []
    var names: [String] = []
    private(set) var over = false
    private var nextId = 1
    private var attacks = PressCounter()
    private var supers = PressCounter()
    private var rng: SplitMix
    private var bot: [BotState]

    struct BotState { var think = 0.0; var target = -1; var goal: V2? = nil; var strafe = 1.0; var stuck = 0.0; var lastP = V2.zero }

    var isOver: Bool { over }
    var wantsFrame: Bool { true }

    init(players: Int, seed: UInt64 = 1) {
        humans = max(1, min(ArenaC.total, players))
        rng = SplitMix(state: seed | 1)
        bot = Array(repeating: BotState(), count: ArenaC.total)
        // Partenze mescolate: ognuno in un angolo diverso a ogni partita
        var order = Array(0..<ArenaC.total)
        for i in stride(from: order.count - 1, to: 0, by: -1) { order.swapAt(i, Int(rng.next() % UInt64(i + 1))) }
        for i in 0..<ArenaC.total {
            let kind = i < humans ? 0 : Int(rng.next() % UInt64(ArenaC.kinds.count))
            let sp = order[i]
            brawlers.append(Brawler(kind: kind, p: ArenaMap.spawns[sp], hp: ArenaC.kinds[kind].hp, wantKind: kind, spawn: sp))
            brawlers[i].facing = (V2(ArenaMap.w / 2, ArenaMap.h / 2) - ArenaMap.spawns[sp]).angle
        }
    }

    func isBot(_ i: Int) -> Bool { i >= humans || autopilot.contains(i) }

    func name(_ i: Int) -> String {
        i < humans ? playerName(names, i) : ArenaC.botNames[(i - humans) % ArenaC.botNames.count]
    }

    // MARK: Passo

    func step(dt: Double, inputs: [Int: RTInput]) {
        guard !over else { return }
        for k in events.indices { events[k].age += dt }
        events.removeAll { $0.age > 0.7 }

        var commands: [Command] = []
        for i in brawlers.indices {
            if isBot(i) {
                commands.append(think(i, dt))
            } else {
                let inp = inputs[i] ?? RTInput(p: i)
                var cmd = Command(move: inp.stick.clamped(1), kind: inp.c)
                if attacks.pressed(i, inp.na) { cmd.attack = inp.aim }
                if supers.pressed(i, inp.nb) { cmd.superAim = inp.aim }
                commands.append(cmd)
            }
        }

        if start > 0 {
            // Prima del via si può ancora cambiare personaggio
            for i in brawlers.indices {
                if let k = commands[i].kind, k != brawlers[i].kind, ArenaC.kinds.indices.contains(k) {
                    brawlers[i].kind = k
                    brawlers[i].wantKind = k
                    brawlers[i].hp = ArenaC.kinds[k].hp
                }
            }
            start = max(0, start - dt)
            message = start > 0 ? "\(Int(start.rounded(.up)))" : "VIA!"
            return
        }
        if message == "VIA!" && time < ArenaC.matchTime - 0.8 { message = nil }

        for i in brawlers.indices { update(i, commands[i], dt) }
        moveShots(dt)

        time = max(0, time - dt)
        if brawlers.contains(where: { $0.kos >= ArenaC.koToWin }) || time == 0 {
            over = true
            message = "Fine!"
        }
    }

    private func update(_ i: Int, _ cmd: Command, _ dt: Double) {
        var b = brawlers[i]
        if let k = cmd.kind, ArenaC.kinds.indices.contains(k) { b.wantKind = k }
        if !b.alive {
            b.respawn -= dt
            if b.respawn <= 0 {
                b.kind = b.wantKind
                b.alive = true
                b.hp = b.info.hp
                b.ammo = ArenaC.maxAmmo
                b.shield = ArenaC.shield
                b.p = ArenaMap.spawns[b.spawn]
                b.dash = 0
                b.burstLeft = 0
            }
            brawlers[i] = b
            return
        }
        b.sinceHurt += dt
        b.sinceAttack += dt
        b.cooldown = max(0, b.cooldown - dt)
        b.shield = max(0, b.shield - dt)
        b.ammo = min(ArenaC.maxAmmo, b.ammo + dt / b.info.reload)
        if b.sinceHurt > ArenaC.regenDelay && b.sinceAttack > ArenaC.regenDelay && b.hp < b.info.hp {
            b.hp = min(b.info.hp, b.hp + b.info.hp * ArenaC.regenRate * dt)
        }

        let old = b.p
        if b.dash > 0 {
            b.dash -= dt
            brawlers[i] = b
            dashStep(i, dt)
            b = brawlers[i]
        } else {
            let m = cmd.move
            if m.len > 0.2 {
                let dir = m.normalized
                b.p = map.move(b.p, by: dir * (b.info.speed * dt), r: ArenaC.radius)
                if cmd.attack == nil && b.burstLeft == 0 { b.facing = dir.angle }
            }
        }
        b.v = (b.p - old) / dt
        brawlers[i] = b

        if let aim = cmd.attack { attack(i, aim: aim) }
        if let aim = cmd.superAim { useSuper(i, aim: aim) }
        // Raffica di Scintilla: i colpi successivi partono uno dopo l'altro
        if brawlers[i].burstLeft > 0 {
            brawlers[i].burstTimer -= dt
            if brawlers[i].burstTimer <= 0 {
                brawlers[i].burstLeft -= 1
                brawlers[i].burstTimer = 0.09
                fire(i, .spark, angle: brawlers[i].burstAim + rng.range(-0.03, 0.03), speed: 1900, dmg: 360, range: 820)
            }
        }
    }

    // MARK: Mira

    /// Direzione del colpo: quella trascinata, oppure (tocco veloce) verso il nemico visibile più vicino.
    private func aimAngle(_ i: Int, _ aim: V2, range: Double, lob: Bool = false) -> (Double, Double) {
        let b = brawlers[i]
        if aim.len > 0.25 { return (aim.angle, min(1, aim.len)) }
        if let t = nearestEnemy(i, within: range * 1.15, needShot: !lob) {
            let e = brawlers[t]
            let lead = e.v * min(0.35, e.p.dist(b.p) / 2400)
            let target = e.p + lead
            return ((target - b.p).angle, min(1, target.dist(b.p) / range))
        }
        return (b.facing, 1)
    }

    func visible(_ t: Int, to i: Int) -> Bool {
        let e = brawlers[t]
        guard e.alive else { return false }
        if map.at(e.p) != .bush { return true }
        return e.p.dist(brawlers[i].p) < ArenaC.bushSee || e.sinceAttack < 1 || e.sinceHurt < 1
    }

    func nearestEnemy(_ i: Int, within range: Double, needShot: Bool) -> Int? {
        let me = brawlers[i].p
        var best: Int?
        var bestD = range
        for t in brawlers.indices where t != i && visible(t, to: i) {
            let d = brawlers[t].p.dist(me)
            if d < bestD && (!needShot || map.clearShot(me, brawlers[t].p)) { best = t; bestD = d }
        }
        return best
    }

    // MARK: Attacchi

    private func attack(_ i: Int, aim: V2) {
        var b = brawlers[i]
        guard b.alive, b.ammo >= 1, b.cooldown <= 0, b.dash <= 0, b.burstLeft == 0 else { return }
        b.ammo -= 1
        b.cooldown = 0.42
        b.sinceAttack = 0
        let (angle, power) = aimAngle(i, aim, range: b.info.range, lob: b.kind == 3)
        b.facing = angle
        brawlers[i] = b
        addEvent(.shot, b.p, Double(b.kind), i)
        switch b.kind {
        case 0:
            brawlers[i].burstLeft = 2
            brawlers[i].burstTimer = 0.09
            brawlers[i].burstAim = angle
            fire(i, .spark, angle: angle, speed: 1900, dmg: 360, range: 820)
        case 1:
            for k in -2...2 {
                fire(i, .pellet, angle: angle + Double(k) * 0.13 + rng.range(-0.02, 0.02), speed: 2100 + rng.range(-100, 100), dmg: 330, range: 560)
            }
        case 2:
            fire(i, .needle, angle: angle, speed: 3000, dmg: 1150, range: 1050, r: 14)
        default:
            lob(i, .bomb, angle: angle, distance: max(220, b.info.range * power), dur: 0.6, dmg: 1050, radius: 130)
        }
    }

    private func useSuper(_ i: Int, aim: V2) {
        var b = brawlers[i]
        guard b.alive, b.charge >= 1, b.dash <= 0 else { return }
        b.charge = 0
        b.sinceAttack = 0
        let (angle, power) = aimAngle(i, aim, range: b.kind == 1 ? 600 : b.info.range, lob: b.kind == 3)
        b.facing = angle
        brawlers[i] = b
        addEvent(.shot, b.p, Double(10 + b.kind), i)
        switch b.kind {
        case 0:
            for k in 0..<14 {
                let a = angle - 0.62 + Double(k) * (1.24 / 13)
                fire(i, .storm, angle: a, speed: 2000, dmg: 420, range: 900)
            }
        case 1:
            brawlers[i].dash = 0.36
            brawlers[i].dashDir = V2.dir(angle)
            brawlers[i].dashHit = []
        case 2:
            fire(i, .beam, angle: angle, speed: 3400, dmg: 1700, range: 1500, r: 22)
        default:
            lob(i, .megaBomb, angle: angle, distance: max(260, b.info.range * power), dur: 0.9, dmg: 1700, radius: 270)
        }
    }

    private func fire(_ i: Int, _ kind: ShotKind, angle: Double, speed: Double, dmg: Double, range: Double, r: Double = 18) {
        let b = brawlers[i]
        let dir = V2.dir(angle)
        shots.append(Shot(id: nextId, owner: i, kind: kind, p: b.p + dir * (ArenaC.radius * 0.8), v: dir * speed, left: range, dmg: dmg, r: r))
        nextId += 1
    }

    private func lob(_ i: Int, _ kind: ShotKind, angle: Double, distance: Double, dur: Double, dmg: Double, radius: Double) {
        let b = brawlers[i]
        let to = b.p + V2.dir(angle) * distance
        let target = V2(clamp(to.x, 20, ArenaMap.w - 20), clamp(to.y, 20, ArenaMap.h - 20))
        shots.append(Shot(id: nextId, owner: i, kind: kind, p: b.p, dmg: dmg, from: b.p, to: target, dur: dur, boomR: radius))
        nextId += 1
    }

    private func dashStep(_ i: Int, _ dt: Double) {
        var b = brawlers[i]
        let speed = 1450.0
        let before = b.p
        let want = b.p + b.dashDir * (speed * dt)
        // La carica rompe casse e cespugli che trova sulla strada
        let (c, r) = map.cell(want + b.dashDir * ArenaC.radius)
        if map.at(c, r) == .crate, map.smash(c, r) { addEvent(.smash, ArenaMap.center(c, r), 0, i) }
        b.p = map.move(b.p, by: b.dashDir * (speed * dt), r: ArenaC.radius)
        if b.p.dist(before) < speed * dt * 0.3 { b.dash = 0 }   // contro un muro si ferma
        b.facing = b.dashDir.angle
        brawlers[i] = b
        for t in brawlers.indices where t != i && brawlers[t].alive && !brawlers[i].dashHit.contains(t) {
            if brawlers[t].p.dist(brawlers[i].p) < ArenaC.radius * 2.2 {
                brawlers[i].dashHit.insert(t)
                hurt(t, by: i, 1300, at: brawlers[t].p)
                if brawlers[t].alive {
                    brawlers[t].p = map.move(brawlers[t].p, by: brawlers[i].dashDir * 160, r: ArenaC.radius)
                }
            }
        }
    }

    private func moveShots(_ dt: Double) {
        let sub = 4
        let h = dt / Double(sub)
        var keep: [Shot] = []
        for var s in shots {
            var alive = true
            if s.kind.isLob {
                s.t += dt
                s.p = s.from + (s.to - s.from) * min(1, s.t / s.dur)
                if s.t >= s.dur { explode(s); alive = false }
            } else {
                for _ in 0..<sub where alive {
                    s.p += s.v * h
                    s.left -= s.v.len * h
                    if s.left <= 0 { alive = false; break }
                    if s.kind != .beam && map.at(s.p).blocksShots { alive = false; break }
                    if s.p.x < 0 || s.p.y < 0 || s.p.x > ArenaMap.w || s.p.y > ArenaMap.h { alive = false; break }
                    for t in brawlers.indices where t != s.owner && brawlers[t].alive && !s.hit.contains(t) {
                        if brawlers[t].p.dist(s.p) < ArenaC.radius + s.r {
                            var dmg = s.dmg
                            // I pallettoni fanno più male da vicino
                            if s.kind == .pellet { dmg *= 0.6 + 0.6 * max(0, s.left / 560) }
                            hurt(t, by: s.owner, dmg, at: s.p)
                            s.hit.insert(t)
                            if s.kind != .beam { alive = false; break }
                        }
                    }
                }
            }
            if alive { keep.append(s) }
        }
        shots = keep
    }

    private func explode(_ s: Shot) {
        addEvent(.boom, s.to, s.boomR, s.owner)
        for t in brawlers.indices where t != s.owner && brawlers[t].alive {
            if brawlers[t].p.dist(s.to) < s.boomR + ArenaC.radius * 0.5 { hurt(t, by: s.owner, s.dmg, at: brawlers[t].p) }
        }
        if s.kind == .megaBomb {
            let (c0, r0) = map.cell(s.to)
            let reach = Int(ceil(s.boomR / ArenaMap.tile))
            for r in (r0 - reach)...(r0 + reach) {
                for c in (c0 - reach)...(c0 + reach) where ArenaMap.center(c, r).dist(s.to) < s.boomR + 30 {
                    if map.smash(c, r) { addEvent(.smash, ArenaMap.center(c, r), 0, s.owner) }
                }
            }
        }
    }

    private func hurt(_ t: Int, by attacker: Int, _ dmg: Double, at p: V2) {
        guard brawlers[t].alive, brawlers[t].shield <= 0 else { return }
        let real = min(dmg, brawlers[t].hp)
        brawlers[t].hp -= dmg
        brawlers[t].sinceHurt = 0
        addEvent(.hit, p, dmg.rounded(), t)
        if attacker >= 0 && attacker < brawlers.count {
            brawlers[attacker].damage += real
            let wasReady = brawlers[attacker].charge >= 1
            brawlers[attacker].charge = min(1, brawlers[attacker].charge + dmg / brawlers[attacker].info.superNeeds)
            if !wasReady && brawlers[attacker].charge >= 1 { addEvent(.superReady, brawlers[attacker].p, 0, attacker) }
        }
        if brawlers[t].hp <= 0 {
            brawlers[t].hp = 0
            brawlers[t].alive = false
            brawlers[t].respawn = ArenaC.respawn
            brawlers[t].dash = 0
            brawlers[t].burstLeft = 0
            if attacker >= 0 && attacker != t { brawlers[attacker].kos += 1 }
            addEvent(.ko, brawlers[t].p, Double(attacker), t)
        }
    }

    private func addEvent(_ type: ArenaEvent, _ p: V2, _ value: Double, _ who: Int) {
        events.append(Event(id: nextId, type: type, p: p, value: value, who: who))
        nextId += 1
    }

    // MARK: Computer

    /// Il computer sceglie il nemico visibile più vicino, si tiene alla sua distanza preferita
    /// girandogli intorno, spara quando ha la linea di tiro, usa la super appena può e, se ha
    /// poca vita, si allontana per ricaricarsi.
    private func think(_ i: Int, _ dt: Double) -> Command {
        let b = brawlers[i]
        var cmd = Command()
        guard b.alive, start <= 0 else { return cmd }
        var st = bot[i]
        st.think -= dt
        if st.think <= 0 {
            st.think = 0.35 + rng.range(0, 0.2)
            st.target = nearestEnemy(i, within: 1600, needShot: false) ?? -1
            if rng.unit() < 0.2 { st.strafe = -st.strafe }
            st.stuck = b.p.dist(st.lastP) < 20 ? st.stuck + 1 : 0
            st.lastP = b.p
            let range = b.info.range
            if st.target >= 0 {
                let e = brawlers[st.target]
                let lowLife = b.hp < b.info.hp * 0.35
                let want = lowLife ? range * 1.3 : range * (b.kind == 1 ? 0.45 : 0.72)
                let toE = e.p - b.p
                let d = toE.len
                var desired: V2
                if d > want || !map.clearShot(b.p, e.p) && b.kind != 3 {
                    desired = e.p
                } else {
                    // Gira intorno al bersaglio tenendo la distanza
                    let side = toE.normalized.perp * (st.strafe * 220)
                    let back = d < want * 0.7 ? -toE.normalized * 200 : V2.zero
                    desired = b.p + side + back
                }
                st.goal = desired
            } else {
                // Nessuno in vista: verso il centro o verso chi è più vicino
                let others = brawlers.indices.filter { $0 != i && brawlers[$0].alive }
                let any = others.min { brawlers[$0].p.dist(b.p) < brawlers[$1].p.dist(b.p) }
                st.goal = any.map { brawlers[$0].p } ?? V2(ArenaMap.w / 2, ArenaMap.h / 2)
            }
            if st.stuck >= 2 {
                st.goal = b.p + V2.dir(rng.range(0, 2 * .pi)) * 300
                st.stuck = 0
            }
        }
        if let goal = st.goal {
            let direct = map.clearShot(b.p, goal) && map.at(goal).blocksMove == false
            let next = direct ? goal : (map.nextStep(from: b.p, to: goal) ?? goal)
            let d = next - b.p
            if d.len > 12 { cmd.move = d.normalized }
        }
        if st.target >= 0 && brawlers[st.target].alive {
            let e = brawlers[st.target]
            let d = e.p.dist(b.p)
            let canHit = b.kind == 3 || map.clearShot(b.p, e.p)
            let wobble = V2.dir(rng.range(0, 2 * .pi)) * rng.range(0, 0.12)
            let lead = e.v * min(0.35, d / 2400)
            let aimDir = ((e.p + lead) - b.p)
            let aim = (aimDir.normalized * min(1, d / b.info.range) + wobble)
            if canHit && d < b.info.range * 0.95 && b.ammo >= 1 && b.cooldown <= 0 && rng.unit() < 0.5 {
                cmd.attack = aim.len < 0.3 ? aimDir.normalized * 0.3 : aim
            }
            let superRange = b.kind == 1 ? 520 : b.info.range * 0.9
            if b.charge >= 1 && canHit && d < superRange { cmd.superAim = aim.len < 0.3 ? aimDir.normalized * 0.3 : aim }
        }
        bot[i] = st
        return cmd
    }

    // MARK: Scena e risultato

    func frameData() -> Data {
        let b = brawlers.map { x -> [Double] in
            var flags = 0
            if x.alive { flags |= 1 }
            if map.at(x.p) == .bush { flags |= 2 }
            if x.sinceAttack < 1 || x.sinceHurt < 1 { flags |= 4 }
            if x.sinceHurt > ArenaC.regenDelay && x.sinceAttack > ArenaC.regenDelay && x.hp < x.info.hp { flags |= 8 }
            if x.dash > 0 { flags |= 16 }
            if x.charge >= 1 { flags |= 32 }
            if x.shield > 0 { flags |= 64 }
            return [round1(x.p.x), round1(x.p.y), x.hp.rounded(), x.info.hp, round2(x.ammo), round2(x.charge), Double(x.kind),
                    round2(x.facing), Double(flags), Double(x.kos), round1(max(0, x.respawn)), round1(x.v.x), round1(x.v.y)]
        }
        let s = shots.map { x -> [Double] in
            if x.kind.isLob {
                return [Double(x.id), Double(x.kind.rawValue), round1(x.from.x), round1(x.from.y), round1(x.to.x), round1(x.to.y), round2(min(1, x.t / x.dur))]
            }
            return [Double(x.id), Double(x.kind.rawValue), round1(x.p.x), round1(x.p.y), round1(x.v.x), round1(x.v.y)]
        }
        let e = events.map { [Double($0.id), Double($0.type.rawValue), round1($0.p.x), round1($0.p.y), $0.value, Double($0.who)] }
        return encodeFrame(ArenaFrame(b: b, s: s, e: e, x: map.broken, t: round1(time), n: humans, m: message, o: over))
    }

    func ranking() -> [Int] {
        brawlers.indices.sorted { brawlers[$0].kos != brawlers[$1].kos ? brawlers[$0].kos > brawlers[$1].kos : brawlers[$0].damage > brawlers[$1].damage }
    }

    func result(names: [String]) -> String {
        self.names = names
        let r = ranking()
        let list = r.prefix(3).map { "\(name($0)) \(brawlers[$0].kos)" }.joined(separator: " · ")
        return "Vince \(name(r[0]))! KO: \(list)"
    }
}
