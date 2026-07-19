import SwiftUI

@main
struct OokoApp: App {
    @StateObject private var photoStore = PhotoStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(photoStore)
                .preferredColorScheme(.light)
        }
    }
}
