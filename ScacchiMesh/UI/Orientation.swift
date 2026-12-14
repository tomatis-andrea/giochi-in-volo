import UIKit

/// Le partite in tempo reale si giocano in orizzontale e a schermo intero, il resto dell'app in verticale.
enum Orientation {
    static private(set) var allowed: UIInterfaceOrientationMask = .portrait

    static func lock(_ mask: UIInterfaceOrientationMask) {
        allowed = mask
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        for window in scene.windows {
            var vc = window.rootViewController
            while let v = vc {
                v.setNeedsUpdateOfSupportedInterfaceOrientations()
                vc = v.presentedViewController
            }
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }
}
