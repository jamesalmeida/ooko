import SwiftUI

struct RootView: View {
    @AppStorage("hasCompletedParentSetup")
    private var hasCompletedParentSetup = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        Group {
            if hasCompletedParentSetup {
                HomeView()
            } else {
                ParentSetupView {
                    hasCompletedParentSetup = true
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: hasCompletedParentSetup)
        // iPhone Duo fold/unfold swaps displays; re-apply the portrait lock for the cover screen.
        .onChange(of: horizontalSizeClass) { OrientationLock.reapply() }
        .onChange(of: verticalSizeClass) { OrientationLock.reapply() }
    }
}
