import PencilKit
import SwiftUI

struct DrawView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var photoStore: PhotoStore

    @StateObject private var canvas = PencilCanvasController()

    @State private var tearPhase: TearPhase = .idle
    @State private var tearImage: UIImage?
    @State private var tearOffset: CGSize = .zero
    @State private var tearRotation: Double = 0
    @State private var tearScale: CGFloat = 1
    @State private var tearOpacity: Double = 1
    @State private var showSaveFlash = false
    /// Interactive drag while turning the top notepad sheet (0…1).
    @State private var pageDrag: CGFloat = 0
    /// Blank page is mid-flip (sheet leaving; no save).
    @State private var isFlippingBlank = false

    private enum TearPhase: Equatable {
        case idle
        case lifting
        case flying
    }

    private var canTurnPage: Bool {
        tearPhase == .idle && !isFlippingBlank
    }

    private let pageCorner: CGFloat = 28

    var body: some View {
        ZStack {
            paperBackground

            GeometryReader { geo in
                let pad = padRect(in: geo.size)

                ZStack {
                    notepadStack(pad: pad)

                    topSheet(pad: pad, in: geo.size)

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

            if showSaveFlash {
                Color.white.opacity(0.35)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .allowsHitTesting(false)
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

    /// Sheets peeking under the active page — infinite notepad read.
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
    private func topSheet(pad: CGRect, in size: CGSize) -> some View {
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
                isInteractionEnabled: canTurnPage && pageDrag < 0.02
            )
            .clipShape(RoundedRectangle(cornerRadius: pageCorner, style: .continuous))

            // Swipe strip first; fold sits on top so taps reach the dog-ear.
            PageTurnEdge(
                enabled: canTurnPage,
                edgeWidth: PencilCanvasController.pageTurnEdgeWidth
            ) { progress in
                pageDrag = progress
            } onCommit: {
                pageDrag = 0
                turnPage(in: size)
            } onCancel: {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    pageDrag = 0
                }
            }

            // Small dog-ear: tap (or swipe the right edge) for a new page.
            // Ink → save into Photos; blank → flip only (never save empty).
            VStack {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    CornerFoldIndicator(enabled: canTurnPage) {
                        turnPage(in: size)
                    }
                    .padding(.trailing, 1)
                    .padding(.bottom, 1)
                }
            }
            .allowsHitTesting(canTurnPage)
        }
        .frame(width: pad.width, height: pad.height)
        .position(x: pad.midX, y: pad.midY)
        .offset(x: dragX, y: dragY)
        .rotationEffect(.degrees(dragRot), anchor: .bottomLeading)
        .opacity(tearPhase == .idle ? 1 : 0)
        .zIndex(3)
        .accessibilityElement(children: .contain)
        .accessibilityHint("Swipe or tap the folded corner for a new page. Only drawings are saved.")
    }

    @ViewBuilder
    private func drawChrome(in size: CGSize) -> some View {
        let landscape = size.width > size.height
        let close = DrawChromeButton(
            systemImage: "xmark",
            role: .neutral,
            enabled: true,
            accessibilityLabel: "Close"
        ) {
            canvas.flushDraft()
            dismiss()
        }
        let undo = DrawChromeButton(
            systemImage: "arrow.uturn.backward",
            role: .neutral,
            enabled: canvas.canUndo && canTurnPage,
            accessibilityLabel: "Undo"
        ) {
            canvas.undo()
        }
        let trash = DrawChromeButton(
            systemImage: "trash.fill",
            role: .trash,
            enabled: canvas.hasContent && canTurnPage,
            accessibilityLabel: "Throw away drawing"
        ) {
            beginTearAway(save: false, in: size)
        }

        if landscape {
            HStack {
                VStack(spacing: 12) {
                    close
                    undo
                    trash
                    Spacer(minLength: 0)
                }
                .padding(.leading, 14)
                .padding(.top, 14)

                Spacer(minLength: 0)
            }
        } else {
            VStack {
                HStack(spacing: 10) {
                    close
                    Spacer(minLength: 8)
                    undo
                    trash
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Spacer()
            }
        }
    }

    private func padRect(in size: CGSize) -> CGRect {
        let landscape = size.width > size.height
        let picker = canvas.toolPickerInsets
        let chromeLeading: CGFloat = landscape ? 72 : 16
        let chromeTop: CGFloat = landscape ? 16 : 72
        // Extra room on trailing/bottom so the notepad stack peeks.
        let trailingPad: CGFloat = 22
        let bottomPad: CGFloat = 18

        let x = chromeLeading + picker.leading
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

    /// Flip to a fresh sheet. Saves into Photos only when there’s ink —
    /// blank pages turn freely and are never written to the store.
    private func turnPage(in size: CGSize) {
        guard canTurnPage else { return }
        if canvas.hasContent {
            beginTearAway(save: true, in: size)
        } else {
            flipBlankPage()
        }
    }

    /// Slide the blank sheet off, then hard-cut back onto the next pad —
    /// no spring-back (that read as “page refused to turn”).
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
        guard let snapshot = canvas.exportImage(size: pad.size) ?? canvas.exportImageForPhotos() else {
            return
        }

        tearImage = snapshot
        tearOffset = .zero
        tearRotation = 0
        tearScale = 1
        tearOpacity = 1
        tearPhase = .lifting
        pageDrag = 0

        canvas.clearUndoably()

        // Notepad flip: sheet slides up-left off the stack.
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
                _ = try? photoStore.save(image: snapshot)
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

// MARK: - Corner fold (page-turn affordance)

/// Small bottom-trailing dog-ear — tap for a new page (same as edge swipe).
private struct CornerFoldIndicator: View {
    var enabled: Bool
    var action: () -> Void

    private let size: CGFloat = 40

    var body: some View {
        Button(action: action) {
            Canvas { context, canvasSize in
                let s = min(canvasSize.width, canvasSize.height)
                // Peek of the sheet underneath.
                var under = Path()
                under.move(to: CGPoint(x: s, y: 0))
                under.addLine(to: CGPoint(x: s, y: s))
                under.addLine(to: CGPoint(x: 0, y: s))
                under.closeSubpath()
                context.fill(under, with: .color(OokoTheme.pool.opacity(0.55)))

                // Folded flap.
                var flap = Path()
                flap.move(to: CGPoint(x: 0, y: s))
                flap.addLine(to: CGPoint(x: s, y: 0))
                flap.addLine(to: CGPoint(x: s * 0.12, y: 0))
                flap.addQuadCurve(
                    to: CGPoint(x: 0, y: s * 0.12),
                    control: CGPoint(x: 0, y: 0)
                )
                flap.closeSubpath()
                context.fill(
                    flap,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(white: 0.97),
                            Color(white: 0.88),
                        ]),
                        startPoint: CGPoint(x: s * 0.15, y: s * 0.85),
                        endPoint: CGPoint(x: s * 0.85, y: s * 0.15)
                    )
                )

                // Soft crease.
                var crease = Path()
                crease.move(to: CGPoint(x: 0, y: s))
                crease.addLine(to: CGPoint(x: s, y: 0))
                context.stroke(
                    crease,
                    with: .color(Color.black.opacity(0.08)),
                    lineWidth: 1
                )
            }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.12), radius: 3, x: -1, y: 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel("New page")
        .accessibilityHint("Opens a fresh notepad page. Saves your drawing if you drew something.")
    }
}

