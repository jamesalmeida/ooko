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
    /// Optional tap — Rive’s UIView often eats hits, so a clear overlay owns the gesture.
    var onTap: (() -> Void)? = nil
    var accessibilityHint: String = ""

    @StateObject private var octopus = RiveViewModel(fileName: Mascot.fileName)

    var body: some View {
        octopus.view()
            .frame(width: size, height: size)
            .accessibilityLabel("Ooko the octopus")
            .accessibilityAddTraits(onTap != nil ? .isButton : [])
            .accessibilityHint(accessibilityHint)
            .overlay {
                if let onTap {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                            onTap()
                        }
                        .accessibilityHidden(true)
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
