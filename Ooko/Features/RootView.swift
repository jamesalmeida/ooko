import SwiftUI

struct RootView: View {
    @AppStorage("hasCompletedParentSetup")
    private var hasCompletedParentSetup = false
    @EnvironmentObject private var profiles: ProfileStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private enum Screen: Equatable {
        case setup
        case firstKid
        case whoIsPlaying
        case home
    }

    /// Parent setup, then the first kid's profile, then (with two or more
    /// kids) "Who's playing?", then Home.
    private var screen: Screen {
        if !hasCompletedParentSetup { return .setup }
        if profiles.profiles.isEmpty { return .firstKid }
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
