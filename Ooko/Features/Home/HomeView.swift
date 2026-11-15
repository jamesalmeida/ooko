import AVFoundation
import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var photoStore: PhotoStore
    @EnvironmentObject private var parentGate: ParentGate
    @EnvironmentObject private var conversationStore: ConversationStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var showingCamera = false
    @State private var alertMessage: String?
    /// Talk-with-Ooko water scene (separate from the Camera app).
    @State private var isTalkOpen = false
    @State private var talkSession = TalkSessionController()
    /// Parent gate → Settings. Kids can't get here with a tap.
    @State private var askingParentGate = false
    @State private var showingSettings = false

    /// Kid activities only. Settings is a subtle parent affordance, not a grid app.
    private let apps: [KidHomeApp] = [
        .camera,
        .photos,
        .draw,
        .letters,
    ]

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let layout = HomeGridLayout(size: geo.size, isRegular: isRegularLayout)
                let homeMascotSize: CGFloat = layout.isRegular ? 120 : 148
                let talkScale: CGFloat = layout.isRegular ? 0.72 : 0.68
                let talkMascotVisual = homeMascotSize * talkScale
                let mascotHomeY = geo.size.height - homeMascotSize * 0.42
                let mascotTalkY = geo.safeAreaInsets.top + talkMascotVisual * 0.55 + 6
                let mascotY = isTalkOpen ? mascotTalkY : mascotHomeY

                ZStack {
                    SoftReefHomeBackground()
                        .opacity(isTalkOpen ? 0 : 1)

                    SoftReefTalkBackground()
                        .opacity(isTalkOpen ? 1 : 0)

                    VStack(spacing: 0) {
                        Color.clear.frame(height: layout.topReserve)

                        LazyVGrid(
                            columns: [
                                GridItem(.fixed(layout.tileSide), spacing: layout.gap),
                                GridItem(.fixed(layout.tileSide), spacing: layout.gap),
                            ],
                            spacing: layout.gap
                        ) {
                            ForEach(apps) { app in
                                kidAppButton(for: app, tileSide: layout.tileSide, symbolScale: layout.symbolScale)
                                    .offset(scatterOffset(for: app, in: geo.size))
                                    .opacity(isTalkOpen ? 0 : 1)
                                    .allowsHitTesting(!isTalkOpen)
                            }
                        }
                        .frame(maxWidth: .infinity)

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, layout.horizontalPadding)

                    // Settings gear — parent affordance behind the parent gate; hides for Talk.
                    VStack {
                        HStack {
                            Spacer()
                            ParentHoldButton {
                                askingParentGate = true
                            }
                        }
                        .padding(.horizontal, OokoTheme.screenMargin)
                        .padding(.top, 4)

                        Spacer()
                    }
                    .opacity(isTalkOpen ? 0 : 1)
                    .allowsHitTesting(!isTalkOpen)

                    // Talk chrome — exit, captions, hold-to-talk.
                    if isTalkOpen {
                        TalkChrome(session: talkSession, onClose: closeTalk)
                            .transition(.opacity)
                            .zIndex(2)
                    }

                    // One Ooko — home companion zone → Talk perch under Dynamic Island.
                    // Skip looping Rive when Reduce Motion is on; keep a static tap target.
                    if Mascot.isBundled {
                        Group {
                            if reduceMotion {
                                OokoFace(size: homeMascotSize * 0.85)
                                    .accessibilityAddTraits(.isButton)
                                    .accessibilityHint(isTalkOpen ? "" : "Opens talk with Ooko")
                                    .onTapGesture {
                                        if !isTalkOpen { openTalk() }
                                    }
                            } else {
                                OokoIdleMascot(
                                    size: homeMascotSize,
                                    onTap: isTalkOpen ? nil : openTalk,
                                    accessibilityHint: isTalkOpen
                                        ? ""
                                        : "Opens talk with Ooko"
                                )
                            }
                        }
                        .scaleEffect(isTalkOpen ? talkScale : 1)
                        .position(x: geo.size.width / 2, y: mascotY)
                        .zIndex(1)
                    }
                }
                .animation(talkAnimation, value: isTalkOpen)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: KidHomeDestination.self) { destination in
                switch destination {
                case .photos:
                    GalleryView()
                case .draw:
                    DrawView()
                case .letters:
                    LettersView()
                }
            }
            .navigationDestination(isPresented: $showingSettings) {
                SettingsView()
            }
        }
        .parentGate(isPresented: $askingParentGate) {
            showingSettings = true
        }
        // Leaving Settings locks the gate; a locked gate (app away too long) closes Settings.
        .onChange(of: showingSettings) { _, showing in
            if !showing { parentGate.lock() }
        }
        .onChange(of: parentGate.isUnlocked) { _, unlocked in
            if !unlocked { showingSettings = false }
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

    private var talkAnimation: Animation {
        if reduceMotion {
            return .easeInOut(duration: 0.22)
        }
        return .spring(response: 0.72, dampingFraction: 0.86)
    }

    private var isRegularLayout: Bool {
        horizontalSizeClass == .regular && verticalSizeClass == .regular
    }

    private func openTalk() {
        guard !isTalkOpen else { return }
        talkSession.conversationStore = conversationStore
        talkSession.prepare()
        withAnimation(talkAnimation) {
            isTalkOpen = true
        }
    }

    private func closeTalk() {
        guard isTalkOpen else { return }
        talkSession.teardown()
        withAnimation(talkAnimation) {
            isTalkOpen = false
        }
    }

    /// Camera / Photos fly up into the corners; Draw left; Letters right.
    private func scatterOffset(for app: KidHomeApp, in size: CGSize) -> CGSize {
        guard isTalkOpen, !reduceMotion else { return .zero }
        let dx = size.width * 0.72
        let dy = size.height * 0.62
        switch app {
        case .camera:
            return CGSize(width: -dx, height: -dy)
        case .photos:
            return CGSize(width: dx, height: -dy)
        case .draw:
            return CGSize(width: -size.width * 1.05, height: size.height * 0.04)
        case .letters:
            return CGSize(width: size.width * 1.05, height: size.height * 0.04)
        }
    }

    @ViewBuilder
    private func kidAppButton(
        for app: KidHomeApp,
        tileSide: CGFloat,
        symbolScale: CGFloat
    ) -> some View {
        switch app {
        case .camera:
            Button(action: openCamera) {
                KidAppIconView(app: app, tileSide: tileSide, symbolScale: symbolScale)
            }
            .buttonStyle(SoftReefPressStyle())
            .accessibilityHint("Opens the camera")

        case .photos:
            NavigationLink(value: KidHomeDestination.photos) {
                KidAppIconView(app: app, tileSide: tileSide, symbolScale: symbolScale)
            }
            .buttonStyle(SoftReefPressStyle())
            .accessibilityHint("Shows photos saved in Ooko")

        case .draw:
            NavigationLink(value: KidHomeDestination.draw) {
                KidAppIconView(app: app, tileSide: tileSide, symbolScale: symbolScale)
            }
            .buttonStyle(SoftReefPressStyle())
            .accessibilityHint("Opens the drawing pad")

        case .letters:
            NavigationLink(value: KidHomeDestination.letters) {
                KidAppIconView(app: app, tileSide: tileSide, symbolScale: symbolScale)
            }
            .buttonStyle(SoftReefPressStyle())
            .accessibilityHint("Practice writing letters with Ooko")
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

/// Fits Camera / Photos / Draw in two rows without scrolling (critical on iPad landscape).
private struct HomeGridLayout {
    let size: CGSize
    /// Regular width and height: iPad, or iPhone Duo's inner display. Size classes, not idiom.
    let isRegular: Bool

    var isLandscape: Bool { size.width > size.height }

    var horizontalPadding: CGFloat {
        isRegular ? (isLandscape ? 48 : 36) : OokoTheme.screenMargin + 12
    }

    var topReserve: CGFloat { isRegular && isLandscape ? 40 : 52 }

    var gap: CGFloat {
        isRegular ? (isLandscape ? 14 : 18) : OokoTheme.gridGap + 6
    }

    var mascotReserve: CGFloat {
        guard Mascot.isBundled else { return 24 }
        if isRegular {
            return isLandscape ? 110 : 140
        }
        return 180
    }

    var tileSide: CGFloat {
        let labelBlock: CGFloat = isRegular && isLandscape ? 26 : 32
        let rows: CGFloat = 2
        let cols: CGFloat = 2

        let usableWidth = size.width - horizontalPadding * 2
        let usableHeight = size.height - topReserve - mascotReserve

        let byWidth = (usableWidth - gap) / cols
        let byHeight = (usableHeight - gap - rows * labelBlock) / rows

        let fitted = min(byWidth, byHeight)
        let capped: CGFloat
        if isRegular && UIDevice.current.userInterfaceIdiom == .pad {
            capped = isLandscape
                ? OokoTheme.homeTileMaxPadLandscape
                : OokoTheme.homeTileMaxPadPortrait
        } else if isRegular {
            // iPhone Duo inner display: iPad-mini-sized, so keep big phone tiles (still fitted).
            capped = OokoTheme.homeTileMaxPhone
        } else {
            capped = isLandscape
                ? 120
                : OokoTheme.homeTileMaxPhone
        }

        return max(OokoTheme.minTarget, min(fitted, capped))
    }

    var symbolScale: CGFloat {
        tileSide / 140
    }
}

private enum KidHomeDestination: Hashable {
    case photos
    case draw
    case letters
}

private enum KidHomeApp: String, Identifiable, CaseIterable {
    case camera
    case photos
    case draw
    case letters

    var id: String { rawValue }

    var title: String {
        switch self {
        case .camera: "Camera"
        case .photos: "Photos"
        case .draw: "Draw"
        case .letters: "Letters"
        }
    }

    var symbolName: String {
        switch self {
        case .camera: "camera.fill"
        case .photos: "photo.fill.on.rectangle.fill"
        case .draw: "paintbrush.pointed.fill"
        case .letters: "textformat.abc"
        }
    }

    /// Soft Reef activity fills — Reef Ink / activity color on bright toys.
    var tileFill: Color {
        switch self {
        case .camera: OokoTheme.coral
        case .photos: OokoTheme.foam
        case .draw: OokoTheme.paletteWood
        case .letters: OokoTheme.sun
        }
    }

    var tileDepth: Color {
        switch self {
        case .camera: OokoTheme.coralDeep
        case .photos: OokoTheme.foamDeep
        case .draw: OokoTheme.paletteWoodDeep
        case .letters: OokoTheme.sunDeep
        }
    }

    var symbolColor: Color {
        switch self {
        case .camera: OokoTheme.reefInk
        case .photos: OokoTheme.aqua
        case .draw: OokoTheme.paletteInk
        case .letters: OokoTheme.reefInk
        }
    }
}

private struct KidAppIconView: View {
    let app: KidHomeApp
    var tileSide: CGFloat
    var symbolScale: CGFloat = 1

    var body: some View {
        let symbolSize = (app == .camera ? 46 : 40) * symbolScale
        let labelSize: CGFloat = tileSide < 120 ? 15 : 18

        VStack(spacing: tileSide < 120 ? 8 : 12) {
            ZStack {
                SoftReefToyTile(fill: app.tileFill, depth: app.tileDepth)

                if app == .letters {
                    Text("ABC")
                        .font(Font(OokoTypography.uiFont(size: 28 * symbolScale, weight: .heavy)))
                        .foregroundStyle(app.symbolColor)
                        .offset(y: -OokoTheme.toyDepth * 0.35)
                } else {
                    Image(systemName: app.symbolName)
                        .font(.system(size: symbolSize, weight: .bold, design: .rounded))
                        .foregroundStyle(app.symbolColor)
                        .offset(y: -OokoTheme.toyDepth * 0.35)
                }
            }
            .frame(width: tileSide, height: tileSide)

            Text(app.title)
                .ookoFont(labelSize, weight: .bold, relativeTo: .headline)
                .foregroundStyle(OokoTheme.reefInk)
                .shadow(color: .white.opacity(0.55), radius: 0, y: 1)
        }
        .frame(width: tileSide)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.title)
    }
}
