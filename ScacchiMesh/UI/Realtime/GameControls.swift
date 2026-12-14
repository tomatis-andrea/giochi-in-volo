import SwiftUI
import UIKit

/// Comandi a tocco dei giochi in tempo reale, a schermo intero e con più dita insieme:
/// il joystick compare dove appoggi il pollice sinistro, a destra ci sono i pulsanti del gioco.
final class GameControls: ObservableObject {
    enum Scheme {
        case drive      // Turbo Calcio: joystick, Salto (tocco) e Turbo (tenuto)
        case brawl      // Rissa in Arena: joystick, Attacco e Super da trascinare per mirare
        case swipe      // Scie di luce: swipe per girare, Turbo
        case steer      // Serpentoni: il serpente va verso il dito, Turbo tenuto
    }

    enum Button: Hashable { case jump, boost, attack, superAttack }

    struct Stick: Equatable {
        var active = false
        var origin = CGPoint.zero       // dove è comparso (joystick) o centro del pulsante (mira)
        var point = CGPoint.zero        // dove è il dito
        var value = CGVector.zero       // da -1 a 1, y verso il basso
        var maxDrag: CGFloat = 0
    }

    /// Mira in corso, letta anche dal disegno 3D (altro thread).
    struct AimState { var active = false; var isSuper = false; var value = CGVector.zero }

    static let stickRadius: CGFloat = 58
    static let aimRadius: CGFloat = 72

    let scheme: Scheme
    @Published private(set) var move = Stick()
    @Published private(set) var aim = Stick()
    @Published private(set) var superAim = Stick()
    @Published private(set) var held: Set<Button> = []
    @Published private(set) var size: CGSize = {
        let b = UIScreen.main.bounds.size
        return CGSize(width: max(b.width, b.height), height: min(b.width, b.height))
    }()
    @Published private(set) var insets = UIEdgeInsets.zero
    private(set) var heading = CGVector(dx: 1, dy: 0)
    private(set) var swipeDir = CGVector(dx: 1, dy: 0)
    private(set) var pressA = 0
    private(set) var pressB = 0
    private var lastAim = CGVector.zero
    private enum Role { case move, aim, superAim, button(Button), swipe(CGPoint, CGVector?), steer }
    private var roles: [ObjectIdentifier: Role] = [:]
    private let lock = NSLock()
    private var sharedAim = AimState()

    init(scheme: Scheme) { self.scheme = scheme }

    var buttons: [Button] {
        switch scheme {
        case .drive: return [.boost, .jump]
        case .brawl: return [.attack, .superAttack]
        case .swipe, .steer: return [.boost]
        }
    }

    // MARK: Dove stanno i pulsanti

    private var right: CGFloat { size.width - max(insets.right, 18) - 14 }
    private var bottom: CGFloat { size.height - max(insets.bottom, 10) - 14 }

    func radius(of b: Button) -> CGFloat {
        switch b {
        case .boost: return scheme == .drive ? 50 : 44
        case .jump: return 42
        case .attack: return 54
        case .superAttack: return 40
        }
    }

    func center(of b: Button) -> CGPoint {
        switch b {
        case .boost: return CGPoint(x: right - radius(of: b), y: bottom - radius(of: b))
        case .jump: return CGPoint(x: right - 2 * radius(of: .boost) - 64, y: bottom - 26)
        case .attack: return CGPoint(x: right - radius(of: b) - 4, y: bottom - radius(of: b) - 4)
        case .superAttack: return CGPoint(x: right - 2 * radius(of: .attack) - 58, y: bottom - 30)
        }
    }

    /// Dove si vede il joystick quando non lo si tocca (per far capire dove mettere il pollice).
    var stickHome: CGPoint { CGPoint(x: max(insets.left, 18) + 30 + Self.stickRadius, y: bottom - Self.stickRadius - 6) }

    func setLayout(size: CGSize, insets: UIEdgeInsets) {
        if size != self.size { self.size = size }
        if insets != self.insets { self.insets = insets }
    }

    // MARK: Tocchi

    func began(_ id: ObjectIdentifier, _ p: CGPoint) {
        for b in buttons where hypot(p.x - center(of: b).x, p.y - center(of: b).y) < radius(of: b) * 1.4 {
            switch b {
            case .attack:
                roles[id] = .aim
                aim = Stick(active: true, origin: center(of: b), point: p)
            case .superAttack:
                roles[id] = .superAim
                superAim = Stick(active: true, origin: center(of: b), point: p)
            case .jump:
                roles[id] = .button(b)
                held.insert(b)
                pressB += 1
                Haptics.tap()
            case .boost:
                roles[id] = .button(b)
                held.insert(b)
                if scheme == .swipe { pressB += 1 }
                Haptics.tap()
            }
            publishAim()
            return
        }
        switch scheme {
        case .drive, .brawl:
            guard p.x < size.width * 0.55, !move.active else { return }
            roles[id] = .move
            move = Stick(active: true, origin: p, point: p)
        case .swipe:
            roles[id] = .swipe(p, nil)
        case .steer:
            roles[id] = .steer
            steer(toward: p)
        }
    }

