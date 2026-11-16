import SwiftUI

struct RootView: View {
    @AppStorage("hasCompletedParentSetup")
    private var hasCompletedParentSetup = false
    @EnvironmentObject private var profiles: ProfileStore
    @EnvironmentObject private var cloudSync: CloudSync
    /// A parent chose not to wait for iCloud and to make a kid here instead.
    @State private var skippedLookingForKids = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private enum Screen: Equatable {
        case setup
        case lookingForKids
        case firstKid
        case whoIsPlaying
        case home
    }

    /// Parent setup, then the first kid's profile, then (with two or more
    /// kids) "Who's playing?", then Home.
    private var screen: Screen {
        if !hasCompletedParentSetup { return .setup }
        if profiles.profiles.isEmpty {
            return cloudSync.isLookingForKids && !skippedLookingForKids ? .lookingForKids : .firstKid
        }
        if profiles.needsChoice { return .whoIsPlaying }
        return .home
    }

    var body: some View {
        Group {
            switch screen {
            case .setup:
                ParentSetupView {
                    hasCompletedParentSetup = true
                }
            case .lookingForKids:
                LookingForKidsView {
                    skippedLookingForKids = true
                }
            case .firstKid:
                ProfileCreationView(canCancel: false) { _ in }
            case .whoIsPlaying:
                ProfilePickerView()
            case .home:
                HomeView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: screen)
        // iPhone Duo fold/unfold swaps displays; re-apply the portrait lock for the cover screen.
        .onChange(of: horizontalSizeClass) { OrientationLock.reapply() }
        .onChange(of: verticalSizeClass) { OrientationLock.reapply() }
    }
}

/// Sync was turned on during setup: kids made on another device may be on
/// their way. For the parent who is setting up, so it uses the setup look.
private struct LookingForKidsView: View {
    let onSkip: () -> Void

    var body: some View {
        ZStack {
            SoftReefHomeBackground()

            VStack(spacing: 22) {
                OokoFace(size: 112)
                ProgressView()
                    .controlSize(.large)
                Text("Looking for your kids in iCloud…")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(OokoTheme.reefInk)
                    .multilineTextAlignment(.center)
                Button("Set up a kid here instead", action: onSkip)
                    .font(.body.weight(.medium))
                    .padding(.top, 8)
            }
            .padding(32)
        }
    }
}
