import SwiftUI

struct RootView: View {
    @AppStorage("hasCompletedParentSetup")
    private var hasCompletedParentSetup = false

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
    }
}
