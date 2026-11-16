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
}

/// The current kid's circle, top-left on Home. Tapping it opens "Who's playing?".
struct KidProfileButton: View {
    @EnvironmentObject private var profiles: ProfileStore
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        if let kid = profiles.current {
            Button(action: action) {
                KidAvatarView(profile: kid, picture: profiles.pictures[kid.id], size: size)
                    .kidHitSlop(6)
            }
            .buttonStyle(SoftReefPressStyle())
            .accessibilityLabel(kid.displayName)
            .accessibilityHint("Change who is playing, or add a kid")
        }
    }
}
