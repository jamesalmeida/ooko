import AVFoundation
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var photoStore: PhotoStore
    @State private var showingCamera = false
    @State private var alertMessage: String?

    private let columns = [
        GridItem(.flexible(), spacing: OokoTheme.gridGap),
        GridItem(.flexible(), spacing: OokoTheme.gridGap),
    ]

    /// Only ship activities that are real. Future apps (Stories, Music, Talk)
    /// join the grid when their icons, motion, and flow are ready.
    private let apps: [KidHomeApp] = [
        .camera,
        .photos,
        .draw,
        .settings,
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                SoftReefHomeBackground()

                ScrollView {
                    LazyVGrid(columns: columns, spacing: OokoTheme.gridGap + 6) {
                        ForEach(apps) { app in
                            kidAppButton(for: app)
                        }
                    }
                    .padding(.horizontal, OokoTheme.screenMargin + 12)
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
    }

    @ViewBuilder
    private func kidAppButton(for app: KidHomeApp) -> some View {
        switch app {
        case .camera:
            Button(action: openCamera) {
                KidAppIconView(app: app)
            }
            .buttonStyle(SoftReefPressStyle())
            .accessibilityHint("Opens the camera")

        case .photos:
            NavigationLink(value: KidHomeDestination.photos) {
                KidAppIconView(app: app)
            }
            .buttonStyle(SoftReefPressStyle())
            .accessibilityHint("Shows photos saved in Ooko")

        case .draw:
            NavigationLink(value: KidHomeDestination.draw) {
                KidAppIconView(app: app)
            }
            .buttonStyle(SoftReefPressStyle())
            .accessibilityHint("Opens the drawing pad")

        case .settings:
            NavigationLink(value: KidHomeDestination.settings) {
                KidAppIconView(app: app)
            }
            .buttonStyle(SoftReefPressStyle())
            .accessibilityHint("Shows build and release notes")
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
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .camera: "Camera"
        case .photos: "Photos"
        case .draw: "Draw"
        case .settings: "Settings"
        }
    }

    var symbolName: String {
        switch self {
        case .camera: "camera.fill"
        case .photos: "photo.fill.on.rectangle.fill"
        case .draw: "crayon.fill"
        case .settings: "gearshape.fill"
        }
    }

    /// Soft Reef activity fills — Reef Ink / activity color on bright toys.
    var tileFill: Color {
        switch self {
        case .camera: OokoTheme.coral
        case .photos: OokoTheme.foam
        case .draw: OokoTheme.foam
        case .settings: OokoTheme.pool
        }
    }

    var tileDepth: Color {
        switch self {
        case .camera: OokoTheme.coralDeep
        case .photos: OokoTheme.foamDeep
        case .draw: OokoTheme.foamDeep
        case .settings: OokoTheme.poolDeep
        }
    }

    var symbolColor: Color {
        switch self {
        case .camera: OokoTheme.reefInk
        case .photos: OokoTheme.aqua
        case .draw: OokoTheme.coral
        case .settings: OokoTheme.reefInk
        }
    }
}

private struct KidAppIconView: View {
    let app: KidHomeApp

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                SoftReefToyTile(fill: app.tileFill, depth: app.tileDepth)

                Image(systemName: app.symbolName)
                    // Camera reads as the chunky toy; siblings stay lighter until custom Soft Reef art.
                    .font(.system(size: app == .camera ? 46 : 40, weight: .bold, design: .rounded))
                    .foregroundStyle(app.symbolColor)
                    // Keep the lip visible under the glyph.
                    .offset(y: -OokoTheme.toyDepth * 0.35)
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .frame(minHeight: OokoTheme.minTarget)

            Text(app.title)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(OokoTheme.reefInk)
                .shadow(color: .white.opacity(0.55), radius: 0, y: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.title)
    }
}