    func moved(_ id: ObjectIdentifier, _ p: CGPoint) {
        guard let role = roles[id] else { return }
        switch role {
        case .move:
            var origin = move.origin
            var d = CGVector(dx: p.x - origin.x, dy: p.y - origin.y)
            let len = hypot(d.dx, d.dy)
            let r = Self.stickRadius
            // Il joystick segue il pollice se va troppo lontano
            if len > r * 1.5 {
                origin = CGPoint(x: p.x - d.dx / len * r * 1.5, y: p.y - d.dy / len * r * 1.5)
                d = CGVector(dx: p.x - origin.x, dy: p.y - origin.y)
            }
            move = Stick(active: true, origin: origin, point: p, value: Self.unit(d, r))
        case .aim:
            aim = dragged(aim, to: p)
            publishAim()
        case .superAim:
            superAim = dragged(superAim, to: p)
            publishAim()
        case .swipe(let start, let last):
            let d = CGVector(dx: p.x - start.x, dy: p.y - start.y)
            guard hypot(d.dx, d.dy) > 22 else { return }
            let dir = abs(d.dx) > abs(d.dy) ? CGVector(dx: d.dx > 0 ? 1 : -1, dy: 0) : CGVector(dx: 0, dy: d.dy > 0 ? 1 : -1)
            if dir != last {
                swipeDir = dir
                pressA += 1
                Haptics.tap()
            }
            roles[id] = .swipe(p, dir)
        case .steer:
            steer(toward: p)
        case .button:
            break
        }
    }

    func ended(_ id: ObjectIdentifier, cancelled: Bool = false) {
        guard let role = roles.removeValue(forKey: id) else { return }
        switch role {
        case .move:
            move = Stick()
        case .aim:
            if !cancelled, let a = release(aim) { lastAim = a; pressA += 1 }
            aim = Stick()
            publishAim()
        case .superAim:
            if !cancelled, let a = release(superAim) { lastAim = a; pressB += 1 }
            superAim = Stick()
            publishAim()
        case .button(let b):
            held.remove(b)
        case .swipe, .steer:
            break
        }
    }

    private func dragged(_ s: Stick, to p: CGPoint) -> Stick {
        let d = CGVector(dx: p.x - s.origin.x, dy: p.y - s.origin.y)
        let v = Self.unit(d, Self.aimRadius)
        return Stick(active: true, origin: s.origin, point: p, value: v, maxDrag: max(s.maxDrag, hypot(v.dx, v.dy)))
    }

    /// Quando si stacca il dito dalla mira: tocco veloce = mira automatica (vettore nullo),
    /// trascinato = quella direzione, riportato al centro dopo averlo trascinato = annullato.
    private func release(_ s: Stick) -> CGVector? {
        let len = hypot(s.value.dx, s.value.dy)
        if s.maxDrag < 0.3 { return .zero }
        if len < 0.18 { return nil }
        return s.value
    }

    private func steer(toward p: CGPoint) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let d = CGVector(dx: p.x - c.x, dy: p.y - c.y)
        let len = hypot(d.dx, d.dy)
        if len > 12 { heading = CGVector(dx: d.dx / len, dy: d.dy / len) }
    }

    private static func unit(_ d: CGVector, _ r: CGFloat) -> CGVector {
        let len = hypot(d.dx, d.dy)
        return len > r ? CGVector(dx: d.dx / len, dy: d.dy / len) : CGVector(dx: d.dx / r, dy: d.dy / r)
    }

    private func publishAim() {
        let state: AimState
        if superAim.active {
            state = AimState(active: true, isSuper: true, value: superAim.value)
        } else if aim.active {
            state = AimState(active: true, isSuper: false, value: aim.value)
        } else {
            state = AimState()
        }
        lock.lock()
        sharedAim = state
        lock.unlock()
    }

    /// Mira in corso (si può chiamare da qualunque thread).
    func aimState() -> AimState {
        lock.lock()
        defer { lock.unlock() }
        return sharedAim
    }

    // MARK: Comandi da mandare all'host

    func input(seat: Int, character: Int) -> RTInput {
        let mx = Float(move.value.dx), my = Float(move.value.dy)
        switch scheme {
        case .drive:
            return RTInput(p: seat, x: mx, y: my, a: held.contains(.boost), nb: pressB)
        case .brawl:
            return RTInput(p: seat, x: mx, y: my, ax: Float(lastAim.dx), ay: Float(lastAim.dy), na: pressA, nb: pressB, c: character)
        case .swipe:
            return RTInput(p: seat, x: Float(swipeDir.dx), y: Float(swipeDir.dy), na: pressA, nb: pressB)
        case .steer:
            return RTInput(p: seat, x: Float(heading.dx), y: Float(heading.dy), b: held.contains(.boost))
        }
    }
}

