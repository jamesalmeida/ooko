import RiveRuntime
import SwiftUI

/// Ooko owns the octopus mascot. One constant feeds splash + home idle;
/// a fresh export swaps in by overwriting `Resources/ooko_idle.riv`
/// (or updating `fileName` if the filename changes).
enum Mascot {
    static let fileName = "ooko_idle"

    static var isBundled: Bool {
        Bundle.main.url(forResource: fileName, withExtension: "riv") != nil
    }
}

/// Looping idle octopus. Own view so `RiveViewModel` is only created
/// when the asset is present (`fileName` init traps on a missing .riv).
struct OokoIdleMascot: View {
    var size: CGFloat = 160

    @StateObject private var octopus = RiveViewModel(fileName: Mascot.fileName)

    var body: some View {
        octopus.view()
            .frame(width: size, height: size)
            .accessibilityLabel("Ooko the octopus")
    }
}

/// Cold-launch mascot splash.
///
/// iOS launch screens are static, so the animated moment is a full-screen
/// overlay matched to `LaunchBackground`. Fixed-duration dismissal so a
/// broken asset can never trap launch. Reduce Motion or a missing .riv
/// skips entirely via `shouldPresent`.
struct SplashOverlay: View {
    @Binding var isPresented: Bool

    @StateObject private var octopus = RiveViewModel(fileName: Mascot.fileName)

    static let holdDuration: Duration = .milliseconds(1100)

    static var shouldPresent: Bool {
        guard !UIAccessibility.isReduceMotionEnabled else { return false }
        return Mascot.isBundled
    }

    var body: some View {
        ZStack {
            Color("LaunchBackground").ignoresSafeArea()
            octopus.view()
                .frame(width: 220, height: 220)
                .accessibilityHidden(true)
        }
        .task {
            try? await Task.sleep(for: Self.holdDuration)
            withAnimation(.easeOut(duration: 0.35)) {
                isPresented = false
            }
        }
    }
}
