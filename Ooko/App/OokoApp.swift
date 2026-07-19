import SwiftUI

@main
struct OokoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var photoStore = PhotoStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(photoStore)
                .preferredColorScheme(.light)
        }
    }
}
