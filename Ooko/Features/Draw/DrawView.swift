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
    /// Blank-page flip progress (0…1) — never saves.
    @State private var pageDrag: CGFloat = 0
    @State private var isFlippingBlank = false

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
        .accessibilityHint("Two-finger tap to undo. Green check saves drawings and starts a new page.")
    }

    @ViewBuilder
    private func drawChrome(in size: CGSize) -> some View {
        let back = DrawChromeButton(
            systemImage: "chevron.left",
            role: .neutral,
            enabled: true,
            accessibilityLabel: "Back"
        ) {
            canvas.flushDraft()
            dismiss()
        }
        // Always full opacity — blank page still flips (never saves).
        let trash = DrawChromeButton(
            systemImage: "trash.fill",
            role: .trash,
            enabled: canAct,
            fadesWhenDisabled: false,
            accessibilityLabel: "Throw away drawing"
        ) {
            handlePageAction(save: false, in: size)
        }
        let save = DrawChromeButton(
            systemImage: "checkmark",
            role: .save,
            enabled: canAct,
            fadesWhenDisabled: false,
            accessibilityLabel: "Save and new page"
        ) {
            handlePageAction(save: true, in: size)
        }

        if size.width > size.height {
            // Landscape: height is scarce, so chrome moves to a leading sidebar
            // and the pad takes the full height.
            HStack {
                VStack(spacing: 14) {
                    back
                    Spacer(minLength: 8)
                    trash
                    save
                }
                .padding(.leading, Self.chromeInset)
                .padding(.vertical, 12)

                Spacer()
            }
        } else {
            VStack {
                HStack(spacing: 12) {
                    back
                    Spacer(minLength: 8)
                    trash
                    save
                }
                .padding(.horizontal, Self.chromeInset)
                .padding(.top, 8)

                Spacer()
            }
        }
    }

    private static let chromeInset: CGFloat = 16
    /// Leading sidebar width in landscape: inset + button + gap to the pad.
    private static let sidebarWidth: CGFloat = chromeInset + DrawChromeButton.diameter + 14

    private func padRect(in size: CGSize) -> CGRect {
        let landscape = size.width > size.height
        let picker = canvas.toolPickerInsets
        let chromeLeading: CGFloat = landscape ? Self.sidebarWidth : Self.chromeInset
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

    /// Ink → tear away (save optional). Blank → flip only, never write to Photos.
    private func handlePageAction(save: Bool, in size: CGSize) {
        guard canAct else { return }
        if canvas.hasContent {
            beginTearAway(save: save, in: size)
        } else {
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
        guard let snapshot = canvas.exportImage(size: pad.size) ?? canvas.exportImageForPhotos() else {
            return
        }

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

// MARK: - Top chrome

private struct DrawChromeButton: View {
    enum Role {
        case neutral
        case trash
        case save
    }

    let systemImage: String
    let role: Role
    var enabled: Bool = true
    /// Trash/check stay full strength even while an animation is running.
    var fadesWhenDisabled: Bool = true
    let accessibilityLabel: String
    let action: () -> Void

    static let diameter: CGFloat = 54
    private var size: CGFloat { Self.diameter }

    var body: some View {
        Button(action: action) {
            ZStack {
                SoftReefToyCircle(
                    fill: fill,
                    depth: depth,
                    diameter: size
                )

                Image(systemName: systemImage)
                    .font(.system(size: iconSize, weight: .bold))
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
        case .neutral: 18
        case .trash: 17
        case .save: 20
        }
    }

    private var fill: Color {
        switch role {
        case .neutral: OokoTheme.foam
        case .trash: OokoTheme.danger
        case .save: OokoTheme.kelp
        }
    }

    private var depth: Color {
        switch role {
        case .neutral: OokoTheme.foamDeep
        case .trash: OokoTheme.dangerDeep
        case .save: OokoTheme.kelpDeep
        }
    }

    private var foreground: Color {
        switch role {
        case .neutral:
            return OokoTheme.reefInk
        case .trash, .save:
            return .white
        }
    }
}

#Preview {
    NavigationStack {
        DrawView()
    }
    .environmentObject(PhotoStore())
}
