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

    private enum TearPhase: Equatable {
        case idle
        case lifting
        case flying
    }

    var body: some View {
        ZStack {
            paperBackground

            GeometryReader { geo in
                let pad = padRect(in: geo.size)

                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(OokoTheme.foam)
                        .overlay {
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
                        }
                        .shadow(color: .black.opacity(0.08), radius: 12, y: 6)
                        .frame(width: pad.width, height: pad.height)
                        .position(x: pad.midX, y: pad.midY)
                        .opacity(tearPhase == .idle ? 1 : 0)
                        .allowsHitTesting(false)

                    PencilCanvasView(
                        controller: canvas,
                        isInteractionEnabled: tearPhase == .idle
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .frame(width: pad.width, height: pad.height)
                    .position(x: pad.midX, y: pad.midY)
                    .opacity(tearPhase == .idle ? 1 : 0)

                    if let tearImage, tearPhase != .idle {
                        Image(uiImage: tearImage)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: pad.width, height: pad.height)
                            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                            .shadow(color: .black.opacity(0.18), radius: 16, y: 10)
                            .scaleEffect(tearScale)
                            .rotationEffect(.degrees(tearRotation))
                            .offset(tearOffset)
                            .opacity(tearOpacity)
                            .position(x: pad.midX, y: pad.midY)
                            .allowsHitTesting(false)
                    }

                    // Dog-ear above the pad; canvas excludes this corner from hit-testing.
                    PagePeelCorner(
                        enabled: canvas.hasContent && tearPhase == .idle,
                        pageCornerRadius: 28
                    ) {
                        beginTearAway(save: true, in: geo.size)
                    }
                    .frame(width: pad.width, height: pad.height)
                    .position(x: pad.midX, y: pad.midY)
                    .zIndex(5)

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
            // Left rail — keeps chrome off the short-edge tool picker on the right.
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
        let trailingPad: CGFloat = 16
        let bottomPad: CGFloat = 12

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

        // Undoable clear — trash / peel can be reversed with Undo.
        canvas.clearUndoably()

        let flyX = save ? size.width * 0.35 : -size.width * 0.55
        let flyY = save ? size.height * 0.42 : size.height * 0.15
        let spin = save ? Double.random(in: -8 ... -3) : Double.random(in: 12 ... 22)

        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            tearScale = 1.04
            tearOffset = CGSize(width: 0, height: -18)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            tearPhase = .flying
            withAnimation(.easeIn(duration: 0.55)) {
                tearOffset = CGSize(width: flyX, height: flyY)
                tearRotation = spin
                tearScale = save ? 0.22 : 0.55
                tearOpacity = 0
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.78) {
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

// MARK: - Page peel (save + new sheet)

/// Bottom-trailing dog-ear. Tap turns the page; drag **up-left** to peel.
/// Looks like a folded paper tip pointing toward the page center.
private struct PagePeelCorner: View {
    var enabled: Bool
    var pageCornerRadius: CGFloat = 28
    var onPeel: () -> Void

    @State private var peelProgress: CGFloat = 0

    private let hitSize: CGFloat = PencilCanvasController.peelExclusionSize
    private let peelThreshold: CGFloat = 28

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                Color.clear

                if enabled {
                    let flap = hitSize - 6

                    Button(action: onPeel) {
                        dogEar(size: flap)
                            .frame(width: flap, height: flap)
                            .frame(width: hitSize, height: hitSize, alignment: .bottomTrailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .highPriorityGesture(
                        DragGesture(minimumDistance: 6)
                            .onChanged { value in
                                // Peel by pulling the corner up + left (toward page center).
                                peelProgress = Self.peelAmount(for: value.translation)
                            }
                            .onEnded { value in
                                let amount = Self.peelAmount(for: value.translation)
                                if amount >= peelThreshold {
                                    peelProgress = 0
                                    onPeel()
                                } else {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                        peelProgress = 0
                                    }
                                }
                            }
                    )
                    .accessibilityLabel("New page")
                    .accessibilityHint("Saves this drawing to Photos and starts a blank page. Drag up and left to peel.")
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(enabled)
    }

    /// Positive when dragging toward the upper-left.
    private static func peelAmount(for translation: CGSize) -> CGFloat {
        min(100, max(0, -translation.width) + max(0, -translation.height))
    }

    private func dogEar(size: CGFloat) -> some View {
        let shape = FoldedPageCorner(pageCornerRadius: min(pageCornerRadius, size * 0.38))

        return ZStack {
            // Shadow on the page under the flap (no blur — cheaper on device).
            shape
                .fill(Color.black.opacity(0.14))
                .offset(x: -2, y: -2)

            // Underside of the folded tip (slightly warmer than the page).
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.97, green: 0.95, blue: 0.90),
                            OokoTheme.foamDeep,
                        ],
                        startPoint: UnitPoint(x: 0.15, y: 0.15),
                        endPoint: UnitPoint(x: 1, y: 1)
                    )
                )

            // Crease line (hypotenuse).
            shape
                .stroke(OokoTheme.reefInk.opacity(0.18), lineWidth: 1)
        }
        // Lift the tip further up-left while peeling.
        .rotationEffect(.degrees(Double(peelProgress) * -0.14), anchor: .bottomTrailing)
        .offset(x: -peelProgress * 0.18, y: -peelProgress * 0.18)
    }
}

/// Classic dog-ear: tip points up-left toward the page; outer corner follows the page round.
private struct FoldedPageCorner: Shape {
    var pageCornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let outer = min(pageCornerRadius, min(rect.width, rect.height) * 0.4)
        // Crease ends on the bottom + trailing edges.
        let along: CGFloat = min(rect.width, rect.height) * 0.92
        let bottom = CGPoint(x: rect.maxX - along, y: rect.maxY)
        let trailing = CGPoint(x: rect.maxX, y: rect.maxY - along)
        // Fold tip points toward the page center (up-left).
        let tip = CGPoint(
            x: rect.maxX - along * 0.72,
            y: rect.maxY - along * 0.72
        )

        var path = Path()
        path.move(to: bottom)
        path.addLine(to: CGPoint(x: rect.maxX - outer, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY - outer),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: trailing)
        path.addLine(to: tip)
        path.closeSubpath()
        return path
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
