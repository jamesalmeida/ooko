import AVFoundation
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var photoStore: PhotoStore
    @State private var showingCamera = false
    @State private var alertMessage: String?
    @State private var comingSoonTitle: String?

    private let columns = [
        GridItem(.flexible(), spacing: 20),
        GridItem(.flexible(), spacing: 20),
    ]

    private let apps: [KidHomeApp] = [
        .camera,
        .photos,
        .draw,
        .stories,
        .settings,
        .music,
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                kidOSBackground

                ScrollView {
                    LazyVGrid(columns: columns, spacing: 26) {
                        ForEach(apps) { app in
                            kidAppButton(for: app)
                        }
                    }
                    // Was 28pt; ~44pt shrinks each tile by ~10% on a 393pt-wide phone.
                    .padding(.horizontal, 44)
                    .padding(.top, 36)
                    .padding(.bottom, Mascot.isBundled ? 180 : 40)
                }

                if Mascot.isBundled {
                    VStack {
                        Spacer()
                        OokoIdleMascot(size: 148)
                            .padding(.bottom, 8)
                            .allowsHitTesting(false)
                    }
                    .ignoresSafeArea(edges: .bottom)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: KidHomeDestination.self) { destination in
                switch destination {
                case .photos:
                    GalleryView()
                case .draw:
                    DrawView()
                case .settings:
                    SettingsView()
                }
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            OokoCameraView()
                .environmentObject(photoStore)
        }
        .alert(
            "Camera unavailable",
            isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )
        ) {
            Button("OK") { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
        .alert(
            "Coming soon",
            isPresented: Binding(
                get: { comingSoonTitle != nil },
                set: { if !$0 { comingSoonTitle = nil } }
            )
        ) {
            Button("OK") { comingSoonTitle = nil }
        } message: {
            Text("\(comingSoonTitle ?? "This app") isn’t ready yet.")
        }
    }

    private var kidOSBackground: some View {
        LinearGradient(
            colors: [
                Color(red: 0.98, green: 0.82, blue: 0.74),
                Color(red: 0.78, green: 0.88, blue: 0.96),
                Color(red: 0.62, green: 0.82, blue: 0.95),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func kidAppButton(for app: KidHomeApp) -> some View {
        switch app {
        case .camera:
            Button(action: openCamera) {
                KidAppIconView(app: app)
            }
            .buttonStyle(KidAppPressStyle())
            .accessibilityHint("Opens the camera")

        case .photos:
            NavigationLink(value: KidHomeDestination.photos) {
                KidAppIconView(app: app)
            }
            .buttonStyle(KidAppPressStyle())
            .accessibilityHint("Shows photos saved in Ooko")

        case .draw:
            NavigationLink(value: KidHomeDestination.draw) {
                KidAppIconView(app: app)
            }
            .buttonStyle(KidAppPressStyle())
            .accessibilityHint("Opens the drawing pad")

        case .settings:
            NavigationLink(value: KidHomeDestination.settings) {
                KidAppIconView(app: app)
            }
            .buttonStyle(KidAppPressStyle())
            .accessibilityHint("Shows build and release notes")

        default:
            Button {
                comingSoonTitle = app.title
            } label: {
                KidAppIconView(app: app)
            }
            .buttonStyle(KidAppPressStyle())
            .accessibilityHint("Coming soon")
        }
    }

    private func openCamera() {
        guard AVCaptureDevice.default(for: .video) != nil else {
            alertMessage = "Use Ooko on an iPhone with a camera. The camera is not available in this Simulator."
            return
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            showingCamera = true

        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { allowed in
                Task { @MainActor in
                    if allowed {
                        showingCamera = true
                    } else {
                        alertMessage = "A parent can allow Camera access in Settings."
                    }
                }
            }

        case .denied, .restricted:
            alertMessage = "A parent can allow Camera access in Settings."

        @unknown default:
            alertMessage = "The camera is not available right now."
        }
    }
}

private enum KidHomeDestination: Hashable {
    case photos
    case draw
    case settings
}

private enum KidHomeApp: String, Identifiable, CaseIterable {
    case camera
    case photos
    case draw
    case stories
    case settings
    case music

    var id: String { rawValue }

    var title: String {
        switch self {
        case .camera: "Camera"
        case .photos: "Photos"
        case .draw: "Draw"
        case .stories: "Stories"
        case .settings: "Settings"
        case .music: "Music"
        }
    }

    var symbolName: String {
        switch self {
        case .camera: "camera.fill"
        case .photos: "photo.fill.on.rectangle.fill"
        case .draw: "pencil.tip"
        case .stories: "book.fill"
        case .settings: "gearshape.fill"
        case .music: "music.note"
        }
    }

    var iconBackground: Color {
        switch self {
        case .camera:
            Color(red: 0.45, green: 0.74, blue: 0.94)
        case .photos:
            Color(red: 0.98, green: 0.97, blue: 0.95)
        case .draw:
            Color(red: 0.99, green: 0.98, blue: 0.96)
        case .stories:
            Color(red: 1.0, green: 0.97, blue: 0.93)
        case .settings:
            Color(red: 0.90, green: 0.92, blue: 0.95)
        case .music:
            Color(red: 0.86, green: 0.78, blue: 0.98)
        }
    }

    var symbolColor: Color {
        switch self {
        case .camera: .white
        case .photos: OokoTheme.ocean
        case .draw: OokoTheme.deepOcean
        case .stories: Color(red: 0.95, green: 0.55, blue: 0.28)
        case .settings: OokoTheme.deepOcean
        case .music: OokoTheme.deepOcean
        }
    }
}

private struct KidAppIconView: View {
    let app: KidHomeApp

    var body: some View {
        VStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(app.iconBackground)
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 7)
                    .overlay {
                        RoundedRectangle(cornerRadius: 30, style: .continuous)
                            .stroke(.white.opacity(0.55), lineWidth: 2)
                    }

                Image(systemName: app.symbolName)
                    .font(.system(size: 42, weight: .bold))
                    .foregroundStyle(app.symbolColor)
                    .symbolRenderingMode(.monochrome)
                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)

            Text(app.title)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
        }
        .accessibilityLabel(app.title)
    }
}

private struct KidAppPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
