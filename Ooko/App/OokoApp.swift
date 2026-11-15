import SwiftUI

@main
struct OokoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var photoStore = PhotoStore()
    @StateObject private var drawingStore = DrawingStore()
    @StateObject private var conversationStore = ConversationStore()
    @StateObject private var parentGate = ParentGate()
    @Environment(\.scenePhase) private var scenePhase
    /// Cold launch only — never reset on foreground / setup churn.
    @State private var showSplash = SplashOverlay.shouldPresent

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                    .environmentObject(photoStore)
                    .environmentObject(drawingStore)
                    .environmentObject(conversationStore)
                    .environmentObject(parentGate)
                    .preferredColorScheme(.light)

                if showSplash {
                    SplashOverlay(isPresented: $showSplash)
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            // Kid button sizes follow the window (phone, iPad, either Duo display).
            .measuresKidControls()
            // Parent screens lock (and close) when the app has been away a while.
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background: parentGate.appDidEnterBackground()
                case .active: parentGate.appDidBecomeActive()
                default: break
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
