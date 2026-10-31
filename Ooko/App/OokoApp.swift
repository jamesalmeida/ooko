import SwiftUI

@main
struct OokoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var photoStore = PhotoStore()
    @StateObject private var drawingStore = DrawingStore()
    /// Cold launch only — never reset on foreground / setup churn.
    @State private var showSplash = SplashOverlay.shouldPresent

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                    .environmentObject(photoStore)
                    .environmentObject(drawingStore)
                    .preferredColorScheme(.light)

                if showSplash {
                    SplashOverlay(isPresented: $showSplash)
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            // App-level failsafe: never leave a blank splash covering home.
            .task {
                guard showSplash else { return }
                try? await Task.sleep(for: .seconds(3))
                if showSplash {
                    showSplash = false
                }
            }
        }
    }
}
