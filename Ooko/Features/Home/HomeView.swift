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

    /// Kid activities only. Settings is a subtle parent affordance, not a grid app.
    private let apps: [KidHomeApp] = [
        .camera,
        .photos,
        .draw,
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
                    .padding(.top, 52)
                    .padding(.bottom, Mascot.isBundled ? 180 : 40)
                }

                VStack {
                    HStack {
                        Spacer()
                        NavigationLink(value: KidHomeDestination.settings) {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .foregroundStyle(OokoTheme.reefInk.opacity(0.38))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Settings")
                        .accessibilityHint("Shows build and release notes")
                    }
                    .padding(.horizontal, OokoTheme.screenMargin)
                    .padding(.top, 4)

                    Spacer()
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

    var id: String { rawValue }

    var title: String {
        switch self {
        case .camera: "Camera"
        case .photos: "Photos"
        case .draw: "Draw"
        }
    }

    var symbolName: String {
        switch self {
        case .camera: "camera.fill"
        case .photos: "photo.fill.on.rectangle.fill"
        case .draw: "paintbrush.pointed.fill"
        }
    }

    /// Soft Reef activity fills — Reef Ink / activity color on bright toys.
    var tileFill: Color {
        switch self {
        case .camera: OokoTheme.coral
        case .photos: OokoTheme.foam
        case .draw: OokoTheme.foam
        }
    }

    var tileDepth: Color {
        switch self {
        case .camera: OokoTheme.coralDeep
        case .photos: OokoTheme.foamDeep
        case .draw: OokoTheme.foamDeep
        }
    }

    var symbolColor: Color {
        switch self {
        case .camera: OokoTheme.reefInk
        case .photos: OokoTheme.aqua
        case .draw: OokoTheme.coral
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
