import AVFoundation
import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var photoStore: PhotoStore
    @EnvironmentObject private var parentGate: ParentGate
    @EnvironmentObject private var conversationStore: ConversationStore
    @EnvironmentObject private var profiles: ProfileStore
    @Environment(\.kidControls) private var kid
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
    /// "Who's playing?", from the kid's circle.
    @State private var showingProfiles = false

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
                let layout = HomeGridLayout(
                    size: geo.size,
                    isRegular: isRegularLayout,
                    topControlSize: kid.standard
                )
                let homeMascotSize = layout.mascotSize
                // Talk: Ooko shrinks to a perch on a phone, and stays big where
                // there is room for him.
                let talkScale: CGFloat = layout.isRegular ? 1 : 0.68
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
                        // Big screens center the grid in the space above Ooko;
                        // a phone keeps it at the top.
                        if layout.isRegular {
                            Spacer(minLength: layout.topReserve)
                        } else {
                            Color.clear.frame(height: layout.topReserve)
                        }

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

                        if layout.isRegular {
                            Color.clear.frame(height: layout.mascotReserve)
                        }
                    }
                    .padding(.horizontal, layout.horizontalPadding)

                    // The kid's circle (top left) and the Settings gear, a parent
                    // affordance behind the parent gate. Both hide for Talk.
                    VStack {
                        HStack(alignment: .top) {
                            KidProfileButton(size: kid.standard) {
                                showingProfiles = true
                            }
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
        .fullScreenCover(isPresented: $showingProfiles) {
            ProfilePickerView {
                showingProfiles = false
            } onChosen: {
                showingProfiles = false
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
        talkSession.kidName = profiles.current?.trimmedName ?? ""
        talkSession.kidAge = profiles.current?.resolvedAge ?? KidProfile.defaultAge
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
    /// The kid's circle and the gear sit above the grid.
    var topControlSize: CGFloat = OokoTheme.minTarget

    var isLandscape: Bool { size.width > size.height }

    var horizontalPadding: CGFloat {
        isRegular ? (isLandscape ? 48 : 36) : OokoTheme.screenMargin + 12
    }

    /// Room above the grid for the kid's circle.
    var topReserve: CGFloat {
        max(isRegular && isLandscape ? 40 : 52, topControlSize + 16)
    }

    private var shortSide: CGFloat { min(size.width, size.height) }

    var gap: CGFloat {
        isRegular ? max(isLandscape ? 14 : 18, (shortSide * 0.024).rounded()) : OokoTheme.gridGap + 6
    }

    /// Ooko on the home screen: a fixed size on phones, a share of the screen
    /// on big ones (he was 120pt on every iPad).
    var mascotSize: CGFloat {
        guard isRegular else { return 148 }
        return min(260, max(120, (shortSide * 0.2).rounded()))
    }

    var mascotReserve: CGFloat {
        guard Mascot.isBundled else { return 24 }
        if isRegular {
            return mascotSize * (isLandscape ? 0.95 : 1.15)
        }
        return 180
    }

    /// Room for a tile's label under it.
    private var labelBlock: CGFloat {
        if isRegular, shortSide >= 900 { return 42 }
        return isRegular && isLandscape ? 26 : 32
    }

    var tileSide: CGFloat {
        let rows: CGFloat = 2
        let cols: CGFloat = 2

        let usableWidth = size.width - horizontalPadding * 2
        let usableHeight = size.height - topReserve - mascotReserve

        let byWidth = (usableWidth - gap) / cols
        let byHeight = (usableHeight - gap - rows * labelBlock) / rows

        let fitted = min(byWidth, byHeight)
        let capped: CGFloat
        if isRegular {
            // Big screens: a quarter of the shorter side, so the tiles grow with
            // the iPad (they were 112pt on every iPad in landscape). Never
            // smaller than a phone's tiles: iPhone Duo's inner display keeps
            // those. Still fitted to the height below, so nothing scrolls.
            capped = max(OokoTheme.homeTileMaxPhone, (shortSide * 0.25).rounded())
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
        let labelSize: CGFloat = tileSide < 120 ? 15 : (tileSide < 200 ? 18 : 24)
        // Corners grow with a big tile so it keeps its toy shape.
        let corner = max(OokoTheme.tileRadius, tileSide * 0.19)

        VStack(spacing: tileSide < 120 ? 8 : 12) {
            ZStack {
                SoftReefToyTile(fill: app.tileFill, depth: app.tileDepth, cornerRadius: corner)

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
