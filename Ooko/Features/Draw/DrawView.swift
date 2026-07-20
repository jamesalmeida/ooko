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

                    // Dog-ear lives on the pad; peel = save + fresh page.
                    PagePeelCorner(
                        enabled: canvas.hasContent && tearPhase == .idle
                    ) {
                        beginTearAway(save: true, in: geo.size)
                    }
                    .frame(width: pad.width, height: pad.height)
                    .position(x: pad.midX, y: pad.midY)

                    drawChrome(in: geo.size)
                }
                .onChange(of: geo.size) { _, newSize in
                    canvas.updateLayoutForCanvasSize(newSize)
                }
                .onAppear {
                    OrientationLock.setLandscapeAllowed(true)
                    canvas.restoreDraftIfNeeded()
                    // Wait until the representable is in a window before installing PKToolPicker.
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

/// Subtle dog-ear on the bottom-right. Drag down/out to peel — saves into Photos
/// and leaves a blank page. No separate green checkmark.
private struct PagePeelCorner: View {
    var enabled: Bool
    var onPeel: () -> Void

    @State private var peelProgress: CGFloat = 0

    private let corner: CGFloat = 56
    private let peelThreshold: CGFloat = 36

    var body: some View {
        GeometryReader { geo in
            let size = min(corner + peelProgress * 0.35, 78)

            ZStack(alignment: .bottomTrailing) {
                Color.clear

                if enabled {
                    dogEar(size: size)
                        .frame(width: size, height: size)
                        .contentShape(PeelTriangle())
                        .gesture(
                            DragGesture(minimumDistance: 4)
                                .onChanged { value in
                                    // Peel toward bottom-trailing (away from page).
                                    let outward = max(0, value.translation.width)
                                        + max(0, value.translation.height)
                                    peelProgress = min(outward, 80)
                                }
                                .onEnded { value in
                                    let outward = max(0, value.translation.width)
                                        + max(0, value.translation.height)
                                    if outward >= peelThreshold {
                                        peelProgress = 0
                                        onPeel()
                                    } else {
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                            peelProgress = 0
                                        }
                                    }
                                }
                        )
                        .accessibilityElement()
                        .accessibilityLabel("New page")
                        .accessibilityHint("Peels this drawing into Photos and starts a blank page")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction {
                            onPeel()
                        }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(enabled)
    }

    private func dogEar(size: CGFloat) -> some View {
        ZStack(alignment: .bottomTrailing) {
            // Soft shadow under the fold.
            PeelTriangle()
                .fill(Color.black.opacity(0.10))
                .frame(width: size, height: size)
                .offset(x: 1.5, y: 1.5)

            PeelTriangle()
                .fill(
                    LinearGradient(
                        colors: [
                            OokoTheme.foam,
                            OokoTheme.foamDeep,
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)
                .overlay {
                    PeelTriangle()
                        .stroke(OokoTheme.reefInk.opacity(0.12), lineWidth: 1)
                }
                // Slight lift as the kid peels.
                .rotationEffect(.degrees(Double(peelProgress) * 0.12), anchor: .bottomTrailing)
                .offset(
                    x: peelProgress * 0.15,
                    y: peelProgress * 0.15
                )
        }
        .padding(.trailing, 2)
        .padding(.bottom, 2)
    }
}

private struct PeelTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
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