// MARK: - Superficie che riceve i tocchi (più dita insieme)

struct TouchPad: UIViewRepresentable {
    let controls: GameControls

    func makeUIView(context: Context) -> TouchPadView {
        let v = TouchPadView()
        v.controls = controls
        return v
    }

    func updateUIView(_ v: TouchPadView, context: Context) { v.controls = controls }
}

final class TouchPadView: UIView {
    weak var controls: GameControls?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        shareLayout()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        shareLayout()
    }

    private func shareLayout() {
        let size = bounds.size, insets = safeAreaInsets
        DispatchQueue.main.async { [weak self] in self?.controls?.setLayout(size: size, insets: insets) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches { controls?.began(ObjectIdentifier(t), t.location(in: self)) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches { controls?.moved(ObjectIdentifier(t), t.location(in: self)) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches { controls?.ended(ObjectIdentifier(t)) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches { controls?.ended(ObjectIdentifier(t), cancelled: true) }
    }
}

// MARK: - Disegno dei comandi

struct ControlsOverlay: View {
    @ObservedObject var controls: GameControls
    var superCharge: Double = 0
    var boost: Double? = nil

    var body: some View {
        ZStack {
            stick
            ForEach(controls.buttons, id: \.self) { b in button(b) }
            if controls.scheme == .swipe {
                Text("Scorri il dito per girare")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .position(x: controls.size.width / 2, y: controls.size.height - max(controls.insets.bottom, 8) - 14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var stick: some View {
        if controls.scheme == .drive || controls.scheme == .brawl {
            let s = controls.move
            let r = GameControls.stickRadius
            let o = s.active ? s.origin : controls.stickHome
            ZStack {
                Circle().fill(.black.opacity(s.active ? 0.28 : 0.16))
                Circle().strokeBorder(.white.opacity(s.active ? 0.55 : 0.28), lineWidth: 2.5)
            }
            .frame(width: r * 2, height: r * 2)
            .position(o)
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.95), .white.opacity(0.6)], center: .topLeading, startRadius: 2, endRadius: 40))
                .frame(width: r * 0.95, height: r * 0.95)
                .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                .opacity(s.active ? 1 : 0.45)
                .position(x: o.x + s.value.dx * r, y: o.y + s.value.dy * r)
        }
    }

    @ViewBuilder
    private func button(_ b: GameControls.Button) -> some View {
        let c = controls.center(of: b)
        let r = controls.radius(of: b)
        let pressed = controls.held.contains(b) || (b == .attack && controls.aim.active) || (b == .superAttack && controls.superAim.active)
        let style = Self.style(b, scheme: controls.scheme)
        let ready = b != .superAttack || superCharge >= 1
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [style.color.opacity(ready ? 0.95 : 0.35), style.color.opacity(ready ? 0.7 : 0.25)],
                                     startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(.white.opacity(0.75), lineWidth: 3)
            if b == .superAttack && superCharge < 1 {
                Circle()
                    .trim(from: 0, to: superCharge)
                    .stroke(Color.yellow, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(3)
            }
            if b == .boost, let boost {
                Circle()
                    .trim(from: 0, to: boost / 100)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(5)
            }
            VStack(spacing: 1) {
                Image(systemName: style.icon).font(.system(size: r * 0.62, weight: .heavy))
                Text(style.title).font(.system(size: max(10, r * 0.24), weight: .heavy))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
        }
        .frame(width: r * 2, height: r * 2)
        .shadow(color: style.color.opacity(ready ? 0.6 : 0), radius: pressed ? 14 : 8)
        .scaleEffect(pressed ? 0.9 : 1)
        .position(c)
        // Mira trascinata: anello e pomello attorno al pulsante
        if (b == .attack && controls.aim.active) || (b == .superAttack && controls.superAim.active) {
            let s = b == .attack ? controls.aim : controls.superAim
            let ar = GameControls.aimRadius
            Circle().strokeBorder(style.color.opacity(0.8), lineWidth: 3)
                .background(Circle().fill(.black.opacity(0.2)))
                .frame(width: ar * 2, height: ar * 2)
                .position(c)
            Circle().fill(.white)
                .frame(width: 34, height: 34)
                .overlay(Circle().strokeBorder(style.color, lineWidth: 4))
                .position(x: c.x + s.value.dx * ar, y: c.y + s.value.dy * ar)
        }
    }

    private static func style(_ b: GameControls.Button, scheme: GameControls.Scheme) -> (title: String, icon: String, color: Color) {
        switch b {
        case .boost: return ("TURBO", "flame.fill", .orange)
        case .jump: return ("SALTA", "arrow.up", .cyan)
        case .attack: return ("ATTACCA", "scope", .red)
        case .superAttack: return ("SUPER", "bolt.fill", .yellow)
        }
    }
}
