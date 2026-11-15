import PencilKit
import SwiftUI

struct DrawView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.kidControls) private var kid
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @EnvironmentObject private var drawingStore: DrawingStore

    @StateObject private var canvas = PencilCanvasController()

    @State private var tearPhase: TearPhase = .idle
    @State private var tearImage: UIImage?
    @State private var tearOffset: CGSize = .zero
    @State private var tearRotation: Double = 0
    @State private var tearScale: CGFloat = 1
    @State private var tearOpacity: Double = 1
    @State private var showSaveFlash = false
    /// Blank-page flip progress (0…1) — never saves.
    @State private var pageDrag: CGFloat = 0
    @State private var isFlippingBlank = false
    @State private var showingDrawings = false
    /// Saved drawing currently on the pad (re-opened from My Drawings).
    @State private var editingDrawingID = DrawingDraftStore.editingDrawingID
    /// iPhone Duo half-folded like a laptop: page on the top half, big buttons
    /// and the PencilKit tray on the bottom half.
    @State private var isLaptopPosture = false
    @State private var screenSafeArea = EdgeInsets()

    private enum TearPhase: Equatable {
        case idle
        case lifting
        case flying
    }

    private var canAct: Bool { tearPhase == .idle && !isFlippingBlank }

    private let pageCorner: CGFloat = 28

    var body: some View {
        ZStack {
            paperBackground

            GeometryReader { geo in
                let pad = padRect(in: geo.size)

                ZStack {
                    if isLaptopPosture {
                        laptopDeck(in: geo.size)
                    }

                    notepadStack(pad: pad)

                    topSheet(pad: pad)

                    if let tearImage, tearPhase != .idle {
                        Image(uiImage: tearImage)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: pad.width, height: pad.height)
                            .clipShape(RoundedRectangle(cornerRadius: pageCorner, style: .continuous))
                            .shadow(color: .black.opacity(0.18), radius: 16, y: 10)
                            .scaleEffect(tearScale)
                            .rotationEffect(.degrees(tearRotation))
                            .offset(tearOffset)
                            .opacity(tearOpacity)
                            .position(x: pad.midX, y: pad.midY)
                            .allowsHitTesting(false)
                            .zIndex(4)
                    }

                    drawChrome(in: geo.size)
                        .zIndex(6)
                }
                .onChange(of: geo.size) { _, newSize in
                    canvas.updateLayoutForCanvasSize(newSize)
                }
                .onAppear {
                    OrientationLock.setLandscapeAllowed(true)
                    canvas.restoreDraftIfNeeded()
                    // No draft left → nothing re-opened is on the pad any more.
                    if canvas.drawing.strokes.isEmpty { setEditing(nil) }
                    DispatchQueue.main.async {
                        canvas.installToolPickerIfNeeded()
                        canvas.updateLayoutForCanvasSize(geo.size)
                    }
                }
                .onDisappear {
                    canvas.flushDraft()
                    OrientationLock.setLandscapeAllowed(false)
                }
            }
            // Laptop posture splits at the hinge, so measure the whole screen.
            .ignoresSafeArea(edges: isLaptopPosture ? .all : [])
            .background {
                LaptopPostureReader { isLaptop in
                    withAnimation(.easeInOut(duration: 0.25)) {
                        isLaptopPosture = isLaptop
                    }
                }
            }

            if showSaveFlash {
                Color.white.opacity(0.35)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }

            if showingDrawings {
                DrawingsShelfView(
                    editingDrawingID: editingDrawingID,
                    onPick: openSaved,
                    onClose: closeDrawings
                )
                .transition(.move(edge: .bottom))
                .zIndex(10)
            }
        }
        // The screen's real safe area: the laptop layout ignores it, and the
        // tray's inset is measured from it.
        .onGeometryChange(for: EdgeInsets.self) { proxy in
            proxy.safeAreaInsets
        } action: { insets in
            screenSafeArea = insets
        }
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(true)
    }

    private var paperBackground: some View {
        LinearGradient(
            colors: [
                OokoTheme.pool,
                OokoTheme.foam,
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    /// Sheets peeking under the active page — notepad stack read.
    @ViewBuilder
    private func notepadStack(pad: CGRect) -> some View {
        let offsets: [(CGFloat, CGFloat)] = [(10, 10), (5, 5)]
        ForEach(Array(offsets.enumerated()), id: \.offset) { _, o in
            RoundedRectangle(cornerRadius: pageCorner, style: .continuous)
                .fill(OokoTheme.foam)
                .overlay {
                    RoundedRectangle(cornerRadius: pageCorner, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.05), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
                .frame(width: pad.width, height: pad.height)
                .position(x: pad.midX + o.0, y: pad.midY + o.1)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func topSheet(pad: CGRect) -> some View {
        let dragX = -pageDrag * pad.width * 0.92
        let dragY = -pageDrag * 36
        let dragRot = Double(pageDrag) * -8

        ZStack {
            RoundedRectangle(cornerRadius: pageCorner, style: .continuous)
                .fill(OokoTheme.foam)
                .overlay {
                    RoundedRectangle(cornerRadius: pageCorner, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.12), radius: 14, y: 8)
                .allowsHitTesting(false)

            PencilCanvasView(
                controller: canvas,
                isInteractionEnabled: canAct && pageDrag < 0.02
            )
            .clipShape(RoundedRectangle(cornerRadius: pageCorner, style: .continuous))
        }
        .frame(width: pad.width, height: pad.height)
        .position(x: pad.midX, y: pad.midY)
        .offset(x: dragX, y: dragY)
        .rotationEffect(.degrees(dragRot), anchor: .bottomLeading)
        .opacity(tearPhase == .idle ? 1 : 0)
        .zIndex(3)
        .accessibilityElement(children: .contain)
        .accessibilityHint("Two-finger tap to undo. Green check saves to My Drawings and starts a new page.")
    }

    /// Bottom half of the half-folded Duo: a soft desk under the buttons and tray.
    private func laptopDeck(in size: CGSize) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: size.height / 2)
            OokoTheme.foamDeep.opacity(0.5)
        }
        .allowsHitTesting(false)
    }

    /// Back, My Drawings, Eraser and Check, placed by `PadChromeLayout` (shared
    /// with Letters, so every control is where a child expects it).
    private func drawChrome(in size: CGSize) -> some View {
        let layout = chromeLayout(in: size)

        return ZStack {
            DrawChromeButton(
                systemImage: "chevron.left",
                role: .neutral,
                enabled: true,
                diameter: layout.backSize,
                accessibilityLabel: "Back"
            ) {
                canvas.flushDraft()
                dismiss()
            }
            .position(layout.backCenter)

            DrawingsShelfButton(diameter: layout.buttonSize) {
                openDrawings()
            }
            .disabled(!canAct)
            .placed(in: layout.chooserSlot, alignment: layout.chooserAlignment)

            // Same pink eraser as Letters: wipes the page in place (two-finger
            // tap undoes). The next save is a new drawing, so a re-opened one
            // stays on the shelf.
            DrawChromeButton(
                systemImage: "eraser.fill",
                role: .erase,
                enabled: canAct,
                fadesWhenDisabled: false,
                diameter: layout.buttonSize,
                accessibilityLabel: "Start over"
            ) {
                eraseAll()
            }
            .position(layout.eraserCenter)

            DrawChromeButton(
                systemImage: "checkmark",
                role: .save,
                enabled: canAct,
                fadesWhenDisabled: false,
                diameter: layout.checkSize,
                accessibilityLabel: "Save and new page"
            ) {
                handlePageAction(save: true, in: size)
            }
            .position(layout.checkCenter)
        }
        .frame(width: size.width, height: size.height)
    }

    private func chromeLayout(in size: CGSize) -> PadChromeLayout {
        PadChromeLayout(
            size: size,
            safeArea: screenSafeArea,
            trayInset: canvas.trayInset,
            trayWidth: canvas.trayWidth,
            controls: kid,
            isRegular: horizontalSizeClass == .regular && verticalSizeClass == .regular,
            isLaptop: isLaptopPosture,
            chooser: .button
        )
    }

    private func padRect(in size: CGSize) -> CGRect {
        chromeLayout(in: size).paper
    }

    /// Ink → tear away (save optional). Blank → flip only, never saves.
    private func eraseAll() {
        guard canAct else { return }
        setEditing(nil)
        canvas.clearUndoably()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func handlePageAction(save: Bool, in size: CGSize) {
        guard canAct else { return }
        if canvas.hasContent {
            beginTearAway(save: save, in: size)
        } else {
            setEditing(nil)
            flipBlankPage()
        }
    }

    private func flipBlankPage() {
        isFlippingBlank = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        withAnimation(.easeIn(duration: 0.26)) {
            pageDrag = 1
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            var cut = Transaction()
            cut.disablesAnimations = true
            withTransaction(cut) {
                pageDrag = 0
            }
            isFlippingBlank = false
        }
    }

    private func beginTearAway(save: Bool, in size: CGSize) {
        guard tearPhase == .idle, canvas.hasContent else { return }

        let pad = padRect(in: size)
        guard let snapshot = canvas.exportImage(size: pad.size) ?? canvas.exportPageImage() else {
            return
        }
        let ink = canvas.drawing
        let replacing = editingDrawingID
        setEditing(nil)

        tearImage = snapshot
        tearOffset = .zero
        tearRotation = 0
        tearScale = 1
        tearOpacity = 1
        tearPhase = .lifting

        canvas.clearUndoably()

        let flyX = save ? -size.width * 0.75 : -size.width * 0.55
        let flyY = save ? -size.height * 0.15 : size.height * 0.15
        let spin = save ? Double.random(in: -14 ... -6) : Double.random(in: 12 ... 22)

        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            tearScale = 1.02
            tearOffset = CGSize(width: -12, height: -10)
            tearRotation = -4
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            tearPhase = .flying
            withAnimation(.easeIn(duration: 0.48)) {
                tearOffset = CGSize(width: flyX, height: flyY)
                tearRotation = spin
                tearScale = save ? 0.85 : 0.55
                tearOpacity = 0
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            if save {
                _ = try? drawingStore.save(drawing: ink, image: snapshot, replacing: replacing)
                withAnimation(.easeOut(duration: 0.2)) {
                    showSaveFlash = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    withAnimation(.easeOut(duration: 0.25)) {
                        showSaveFlash = false
                    }
                }
            }
            tearPhase = .idle
            tearImage = nil
            tearOffset = .zero
            tearRotation = 0
            tearScale = 1
            tearOpacity = 1
        }
    }
}

// MARK: - My Drawings

extension DrawView {
    private func openDrawings() {
        guard canAct else { return }
        canvas.flushDraft()
        // The PencilKit tray floats above SwiftUI; hide it under the shelf.
        canvas.setToolPickerVisible(false)
        withAnimation(.spring(response: 0.38, dampingFraction: 0.9)) {
            showingDrawings = true
        }
    }

    private func closeDrawings() {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.92)) {
            showingDrawings = false
        }
        canvas.setToolPickerVisible(true)
    }

    /// Puts a saved drawing back on the pad. Ink already there is saved first
    /// (into its own saved drawing if it was re-opened) so nothing is lost.
    private func openSaved(_ saved: OokoDrawing) {
        defer { closeDrawings() }
        guard saved.id != editingDrawingID else { return }
        guard let strokes = drawingStore.pencilDrawing(for: saved) else { return }

        let current = canvas.drawing
        if !current.strokes.isEmpty, let image = canvas.exportPageImage() {
            _ = try? drawingStore.save(drawing: current, image: image, replacing: editingDrawingID)
        }

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        canvas.load(strokes)
        setEditing(saved.id)
    }

    private func setEditing(_ id: UUID?) {
        editingDrawingID = id
        DrawingDraftStore.editingDrawingID = id
    }
}

// MARK: - Top chrome

private struct DrawChromeButton: View {
    enum Role {
        case neutral
        case erase
        case save
    }

    let systemImage: String
    let role: Role
    var enabled: Bool = true
    /// Eraser/check stay full strength even while an animation is running.
    var fadesWhenDisabled: Bool = true
    var diameter: CGFloat = DrawChromeButton.diameter
    let accessibilityLabel: String
    let action: () -> Void

    /// Reference size the icons are drawn for; they scale with `diameter`.
    static let diameter: CGFloat = 54
    private var size: CGFloat { diameter }

    var body: some View {
        Button(action: action) {
            ZStack {
                SoftReefToyCircle(
                    fill: fill,
                    depth: depth,
                    diameter: size
                )

                Image(systemName: systemImage)
                    .font(.system(size: iconSize * diameter / Self.diameter, weight: .bold))
                    .foregroundStyle(foreground)
                    .offset(y: -1)
            }
            // A near miss still counts, instead of leaving a dot on the page.
            .kidHitSlop(8)
        }
        .buttonStyle(SoftReefPressStyle())
        .disabled(!enabled)
        .opacity(enabled || !fadesWhenDisabled ? 1 : 0.45)
        .accessibilityLabel(accessibilityLabel)
    }

    private var iconSize: CGFloat {
        switch role {
        case .neutral: OokoTheme.backIconSize * Self.diameter / OokoTheme.backButtonSize
        case .erase: 20
        case .save: 20
        }
    }

    private var fill: Color {
        switch role {
        case .neutral: OokoTheme.foam
        case .erase: OokoTheme.eraserPink
        case .save: OokoTheme.kelp
        }
    }

    private var depth: Color {
        switch role {
        case .neutral: OokoTheme.foamDeep
        case .erase: OokoTheme.eraserPinkDeep
        case .save: OokoTheme.kelpDeep
        }
    }

    private var foreground: Color {
        switch role {
        case .neutral:
            return OokoTheme.reefInk
        case .erase, .save:
            return .white
        }
    }
}

#Preview {
    NavigationStack {
        DrawView()
    }
    .environmentObject(DrawingStore())
}
