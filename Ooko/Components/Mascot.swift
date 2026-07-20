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
    /// Tap pushes Ooko back (smaller), then he floats forward again.
    var tappableBounce: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var octopus = RiveViewModel(fileName: Mascot.fileName)
    @State private var depthScale: CGFloat = 1
    @State private var isPushing = false

    var body: some View {
        octopus.view()
            .frame(width: size, height: size)
            .scaleEffect(depthScale)
            .accessibilityLabel("Ooko the octopus")
            .accessibilityAddTraits(tappableBounce ? .isButton : [])
            .accessibilityHint(tappableBounce ? "Pushes Ooko back in the water" : "")
            .overlay {
                if tappableBounce {
                    // Rive’s UIView often eats taps — clear SwiftUI hit target on top.
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { pushBack() }
                        .accessibilityHidden(true)
                }
            }
    }

    private func pushBack() {
        guard !isPushing else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        guard !reduceMotion else { return }

        isPushing = true
        // Quick shove into the distance…
        withAnimation(.easeOut(duration: 0.14)) {
            depthScale = 0.82
        }
        // …then a slow float back toward the kid.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            withAnimation(.spring(response: 0.85, dampingFraction: 0.78)) {
                depthScale = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                isPushing = false
            }
        }
    }
}

/// Cold-launch mascot splash.
///
/// iOS launch screens are static, so the animated moment is a full-screen
/// overlay matched to `LaunchBackground`. Dismissal is fail-safe: cream
/// paints immediately, Rive loads after first frame, and a hard timeout
/// always clears the overlay so a hung Rive init can never blank launch.
struct SplashOverlay: View {
    @Binding var isPresented: Bool

    @State private var octopus: RiveViewModel?

    static let holdDuration: Duration = .milliseconds(1100)
    /// Absolute ceiling — always dismiss even if Rive never becomes ready.
    static let failsafeDuration: Duration = .milliseconds(2200)

    static var shouldPresent: Bool {
        guard !UIAccessibility.isReduceMotionEnabled else { return false }
        return Mascot.isBundled
    }

    var body: some View {
        ZStack {
            Color("LaunchBackground").ignoresSafeArea()

            if let octopus {
                octopus.view()
                    .frame(width: 220, height: 220)
                    .accessibilityHidden(true)
            }
        }
        .task {
            // Yield so the cream background paints before Rive work.
            await Task.yield()
            if octopus == nil, Mascot.isBundled {
                octopus = RiveViewModel(fileName: Mascot.fileName)
            }

            try? await Task.sleep(for: Self.holdDuration)
            dismiss()
        }
        .task {
            // Hard failsafe — never leave the user on a blank splash.
            try? await Task.sleep(for: Self.failsafeDuration)
            dismiss()
        }
    }

    private func dismiss() {
        guard isPresented else { return }
        withAnimation(.easeOut(duration: 0.35)) {
            isPresented = false
        }
    }
}
