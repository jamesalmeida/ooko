import SwiftUI

/// "Who's playing?" Every kid's big circle, and a plus to add one. Shown when
/// Ooko opens with two or more kids, and when a kid taps their circle on Home.
struct ProfilePickerView: View {
    /// Back to Home. `nil` when Ooko is asking at launch: someone has to pick.
    var onClose: (() -> Void)?
    /// After a kid is picked or added.
    var onChosen: () -> Void = {}

    @EnvironmentObject private var profiles: ProfileStore
    @Environment(\.kidControls) private var kid
    @State private var addingKid = false

    var body: some View {
        GeometryReader { geo in
            let short = min(geo.size.width, geo.size.height)
            let avatar = min(220, max(112, (short * 0.26).rounded()))
            let columns = max(2, min(4, Int((geo.size.width - 32) / (avatar + 36))))

            ZStack(alignment: .topLeading) {
                SoftReefHomeBackground()

                ScrollView {
                    VStack(spacing: avatar * 0.22) {
                        Text("Who’s playing?")
                            .ookoFont(short > 700 ? 48 : 34, weight: .heavy, relativeTo: .largeTitle)
                            .foregroundStyle(OokoTheme.reefInk)
                            .multilineTextAlignment(.center)
                            .padding(.top, kid.back + 24)

                        LazyVGrid(
                            columns: Array(
                                repeating: GridItem(.fixed(avatar + 16), spacing: 24),
                                count: min(columns, profiles.profiles.count + 1)
                            ),
                            spacing: 28
                        ) {
                            ForEach(profiles.profiles) { profile in
                                kidButton(profile, size: avatar)
                            }
                            addButton(size: avatar)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 40)
                    .frame(minHeight: geo.size.height * 0.8)
                }

                if let onClose {
                    SoftReefChromeIconButton(
                        systemImage: "chevron.left",
                        diameter: kid.back,
                        font: .system(size: KidControlSize.backIcon(for: kid.back), weight: .bold),
                        accessibilityLabel: "Back"
                    ) {
                        onClose()
                    }
                    .padding(.leading, OokoTheme.screenMargin)
                    .padding(.top, 8)
                }
            }
        }
        .fullScreenCover(isPresented: $addingKid) {
            ProfileCreationView(canCancel: true) { _ in
                addingKid = false
                onChosen()
            } onCancel: {
                addingKid = false
            }
        }
    }

    private func kidButton(_ profile: KidProfile, size: CGFloat) -> some View {
        let isCurrent = profile.id == profiles.currentID
        return Button {
            profiles.select(profile.id)
            onChosen()
        } label: {
            VStack(spacing: 12) {
                KidAvatarView(profile: profile, picture: profiles.pictures[profile.id], size: size)
                    .overlay {
                        // The kid playing now, when picking from Home.
                        if isCurrent, onClose != nil {
                            Circle()
                                .stroke(OokoTheme.reefInk.opacity(0.55), lineWidth: 4)
                                .padding(-9)
                        }
                    }
                Text(profile.displayName)
                    .ookoFont(size > 150 ? 28 : 22, weight: .bold, relativeTo: .title2)
                    .foregroundStyle(OokoTheme.reefInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel(profile.displayName)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func addButton(size: CGFloat) -> some View {
        Button {
            addingKid = true
        } label: {
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(OokoTheme.foam.opacity(0.7))
                    Circle()
                        .strokeBorder(
                            OokoTheme.reefInk.opacity(0.35),
                            style: StrokeStyle(lineWidth: 4, dash: [12, 10])
                        )
                    Image(systemName: "plus")
                        .font(.system(size: size * 0.34, weight: .heavy))
                        .foregroundStyle(OokoTheme.reefInk.opacity(0.6))
                }
                .frame(width: size, height: size)

                // Keeps the plus in line with the kids' circles.
                Text(" ")
                    .ookoFont(size > 150 ? 28 : 22, weight: .bold, relativeTo: .title2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel("Add a kid")
    }
}
