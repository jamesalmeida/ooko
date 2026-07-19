import SwiftUI

@main
struct OokoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var photoStore = PhotoStore()
    /// Cold launch only — never reset on foreground / setup churn.
    @State private var showSplash = SplashOverlay.shouldPresent

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                    .environmentObject(photoStore)
                    .preferredColorScheme(.light)

                if showSplash {
                    SplashOverlay(isPresented: $showSplash)
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
        }
    }
}
