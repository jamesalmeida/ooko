import SwiftUI

/// Makes a kid's profile in three short steps: name, age, picture. The big
/// green check moves on (bottom right, like Draw and Letters); Back goes one
/// step back. The new kid becomes the one playing.
struct ProfileCreationView: View {
    /// False for the very first kid: Ooko needs one before Home.
    let canCancel: Bool
    let onFinished: (KidProfile) -> Void
    let onCancel: () -> Void

    private enum Step: Int {
        case name
        case age
        case picture
    }

    @EnvironmentObject private var profiles: ProfileStore
    @Environment(\.kidControls) private var kid
    @FocusState private var nameFocused: Bool
    @State private var step = Step.name
    @State private var name = ""
    @State private var age: Int?
    @State private var colorIndex: Int?
    @State private var picture: UIImage?
    @State private var takingSelfie = false

    init(
        canCancel: Bool,
        onFinished: @escaping (KidProfile) -> Void,
        onCancel: @escaping () -> Void = {}
    ) {
        self.canCancel = canCancel
        self.onFinished = onFinished
        self.onCancel = onCancel
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canContinue: Bool {
        switch step {
        case .name: !trimmedName.isEmpty
        case .age: age != nil
        case .picture: true
        }
    }

    /// What the avatar will look like, before it is saved.
    private var draft: KidProfile {
        KidProfile(
            name: trimmedName,
            age: age ?? KidProfile.defaultAge,
            colorIndex: colorIndex ?? firstFreeColor
        )
    }

    private var firstFreeColor: Int {
        let used = Set(profiles.profiles.map(\.colorIndex))
        return (0..<KidProfile.colorCount).first { !used.contains($0) } ?? 0
    }

    var body: some View {
        GeometryReader { geo in
            let short = min(geo.size.width, geo.size.height)
            let big = short > 700

            ZStack {
                SoftReefHomeBackground()

                VStack(spacing: 0) {
                    HStack {
                        if step != .name || canCancel {
                            SoftReefChromeIconButton(
                                systemImage: "chevron.left",
                                diameter: kid.back,
                                font: .system(size: KidControlSize.backIcon(for: kid.back), weight: .bold),
                                accessibilityLabel: "Back"
                            ) {
                                goBack()
                            }
                        }
                        Spacer()
                        stepDots
                        Spacer()
                        Color.clear.frame(width: kid.back, height: kid.back)
                    }
                    .frame(height: kid.back)
                    .padding(.horizontal, OokoTheme.screenMargin)
                    .padding(.top, 8)

                    ScrollView {
                        content(big: big, short: short, width: min(640, geo.size.width - 48))
                            .frame(maxWidth: 640)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 24)
                            .padding(.top, big ? 48 : 24)
                            .padding(.bottom, 24)
                    }
                    .scrollDismissesKeyboard(.never)

                    HStack {
                        Spacer()
                        checkButton
                    }
                    .padding(.horizontal, OokoTheme.screenMargin + 4)
                    .padding(.bottom, 16)
                }
            }
        }
        .onAppear {
            if colorIndex == nil { colorIndex = firstFreeColor }
            nameFocused = true
        }
        .fullScreenCover(isPresented: $takingSelfie) {
            SelfieCameraView { image in
                if let image { picture = image }
                takingSelfie = false
            }
        }
    }

    // MARK: - Steps

