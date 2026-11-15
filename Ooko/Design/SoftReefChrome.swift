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

/// Full-bleed water for Talk with Ooko (icons cleared; companion floats near top).
struct SoftReefTalkBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                OokoTheme.talkShallow,
                OokoTheme.talkMid,
                OokoTheme.talkDeep,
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
                .overlay(alignment: .top) {
                    // Soft top sheen without blur (blur was costly under Xcode Debug).
                    shape
                        .stroke(Color.white.opacity(0.35), lineWidth: 1.25)
                        .opacity(0.9)
                }
        }
        .shadow(color: .black.opacity(0.10), radius: 8, y: 5)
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
        .shadow(color: .black.opacity(0.18), radius: 5, y: 3)
    }
}

/// Coral shutter with a deeper lip — Camera’s primary Soft Reef control.
struct SoftReefShutter: View {
    var isBusy: Bool = false
    var diameter: CGFloat = 88

    private var outer: CGFloat { diameter }
    private var inner: CGFloat { diameter * 68 / 88 }
    private var scale: CGFloat { diameter / 88 }

    var body: some View {
        ZStack {
            Circle()
                .fill(OokoTheme.coralDeep)
                .frame(width: outer, height: outer)
                .offset(y: 4 * scale)

            Circle()
                .fill(OokoTheme.foam)
                .frame(width: outer, height: outer)
                .overlay {
                    Circle()
                        .stroke(OokoTheme.foamDeep, lineWidth: 5 * scale)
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
                    .font(.system(size: 27 * scale, weight: .bold, design: .rounded))
                    .foregroundStyle(OokoTheme.reefInk)
            }
        }
        .shadow(color: .black.opacity(0.22), radius: 6, y: 4)
        .accessibilityElement(children: .ignore)
    }
}

// MARK: - Compact chrome control

/// Foam toy circle + SF Symbol — Camera / Photos / Draw kid chrome.
/// With no `diameter` it takes the screen's standard kid size (`kidControls`).
struct SoftReefChromeIconButton: View {
    @Environment(\.kidControls) private var kid

    let systemImage: String
    var diameter: CGFloat?
    var iconColor: Color = OokoTheme.reefInk
    var font: Font = .title3.bold()
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                SoftReefToyCircle(
                    fill: OokoTheme.foam,
                    depth: OokoTheme.foamDeep,
                    diameter: diameter ?? kid.standard
                )

                Image(systemName: systemImage)
                    .font(font)
                    .foregroundStyle(iconColor)
                    .offset(y: -1)
            }
            .kidHitSlop(6)
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel(accessibilityLabel)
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
