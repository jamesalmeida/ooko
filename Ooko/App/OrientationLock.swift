import UIKit

enum OrientationLock {
    private(set) static var allowsLandscape = false

    static var mask: UIInterfaceOrientationMask {
        allowsLandscape ? .all : .portrait
    }

    @MainActor
    static func setLandscapeAllowed(_ allowed: Bool) {
        allowsLandscape = allowed
        let target: UIInterfaceOrientationMask = allowed ? .all : .portrait

        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first
        else { return }

        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target))

        scene.windows.forEach { window in
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}
