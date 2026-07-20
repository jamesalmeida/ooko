import UIKit

enum OrientationLock {
    /// Phone-only override (Camera / Draw). iPad always allows rotation.
    private(set) static var allowsLandscape = false

    static var mask: UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom == .pad {
            return .all
        }
        return allowsLandscape ? .all : .portrait
    }

    @MainActor
    static func setLandscapeAllowed(_ allowed: Bool) {
        allowsLandscape = allowed

        // iPad already supports all orientations; only nudge the scene on phone.
        guard UIDevice.current.userInterfaceIdiom != .pad else {
            refreshSupportedOrientations()
            return
        }

        let target: UIInterfaceOrientationMask = allowed ? .all : .portrait
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first
        else { return }

        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target))
        refreshSupportedOrientations()
    }

    @MainActor
    private static func refreshSupportedOrientations() {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first
        else { return }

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
