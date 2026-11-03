import PencilKit
import SwiftUI

struct DrawView: View {
    @Environment(\.dismiss) private var dismiss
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

    @ViewBuilder
    private func drawChrome(in size: CGSize) -> some View {
        let metrics = chromeMetrics(in: size)
        let buttonSize = isLaptopPosture ? Self.laptopButtonSize : metrics.buttonSize
        let backButton = DrawChromeButton(
            systemImage: "chevron.left",
            role: .neutral,
            enabled: true,
            diameter: isLaptopPosture ? Self.laptopButtonSize : OokoTheme.backButtonSize,
            accessibilityLabel: "Back"
        ) {
            canvas.flushDraft()
            dismiss()
        }
        let shelf = DrawingsShelfButton(diameter: buttonSize) {
            openDrawings()
        }
        .disabled(!canAct)
        // Same pink eraser as Letters: wipes the page in place (two-finger tap
        // undoes). The next save is a new drawing, so a re-opened one stays on the shelf.
        let eraser = DrawChromeButton(
            systemImage: "eraser.fill",
            role: .erase,
            enabled: canAct,
            fadesWhenDisabled: false,
            diameter: buttonSize,
            accessibilityLabel: "Start over"
        ) {
            eraseAll()
        }
        let save = DrawChromeButton(
            systemImage: "checkmark",
            role: .save,
            enabled: canAct,
            fadesWhenDisabled: false,
            diameter: buttonSize,
            accessibilityLabel: "Save and new page"
        ) {
            handlePageAction(save: true, in: size)
        }

        if isLaptopPosture {
            // Bottom half, above the PencilKit tray, with bigger buttons.
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: size.height / 2)
                    .allowsHitTesting(false)

                HStack(spacing: 28) {
                    backButton
                    shelf
                    Spacer(minLength: 8)
                    eraser
                    save
                }
                .padding(.horizontal, 32)
                .frame(maxHeight: .infinity)
                .padding(.bottom, canvas.toolPickerInsets.bottom + 16)
            }
        } else {
            // The paper runs to the top with Back on its top-left corner (same
            // spot in every orientation). My Drawings sits under the paper's
            // left edge, Eraser + Check under its right edge: in a row between
            // the paper and the tray, or beside the floating tray in landscape.
            let pad = padRect(in: size)
            let back = OokoTheme.backButtonSize
            let rowY = metrics.besideTray
                ? size.height - canvas.toolPickerInsets.bottom / 2 - 4
                : pad.maxY + Self.stackPeek + Self.rowGap + buttonSize / 2
            let checkX = pad.maxX - buttonSize / 2

            ZStack {
                backButton
                    .position(
                        x: pad.minX + Self.backCornerInset + back / 2,
                        y: pad.minY + Self.backCornerInset + back / 2
                    )
                shelf
                    .position(x: pad.minX + buttonSize / 2, y: rowY)
                eraser
                    .position(x: checkX - buttonSize - Self.rowSpacing, y: rowY)
                save
                    .position(x: checkX, y: rowY)
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private static let chromeInset: CGFloat = 16
    private static let laptopButtonSize: CGFloat = OokoTheme.laptopButtonSize
    /// Back's inset from the paper's top-left corner (matches Letters).
    private static let backCornerInset: CGFloat = 14
    /// How far the notepad sheets peek out under the page.
    private static let stackPeek: CGFloat = 10
    /// Gap above and below the button row between the paper and the tray.
    private static let rowGap: CGFloat = 8
    private static let rowSpacing: CGFloat = 12
    /// Rough width of the floating PencilKit tray (it doesn't report its frame
    /// while it floats), to fit buttons beside it in landscape.
    private static let floatingTrayWidth: CGFloat = 620

    private struct ChromeMetrics {
        /// My Drawings / Eraser / Check diameter.
        var buttonSize: CGFloat
        /// Landscape with the tray floating along the bottom: the buttons share
        /// its band instead of taking a row of their own.
        var besideTray: Bool
    }

    /// Bottom buttons match Back where there's room. Landscape iPad / iPhone Duo
    /// fit them beside the floating tray (shrinking if the sides are narrow);
    /// a phone in landscape docks the tray on the trailing edge, so they get a
    /// smaller row under the paper.
    private func chromeMetrics(in size: CGSize) -> ChromeMetrics {
        let full = OokoTheme.backButtonSize
        guard size.width > size.height else {
            return ChromeMetrics(buttonSize: full, besideTray: false)
        }
        guard canvas.toolPickerInsets.trailing == 0 else {
            return ChromeMetrics(buttonSize: DrawChromeButton.diameter, besideTray: false)
        }
        let side = (size.width - Self.floatingTrayWidth) / 2
        // Eraser + Check, plus the margin and a gap to the tray.
        let fit = ((side - Self.chromeInset - 2 * Self.rowSpacing) / 2).rounded(.down)
        return ChromeMetrics(
            buttonSize: min(full, max(DrawChromeButton.minDiameter, fit)),
            besideTray: true
        )
    }

    private func padRect(in size: CGSize) -> CGRect {
        if isLaptopPosture {
            // Top (standing) half only; the stack peeks out above the hinge.
            let inset: CGFloat = 20
            return CGRect(
                x: inset,
                y: inset,
                width: max(120, size.width - inset - 30),
                height: max(120, size.height / 2 - inset - 22)
            )
        }
        let picker = canvas.toolPickerInsets
        let metrics = chromeMetrics(in: size)
        // Paper runs to the top; Back floats on its top-left corner.
        let chromeTop: CGFloat = 12
        // Extra room on trailing/bottom so the notepad stack peeks.
        let trailingPad: CGFloat = 22
        // Beside the tray: just room for the stack to peek. Otherwise a row of
        // buttons sits between the paper and the tray.
        let bottomPad: CGFloat = metrics.besideTray
            ? 18
            : Self.stackPeek + 2 * Self.rowGap + metrics.buttonSize + OokoTheme.toyDepth

        let x = Self.chromeInset + picker.leading
        let y = chromeTop + picker.top
        let width = size.width - x - trailingPad - picker.trailing
        let height = size.height - y - bottomPad - picker.bottom

        return CGRect(
            x: x,
            y: y,
            width: max(120, width),
            height: max(120, height)
        )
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

    static let diameter: CGFloat = 54
    /// Smallest the bottom buttons shrink to when a narrow screen needs it.
    static let minDiameter: CGFloat = 48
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