// MARK: - Page turn edge (infinite notepad)

/// Narrow trailing strip — drag left to flip the top sheet.
private struct PageTurnEdge: View {
    var enabled: Bool
    var edgeWidth: CGFloat
    var onDrag: (CGFloat) -> Void
    var onCommit: () -> Void
    var onCancel: () -> Void

    private let commitThreshold: CGFloat = 0.28

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Color.clear
                .frame(width: edgeWidth)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { value in
                            guard enabled else { return }
                            // Dragging left increases progress.
                            let progress = min(1, max(0, -value.translation.width / 160))
                            onDrag(progress)
                        }
                        .onEnded { value in
                            guard enabled else { return }
                            let progress = min(1, max(0, -value.translation.width / 160))
                            if progress >= commitThreshold {
                                onCommit()
                            } else {
                                onCancel()
                            }
                        }
                )
                .accessibilityLabel("New page")
                .accessibilityHint("Swipe left for a fresh page. Only drawings are saved.")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction {
                    if enabled { onCommit() }
                }
        }
        .allowsHitTesting(enabled)
    }
}

// MARK: - Top chrome

private struct DrawChromeButton: View {
    enum Role {
        case neutral
        case trash
    }

    let systemImage: String
    let role: Role
    var enabled: Bool = true
    let accessibilityLabel: String
    let action: () -> Void

    private let size: CGFloat = 54

    var body: some View {
        Button(action: action) {
            ZStack {
                SoftReefToyCircle(
                    fill: OokoTheme.foam,
                    depth: OokoTheme.foamDeep,
                    diameter: size
                )

                Image(systemName: systemImage)
                    .font(.system(size: role == .trash ? 17 : 18, weight: .bold))
                    .foregroundStyle(foreground)
                    .offset(y: -1)
            }
        }
        .buttonStyle(SoftReefPressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(accessibilityLabel)
    }

    private var foreground: Color {
        switch role {
        case .neutral:
            return enabled ? OokoTheme.reefInk : OokoTheme.reefInk.opacity(0.35)
        case .trash:
            // Icon-only danger cue — foam toy, not a filled “fun delete” button.
            return enabled ? OokoTheme.danger : OokoTheme.danger.opacity(0.35)
        }
    }
}

#Preview {
    NavigationStack {
        DrawView()
    }
    .environmentObject(PhotoStore())
}
