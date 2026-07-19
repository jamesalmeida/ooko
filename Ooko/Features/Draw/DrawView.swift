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
                        .fill(Color(red: 1.0, green: 0.99, blue: 0.97))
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

                    topChrome(in: geo.size)
                }
            }
            .onAppear {
                DispatchQueue.main.async {
                    canvas.installToolPickerIfNeeded()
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
                Color(red: 0.93, green: 0.96, blue: 0.99),
                Color(red: 0.98, green: 0.95, blue: 0.92)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    private func topChrome(in size: CGSize) -> some View {
        VStack {
            HStack(spacing: 10) {
                DrawChromeButton(
                    systemImage: "xmark",
                    role: .neutral,
                    enabled: true,
                    accessibilityLabel: "Close"
                ) {
                    dismiss()
                }

                Spacer(minLength: 8)

                DrawChromeButton(
                    systemImage: "arrow.uturn.backward",
                    role: .neutral,
                    enabled: canvas.canUndo && tearPhase == .idle,
                    accessibilityLabel: "Undo"
                ) {
                    canvas.undo()
                }

                DrawChromeButton(
                    systemImage: "trash.fill",
                    role: .trash,
                    enabled: canvas.hasContent && tearPhase == .idle,
                    accessibilityLabel: "Throw away drawing"
                ) {
                    beginTearAway(save: false, in: size)
                }

                DrawChromeButton(
                    systemImage: "checkmark",
                    role: .save,
                    enabled: canvas.hasContent && tearPhase == .idle,
                    accessibilityLabel: "Save drawing"
                ) {
                    beginTearAway(save: true, in: size)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer()
        }
    }

    private func padRect(in size: CGSize) -> CGRect {
        let top: CGFloat = 72
        let bottom = canvas.toolPickerBottomInset
        let side: CGFloat = 16
        return CGRect(
            x: side,
            y: top,
            width: size.width - side * 2,
            height: max(120, size.height - top - bottom)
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

        // Undoable clear — trash (and save) can be reversed with Undo.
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
    let accessibilityLabel: String
    let action: () -> Void

    private let size: CGFloat = 48

    private var trashFill: Color { Color(red: 0.95, green: 0.32, blue: 0.36) }
    private var saveFill: Color { Color(red: 0.22, green: 0.72, blue: 0.38) }
    private var ink: Color { Color(red: 0.08, green: 0.10, blue: 0.14) }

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
        case .trash, .save:
            return .white
        }
    }
}

private struct DrawChromeGlass: ViewModifier {
    let role: DrawChromeButton.Role
    let enabled: Bool

    private var trashFill: Color { Color(red: 0.95, green: 0.32, blue: 0.36) }
    private var saveFill: Color { Color(red: 0.22, green: 0.72, blue: 0.38) }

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
        case .save:
            return .regular.tint(saveFill).interactive()
        }
    }

    private var fallbackFill: AnyShapeStyle {
        switch role {
        case .neutral:
            return AnyShapeStyle(.regularMaterial)
        case .trash:
            return AnyShapeStyle(enabled ? trashFill : trashFill.opacity(0.45))
        case .save:
            return AnyShapeStyle(enabled ? saveFill : saveFill.opacity(0.45))
        }
    }
}

#Preview {
    NavigationStack {
        DrawView()
    }
    .environmentObject(PhotoStore())
}