    @ViewBuilder
    private func content(big: Bool, short: CGFloat, width: CGFloat) -> some View {
        let titleSize: CGFloat = big ? 48 : 34

        switch step {
        case .name:
            VStack(spacing: 28) {
                KidAvatarView(profile: draft, size: big ? 160 : 112)
                Text("What’s your name?")
                    .ookoFont(titleSize, weight: .heavy, relativeTo: .largeTitle)
                    .foregroundStyle(OokoTheme.reefInk)
                    .multilineTextAlignment(.center)

                TextField("", text: $name, prompt: Text("Name").foregroundStyle(OokoTheme.muted.opacity(0.6)))
                    .font(Font(OokoTypography.uiFont(size: big ? 44 : 34, weight: .bold)))
                    .foregroundStyle(OokoTheme.reefInk)
                    .multilineTextAlignment(.center)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($nameFocused)
                    .onSubmit(goForward)
                    .padding(.vertical, 18)
                    .padding(.horizontal, 20)
                    .background(OokoTheme.foam, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .stroke(OokoTheme.line, lineWidth: 2)
                    }
                    .onChange(of: name) { _, newValue in
                        if newValue.count > 24 { name = String(newValue.prefix(24)) }
                    }
            }

        case .age:
            let circle: CGFloat = big ? 104 : 72
            VStack(spacing: 28) {
                Text("How old are you?")
                    .ookoFont(titleSize, weight: .heavy, relativeTo: .largeTitle)
                    .foregroundStyle(OokoTheme.reefInk)
                    .multilineTextAlignment(.center)

                LazyVGrid(
                    columns: Array(repeating: GridItem(.fixed(circle), spacing: big ? 22 : 14), count: 4),
                    spacing: big ? 22 : 14
                ) {
                    ForEach(Array(KidProfile.ageRange), id: \.self) { value in
                        ageButton(value, size: circle)
                    }
                }
            }

        case .picture:
            let avatar = min(short * 0.5, big ? 300 : 200)
            VStack(spacing: 26) {
                KidAvatarView(profile: draft, picture: picture, size: avatar)

                Text(draft.displayName)
                    .ookoFont(titleSize, weight: .heavy, relativeTo: .largeTitle)
                    .foregroundStyle(OokoTheme.reefInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)

                if SelfieCameraView.isAvailable {
                    Button {
                        takingSelfie = true
                    } label: {
                        ZStack {
                            SoftReefToyCircle(fill: OokoTheme.coral, depth: OokoTheme.coralDeep, diameter: kid.primary)
                            Image(systemName: "camera.fill")
                                .font(.system(size: kid.primary * 0.36, weight: .bold))
                                .foregroundStyle(OokoTheme.reefInk)
                        }
                        .kidHitSlop()
                    }
                    .buttonStyle(SoftReefPressStyle())
                    .accessibilityLabel(picture == nil ? "Take a picture" : "Take a new picture")
                }

                colorRow(width: width)
            }
        }
    }

    private func ageButton(_ value: Int, size: CGFloat) -> some View {
        let selected = age == value
        return Button {
            age = value
        } label: {
            ZStack {
                SoftReefToyCircle(
                    fill: selected ? OokoTheme.sun : OokoTheme.foam,
                    depth: selected ? OokoTheme.sunDeep : OokoTheme.foamDeep,
                    diameter: size
                )
                Text("\(value)")
                    .font(Font(OokoTypography.uiFont(size: size * 0.44, weight: .heavy)))
                    .foregroundStyle(OokoTheme.reefInk)
            }
            .scaleEffect(selected ? 1.08 : 1)
            .animation(.easeOut(duration: 0.12), value: selected)
            .kidHitSlop(4)
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel("\(value)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Color for the circle behind the letter (and around a picture).
    private func colorRow(width: CGFloat) -> some View {
        let spacing: CGFloat = 12
        // Six dots plus the ring around the chosen one fit across the screen.
        let fit = (width - spacing * 5 - 12) / CGFloat(KidProfile.colorCount)
        let dot = max(36, min(kid.standard * 0.8, fit))
        return HStack(spacing: spacing) {
            ForEach(0..<KidProfile.colorCount, id: \.self) { index in
                let colors = KidAvatarColors(index: index)
                let selected = (colorIndex ?? firstFreeColor) == index
                Button {
                    colorIndex = index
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
                .accessibilityLabel("Color \(index + 1)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.top, 6)
    }

    private var stepDots: some View {
        HStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(index <= step.rawValue ? OokoTheme.reefInk.opacity(0.7) : OokoTheme.reefInk.opacity(0.18))
                    .frame(width: 12, height: 12)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step.rawValue + 1) of 3")
    }

    private var checkButton: some View {
        let size = kid.primary
        return Button(action: goForward) {
            ZStack {
                SoftReefToyCircle(fill: OokoTheme.kelp, depth: OokoTheme.kelpDeep, diameter: size)
                Image(systemName: step == .picture ? "checkmark" : "arrow.right")
                    .font(.system(size: size * 0.4, weight: .heavy))
                    .foregroundStyle(.white)
            }
            .kidHitSlop()
        }
        .buttonStyle(SoftReefPressStyle())
        .disabled(!canContinue)
        .opacity(canContinue ? 1 : 0.4)
        .accessibilityLabel(step == .picture ? "Done" : "Next")
    }

    // MARK: - Moving between steps

    private func goForward() {
        guard canContinue else { return }
        switch step {
        case .name:
            nameFocused = false
            withAnimation(.easeInOut(duration: 0.2)) { step = .age }
        case .age:
            withAnimation(.easeInOut(duration: 0.2)) { step = .picture }
        case .picture:
            let profile = profiles.add(
                name: trimmedName,
                age: age ?? KidProfile.defaultAge,
                colorIndex: colorIndex ?? firstFreeColor,
                picture: picture
            )
            onFinished(profile)
        }
    }

    private func goBack() {
        switch step {
        case .name:
            onCancel()
        case .age:
            withAnimation(.easeInOut(duration: 0.2)) { step = .name }
            nameFocused = true
        case .picture:
            withAnimation(.easeInOut(duration: 0.2)) { step = .age }
        }
    }
}
