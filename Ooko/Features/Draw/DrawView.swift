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

    private enum TearPhase: Equatable {
        case idle
        case lifting
        case flying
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
                isInteractionEnabled: tearPhase == .idle && pageDrag < 0.02
            )
            .clipShape(RoundedRectangle(cornerRadius: pageCorner, style: .continuous))

            // Trailing edge: swipe left to flip to a fresh page (saves ink).
            PageTurnEdge(
                enabled: tearPhase == .idle,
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
        }
        .frame(width: pad.width, height: pad.height)
        .position(x: pad.midX, y: pad.midY)
        .offset(x: dragX, y: dragY)
        .rotationEffect(.degrees(dragRot), anchor: .bottomLeading)
        .opacity(tearPhase == .idle ? 1 : 0)
        .zIndex(3)
        .accessibilityElement(children: .contain)
        .accessibilityHint("Swipe left from the right edge for a new page")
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
            enabled: canvas.canUndo && tearPhase == .idle,
            accessibilityLabel: "Undo"
        ) {
            canvas.undo()
        }
        let trash = DrawChromeButton(
            systemImage: "trash.fill",
            role: .trash,
            enabled: canvas.hasContent && tearPhase == .idle,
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

    /// Flip to a fresh sheet — saves into Photos when there’s ink.
    private func turnPage(in size: CGSize) {
        if canvas.hasContent {
            beginTearAway(save: true, in: size)
        } else {
            // Empty sheet still “turns” lightly so the notepad feels infinite.
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                pageDrag = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                pageDrag = 0
            }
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
                .accessibilityHint("Swipe left for a fresh notepad page. Saves your drawing first.")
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

    private let size: CGFloat = 48

    private var trashFill: Color { OokoTheme.danger }
    private var ink: Color { OokoTheme.reefInk }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: role == .trash ? 17 : 18, weight: .bold))
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .contentShape(Circle())
                .modifier(DrawChromeGlass(role: role, enabled: enabled))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(accessibilityLabel)
    }

    private var foreground: Color {
        switch role {
        case .neutral:
            return enabled ? ink : ink.opacity(0.35)
        case .trash:
            return .white
        }
    }
}

private struct DrawChromeGlass: ViewModifier {
    let role: DrawChromeButton.Role
    let enabled: Bool

    private var trashFill: Color { OokoTheme.danger }

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(glassStyle, in: Circle())
        } else {
            content.background {
                Circle().fill(fallbackFill)
            }
            .overlay {
                if role == .neutral {
                    Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 1)
                }
            }
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        }
    }

    @available(iOS 26.0, *)
    private var glassStyle: Glass {
        switch role {
        case .neutral:
            return .regular.interactive()
        case .trash:
            return .regular.tint(trashFill).interactive()
        }
    }

    private var fallbackFill: AnyShapeStyle {
        switch role {
        case .neutral:
            return AnyShapeStyle(.regularMaterial)
        case .trash:
            return AnyShapeStyle(enabled ? trashFill : trashFill.opacity(0.45))
        }
    }
}

#Preview {
    NavigationStack {
        DrawView()
    }
    .environmentObject(PhotoStore())
}
