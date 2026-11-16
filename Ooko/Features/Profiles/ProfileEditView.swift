import SwiftUI

/// A kid changes their own profile, from the pencil on "Who's playing?": name,
/// picture (a new selfie) and color. The green check saves; Back leaves it as
/// it was. A parent can lock a kid's profile in Settings, which hides the pencil.
struct ProfileEditView: View {
    let kidID: UUID
    let onDone: () -> Void

    @EnvironmentObject private var profiles: ProfileStore
    @Environment(\.kidControls) private var kid
    @FocusState private var nameFocused: Bool
    @State private var name: String
    @State private var colorIndex: Int
    @State private var newPicture: UIImage?
    @State private var takingSelfie = false

    init(profile: KidProfile, onDone: @escaping () -> Void) {
        kidID = profile.id
        self.onDone = onDone
        _name = State(initialValue: profile.trimmedName)
        _colorIndex = State(initialValue: profile.colorIndex)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What the avatar will look like once saved.
    private var draft: KidProfile {
        KidProfile(id: kidID, name: trimmedName, age: KidProfile.defaultAge, colorIndex: colorIndex)
    }

    var body: some View {
        GeometryReader { geo in
            let short = min(geo.size.width, geo.size.height)
            let big = short > 700
            let avatar = min(short * 0.42, big ? 260 : 170)

            ZStack {
                SoftReefHomeBackground()

                VStack(spacing: 0) {
                    HStack {
                        SoftReefChromeIconButton(
                            systemImage: "chevron.left",
                            diameter: kid.back,
                            font: .system(size: KidControlSize.backIcon(for: kid.back), weight: .bold),
                            accessibilityLabel: "Back"
                        ) {
                            onDone()
                        }
                        Spacer()
                    }
                    .frame(height: kid.back)
                    .padding(.horizontal, OokoTheme.screenMargin)
                    .padding(.top, 8)

                    ScrollView {
                        VStack(spacing: big ? 30 : 22) {
                            KidAvatarView(
                                profile: draft,
                                picture: newPicture ?? profiles.pictures[kidID],
                                size: avatar
                            )

                            KidNameField(name: $name, big: big, submitLabel: .done, focused: $nameFocused) {
                                nameFocused = false
                            }

                            if SelfieCameraView.isAvailable {
                                KidCameraButton(
                                    accessibilityLabel: "Take a new picture"
                                ) {
                                    nameFocused = false
                                    takingSelfie = true
                                }
                            }

                            KidColorRow(selection: $colorIndex, width: min(640, geo.size.width - 48))
                        }
                        .frame(maxWidth: 640)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 24)
                        .padding(.top, big ? 32 : 12)
                        .padding(.bottom, 24)
                    }
                    .scrollDismissesKeyboard(.interactively)

                    HStack {
                        Spacer()
                        checkButton
                    }
                    .padding(.horizontal, OokoTheme.screenMargin + 4)
                    .padding(.bottom, 16)
                }
            }
        }
        .fullScreenCover(isPresented: $takingSelfie) {
            SelfieCameraView { image in
                if let image { newPicture = image }
                takingSelfie = false
            }
        }
    }

    private var checkButton: some View {
        let size = kid.primary
        let canSave = !trimmedName.isEmpty
        return Button {
            profiles.edit(kidID, name: trimmedName, colorIndex: colorIndex, newPicture: newPicture)
            onDone()
        } label: {
            ZStack {
                SoftReefToyCircle(fill: OokoTheme.kelp, depth: OokoTheme.kelpDeep, diameter: size)
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.4, weight: .heavy))
                    .foregroundStyle(.white)
            }
            .kidHitSlop()
        }
        .buttonStyle(SoftReefPressStyle())
        .disabled(!canSave)
        .opacity(canSave ? 1 : 0.4)
        .accessibilityLabel("Done")
    }
}

/// The big name box, for making and changing a profile.
struct KidNameField: View {
    @Binding var name: String
    let big: Bool
    var submitLabel: SubmitLabel = .next
    var focused: FocusState<Bool>.Binding
    var onSubmit: () -> Void = {}

    static let longestName = 24

    var body: some View {
        TextField("", text: $name, prompt: Text("Name").foregroundStyle(OokoTheme.muted.opacity(0.6)))
            .font(Font(OokoTypography.uiFont(size: big ? 44 : 34, weight: .bold)))
            .foregroundStyle(OokoTheme.reefInk)
            .multilineTextAlignment(.center)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(submitLabel)
            .focused(focused)
            .onSubmit(onSubmit)
            .padding(.vertical, 18)
            .padding(.horizontal, 20)
            .background(OokoTheme.foam, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(OokoTheme.line, lineWidth: 2)
            }
            .onChange(of: name) { _, newValue in
                if newValue.count > Self.longestName { name = String(newValue.prefix(Self.longestName)) }
            }
            .accessibilityLabel("Name")
    }
}

/// The coral camera circle that takes a profile selfie.
struct KidCameraButton: View {
    @Environment(\.kidControls) private var kid
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                SoftReefToyCircle(fill: OokoTheme.coral, depth: OokoTheme.coralDeep, diameter: kid.primary)
                Image(systemName: "camera.fill")
                    .font(.system(size: kid.primary * 0.36, weight: .bold))
                    .foregroundStyle(OokoTheme.reefInk)
            }
            .kidHitSlop()
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Six dots to pick the avatar color: the circle behind the letter, and the
/// ring around a picture.
struct KidColorRow: View {
    @Environment(\.kidControls) private var kid
    @Binding var selection: Int
    /// The room there is across the screen; the dots shrink to fit.
    let width: CGFloat

    var body: some View {
        let spacing: CGFloat = 12
        // Six dots plus the ring around the chosen one fit across the screen.
        let fit = (width - spacing * 5 - 12) / CGFloat(KidProfile.colorCount)
        let dot = max(36, min(kid.standard * 0.8, fit))
        HStack(spacing: spacing) {
            ForEach(0..<KidProfile.colorCount, id: \.self) { index in
                let colors = KidAvatarColors(index: index)
                let selected = selection == index
                Button {
                    selection = index
                } label: {
                    Circle()
                        .fill(colors.fill)
                        .frame(width: dot, height: dot)
                        .overlay {
                            if selected {
                                Circle().stroke(OokoTheme.reefInk, lineWidth: 4).padding(-6)
                            }
                        }
                        .kidHitSlop(4)
                }
                .buttonStyle(SoftReefPressStyle())
                .accessibilityLabel(KidAvatarColors.name(index))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.top, 6)
    }
}
