import SwiftUI

/// A kid's round picture: their selfie (or a picture a parent chose), or the
/// first letter of their name on their color. Soft Reef toy circle with a lip.
struct KidAvatarView: View {
    let profile: KidProfile
    var picture: UIImage?
    let size: CGFloat

    var body: some View {
        let colors = KidAvatarColors(index: profile.colorIndex)
        let ring = max(3, size * 0.045)

        ZStack {
            Circle()
                .fill(colors.depth)
                .offset(y: max(3, size * 0.035))

            Circle()
                .fill(colors.fill)

            if let picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size - ring * 2, height: size - ring * 2)
                    .clipShape(Circle())
            } else {
                Text(profile.initial)
                    .font(Font(OokoTypography.uiFont(size: size * 0.46, weight: .heavy)))
                    .foregroundStyle(colors.letter)
                    .offset(y: -size * 0.01)
            }

            Circle()
                .stroke(Color.white.opacity(0.4), lineWidth: 1.25)
                .mask {
                    LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .center)
                }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.16), radius: 6, y: 4)
        .accessibilityHidden(true)
    }
}

/// The six avatar colors, from the Soft Reef palette.
struct KidAvatarColors {
    let fill: Color
    let depth: Color
    let letter: Color

    init(index: Int) {
        switch ((index % KidProfile.colorCount) + KidProfile.colorCount) % KidProfile.colorCount {
        case 0: (fill, depth, letter) = (OokoTheme.coral, OokoTheme.coralDeep, OokoTheme.reefInk)
        case 1: (fill, depth, letter) = (OokoTheme.aqua, OokoTheme.aquaDeep, OokoTheme.reefInk)
        case 2: (fill, depth, letter) = (OokoTheme.ookoPurple, OokoTheme.deepPurple, .white)
        case 3: (fill, depth, letter) = (OokoTheme.sun, OokoTheme.sunDeep, OokoTheme.reefInk)
        case 4: (fill, depth, letter) = (OokoTheme.kelp, OokoTheme.kelpDeep, OokoTheme.reefInk)
        default: (fill, depth, letter) = (OokoTheme.eraserPink, OokoTheme.eraserPinkDeep, OokoTheme.reefInk)
        }
    }

    /// What VoiceOver calls each color.
    static func name(_ index: Int) -> String {
        switch ((index % KidProfile.colorCount) + KidProfile.colorCount) % KidProfile.colorCount {
        case 0: "Coral"
        case 1: "Aqua"
        case 2: "Purple"
        case 3: "Yellow"
        case 4: "Green"
        default: "Pink"
        }
    }
}

/// The current kid's circle, top-left on Home, with their name under it.
/// Tapping it opens "Who's playing?".
struct KidProfileButton: View {
    @EnvironmentObject private var profiles: ProfileStore
    let size: CGFloat
    let action: () -> Void

    /// Room the name takes under the circle (`HomeGridLayout` leaves it free).
    static func nameHeight(for size: CGFloat) -> CGFloat {
        (fontSize(for: size) * 1.3).rounded() + nameGap
    }

    private static let nameGap: CGFloat = 5

    private static func fontSize(for size: CGFloat) -> CGFloat {
        min(22, max(15, (size * 0.24).rounded()))
    }

    var body: some View {
        if let kid = profiles.current {
            Button(action: action) {
                KidAvatarView(profile: kid, picture: profiles.pictures[kid.id], size: size)
                    .kidHitSlop(6)
                    .padding(.bottom, Self.nameHeight(for: size))
                    // Hung under the circle so a long name does not push it
                    // sideways; it may reach a little past the circle.
                    .overlay(alignment: .bottom) {
                        Text(kid.displayName)
                            .ookoFont(Self.fontSize(for: size), weight: .bold, relativeTo: .subheadline)
                            .foregroundStyle(OokoTheme.reefInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: size + 2 * (OokoTheme.screenMargin - 4))
                    }
            }
            .buttonStyle(SoftReefPressStyle())
            .accessibilityLabel(kid.displayName)
            .accessibilityHint("Change who is playing, or add a kid")
        }
    }
}
