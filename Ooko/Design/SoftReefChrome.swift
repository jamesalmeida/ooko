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

// MARK: - Toy circle (camera / compact kid controls)

/// Round Soft Reef control — plastic lip, not liquid glass.
struct SoftReefToyCircle: View {
    let fill: Color
    let depth: Color
    var diameter: CGFloat = 54
    var depthOffset: CGFloat = OokoTheme.toyDepth * 0.7

    var body: some View {
        ZStack {
            Circle()
                .fill(depth)
                .offset(y: depthOffset)

            Circle()
                .fill(fill)
                .overlay {
                    Circle()
                        .stroke(Color.white.opacity(0.4), lineWidth: 1.25)
                        .mask {
                            LinearGradient(
                                colors: [.white, .clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        }
                }
        }
        .frame(width: diameter, height: diameter)
        .compositingGroup()
        .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
    }
}

/// Coral shutter with a deeper lip — Camera’s primary Soft Reef control.
struct SoftReefShutter: View {
    var isBusy: Bool = false

    private let outer: CGFloat = 88
    private let inner: CGFloat = 68

    var body: some View {
        ZStack {
            Circle()
                .fill(OokoTheme.coralDeep)
                .frame(width: outer, height: outer)
                .offset(y: 4)

            Circle()
                .fill(OokoTheme.foam)
                .frame(width: outer, height: outer)
                .overlay {
                    Circle()
                        .stroke(OokoTheme.foamDeep, lineWidth: 5)
                }

            Circle()
                .fill(OokoTheme.coral)
                .frame(width: inner, height: inner)
                .overlay {
                    Circle()
                        .stroke(Color.white.opacity(0.35), lineWidth: 1.5)
                        .mask {
                            LinearGradient(
                                colors: [.white, .clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        }
                }

            if isBusy {
                ProgressView()
                    .tint(OokoTheme.reefInk)
            } else {
                Image(systemName: "camera.fill")
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .foregroundStyle(OokoTheme.reefInk)
            }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.28), radius: 10, y: 5)
        .accessibilityElement(children: .ignore)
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
