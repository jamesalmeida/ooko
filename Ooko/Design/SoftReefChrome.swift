import SwiftUI

// MARK: - Backgrounds

/// Peach → mist → water wash for Kid home (Ooko floats in the bottom water).
struct SoftReefHomeBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                OokoTheme.homeHorizon,
                OokoTheme.homeMist,
                OokoTheme.homeWater,
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

// MARK: - Toy tile

/// Soft plastic activity tile — fill + deeper lip, not liquid glass.
struct SoftReefToyTile: View {
    let fill: Color
    let depth: Color
    var cornerRadius: CGFloat = OokoTheme.tileRadius

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            shape
                .fill(depth)
                .offset(y: OokoTheme.toyDepth)

            shape
                .fill(fill)
                .overlay {
                    // Soft top sheen — reads as molded plastic, not glass blur.
                    shape
                        .stroke(Color.white.opacity(0.45), lineWidth: 1.5)
                        .blur(radius: 0.2)
                        .mask {
                            LinearGradient(
                                colors: [.white, .clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        }
                }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.12), radius: 12, y: 8)
    }
}

// MARK: - Press

/// Soft Reef kid press: ~96% scale, slight drop, ~80–100ms.
struct SoftReefPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .scaleEffect(pressed ? OokoTheme.pressScale : 1)
            .offset(y: pressed && !reduceMotion ? OokoTheme.pressOffsetY : 0)
            .animation(
                reduceMotion
                    ? .easeOut(duration: 0.05)
                    : .easeOut(duration: OokoTheme.pressDuration),
                value: pressed
            )
    }
}
