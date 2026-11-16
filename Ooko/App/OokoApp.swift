import SwiftUI

@main
struct OokoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var profileStore: ProfileStore
    @StateObject private var photoStore: PhotoStore
    @StateObject private var drawingStore: DrawingStore
    @StateObject private var conversationStore: ConversationStore
    @StateObject private var parentGate = ParentGate()
    @Environment(\.scenePhase) private var scenePhase
    /// Cold launch only — never reset on foreground / setup churn.
    @State private var showSplash = SplashOverlay.shouldPresent

    init() {
        // The kid comes first: every other store opens on their folder.
        let profiles = ProfileStore()
        let folders = profiles.currentFolders
        DrawingDraftStore.directory = folders.drawDraft
        _profileStore = StateObject(wrappedValue: profiles)
        _photoStore = StateObject(wrappedValue: PhotoStore(directory: folders.photos))
        _drawingStore = StateObject(wrappedValue: DrawingStore(directory: folders.drawings))
        _conversationStore = StateObject(wrappedValue: ConversationStore(
            directory: folders.conversations,
            defaults: profiles.currentSettings
        ))
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                    .environmentObject(profileStore)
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
                case .background:
                    parentGate.appDidEnterBackground()
                    profileStore.appDidEnterBackground()
                case .active:
                    parentGate.appDidBecomeActive()
                    profileStore.appDidBecomeActive()
                default: break
                }
            }
            // Another kid: open their photos, drawings and conversations.
            .onChange(of: profileStore.currentID) { _, _ in
                openCurrentKid()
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

    private func openCurrentKid() {
        let folders = profileStore.currentFolders
        DrawingDraftStore.directory = folders.drawDraft
        photoStore.open(directory: folders.photos)
        drawingStore.open(directory: folders.drawings)
        conversationStore.open(directory: folders.conversations, defaults: profileStore.currentSettings)
    }
}
