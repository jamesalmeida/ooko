import UIKit

enum OrientationLock {
    /// Phone-only override (Camera / Draw). iPad always allows rotation.
    private(set) static var allowsLandscape = false

    static func mask(for scene: UIWindowScene?) -> UIInterfaceOrientationMask {
        if isRotationFree(scene) {
            return .all
        }
        return allowsLandscape ? .all : .portrait
    }

    /// iPad, or a regular/regular scene such as iPhone Duo's inner display
    /// (which scales rather than honoring a portrait lock).
    private static func isRotationFree(_ scene: UIWindowScene?) -> Bool {
        if UIDevice.current.userInterfaceIdiom == .pad {
            return true
        }
        guard let traits = scene?.traitCollection else { return false }
        return traits.horizontalSizeClass == .regular && traits.verticalSizeClass == .regular
    }

    @MainActor
    static func setLandscapeAllowed(_ allowed: Bool) {
        allowsLandscape = allowed

        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first
        else { return }

        // iPad / Duo inner display already support all orientations; only nudge compact phone scenes.
        guard !isRotationFree(scene) else {
            refreshSupportedOrientations()
            return
        }

        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask(for: scene)))
        refreshSupportedOrientations()
    }

    /// Re-apply the current lock after the scene's size classes change (e.g. iPhone Duo fold).
    @MainActor
    static func reapply() {
        setLandscapeAllowed(allowsLandscape)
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
        OrientationLock.mask(for: window?.windowScene)
    }
}
