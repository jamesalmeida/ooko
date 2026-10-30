import PencilKit
import SwiftUI

/// Letters — draw A–Z or a–z with Soft Reef crayon tools; Ooko coaches with voice + guide.
struct LettersView: View {
    @Environment(\.dismiss) private var dismiss

    @StateObject private var canvas: PencilCanvasController = {
        let c = PencilCanvasController()
        c.persistsDrawDraft = false
        c.inkWidthProfile = .letters
        return c
    }()

    @State private var letter: Character = "A"
    @State private var guideVisible = true
    @State private var guideEmphasis = false
    /// When on, a good check jumps to a random letter instead of A→B→C.
    @State private var randomMode = false
    @State private var showingLetterPicker = false
    @State private var coachLine = LetterCoachLines.introduce("A").text
    @State private var statusChip = LetterCoachLines.chipIntroduce("A")
    @State private var speaker = LetterVoicePlayer()
    @State private var isBusy = false
    @State private var celebrate = false

    private let pageCorner: CGFloat = 28

    var body: some View {
        ZStack {
            paperBackground

            GeometryReader { geo in
                let pad = padRect(in: geo.size)

                ZStack {
                    notepadStack(pad: pad)
                    topSheet(pad: pad, canvasSize: geo.size)
                    lettersChrome()
                        .zIndex(6)
                }
                .onChange(of: geo.size) { _, newSize in
                    canvas.updateLayoutForCanvasSize(newSize)
                }
                .onAppear {
                    OrientationLock.setLandscapeAllowed(true)
                    DispatchQueue.main.async {
                        canvas.installToolPickerIfNeeded()
                        canvas.updateLayoutForCanvasSize(geo.size)
                        speak(LetterCoachLines.introduce(letter), chip: LetterCoachLines.chipIntroduce(letter))
                    }
                }
                .onDisappear {
                    speaker.stop()
                    OrientationLock.setLandscapeAllowed(false)
                }
            }

            if celebrate {
                Color.white.opacity(0.28)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(true)
        // PKToolPicker floats above sheets; hide it so it can't cover the picker grid.
        .onChange(of: showingLetterPicker) { _, showing in
            canvas.setToolPickerVisible(!showing)
        }
        .sheet(isPresented: $showingLetterPicker) {
            LetterPickerSheet(
                selected: letter,
                randomMode: randomMode,
                guideVisible: $guideVisible,
                onSelect: { chosen in
                    showingLetterPicker = false
                    randomMode = false
                    goTo(chosen, announce: true)
                },
                onRandomMode: {
                    showingLetterPicker = false
                    randomMode = true
                    goTo(LetterRound.randomLetter(excluding: letter, lowercase: letter.isLowercase), announce: true)
                },
                onSelectCase: { lowercase in
                    guard lowercase != letter.isLowercase else { return }
                    goTo(lowercase ? LetterRound.lower(letter) : LetterRound.upper(letter), announce: true)
                },
                onToggleGuide: {
                    toggleGuide(speakWhenShown: true)
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(28)
        }
    }

    private var paperBackground: some View {
        LinearGradient(
            colors: [OokoTheme.pool, OokoTheme.foam],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func notepadStack(pad: CGRect) -> some View {
        let offsets: [(CGFloat, CGFloat)] = [(10, 10), (5, 5)]
        ForEach(Array(offsets.enumerated()), id: \.offset) { _, o in
            RoundedRectangle(cornerRadius: pageCorner, style: .continuous)
                .fill(OokoTheme.foam)
                .overlay {
                    RoundedRectangle(cornerRadius: pageCorner, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.05), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
                .frame(width: pad.width, height: pad.height)
                .position(x: pad.midX + o.0, y: pad.midY + o.1)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func topSheet(pad: CGRect, canvasSize: CGSize) -> some View {
        let cornerInset: CGFloat = 14
        let actionSize: CGFloat = 54

        ZStack {
            RoundedRectangle(cornerRadius: pageCorner, style: .continuous)
                .fill(OokoTheme.foam)
                .overlay {
                    RoundedRectangle(cornerRadius: pageCorner, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.12), radius: 14, y: 8)
                .allowsHitTesting(false)

            if guideVisible {
                Text(String(letter))
                    .font(Font(LetterGuideFont.uiFont(size: min(pad.width, pad.height) * 0.78)))
                    .foregroundStyle(OokoTheme.reefInk.opacity(guideEmphasis ? 0.28 : 0.12))
                    .offset(y: -12)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: guideEmphasis)
                    .animation(.easeInOut(duration: 0.2), value: letter)
            }

            PencilCanvasView(controller: canvas, isInteractionEnabled: !isBusy)
                .clipShape(RoundedRectangle(cornerRadius: pageCorner, style: .continuous))

            VStack {
                Spacer(minLength: 0)
                HStack {
                    chromeButton(
                        systemImage: "eraser.fill",
                        fill: OokoTheme.eraserPink,
                        depth: OokoTheme.eraserPinkDeep,
                        foreground: .white,
                        label: "Start over",
                        diameter: actionSize
                    ) {
                        guard !isBusy else { return }
                        canvas.clearUndoably()
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }

                    Spacer(minLength: 0)

                    chromeButton(
                        systemImage: "checkmark",
                        fill: OokoTheme.kelp,
                        depth: OokoTheme.kelpDeep,
                        foreground: .white,
                        label: "Check letter",
                        diameter: actionSize
                    ) {
                        checkLetter(in: canvasSize)
                    }
                }
                .padding(.horizontal, cornerInset)
                .padding(.bottom, cornerInset)
            }
            .allowsHitTesting(!isBusy)
        }
        .frame(width: pad.width, height: pad.height)
        .position(x: pad.midX, y: pad.midY)
        .zIndex(3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Letter \(String(letter)) drawing pad")
        .accessibilityHint("Two-finger tap to undo. Pink eraser clears. Green check checks your letter.")
    }

    /// Kid chrome: back · centered status pill (opens letter picker).
    @ViewBuilder
    private func lettersChrome() -> some View {
        VStack(spacing: 0) {
            ZStack {
                HStack {
                    chromeButton(
                        systemImage: "chevron.left",
                        fill: OokoTheme.foam,
                        depth: OokoTheme.foamDeep,
                        foreground: OokoTheme.reefInk,
                        label: "Back"
                    ) {
                        speaker.stop()
                        dismiss()
                    }
                    Spacer(minLength: 0)
                }

                Button {
                    guard !isBusy else { return }
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    showingLetterPicker = true
                } label: {
                    HStack(spacing: 8) {
                        if randomMode {
                            Image(systemName: "shuffle")
                                .font(.system(size: 16, weight: .bold))
                        }
                        Text(statusChip)
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 14, weight: .bold))
                            .opacity(0.55)
                    }
                    .foregroundStyle(OokoTheme.reefInk)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 14)
                    .background {
                        Capsule(style: .continuous)
                            .fill(OokoTheme.foam)
                            .shadow(color: OokoTheme.foamDeep.opacity(0.9), radius: 0, y: OokoTheme.toyDepth)
                    }
                }
                .buttonStyle(SoftReefPressStyle())
                .disabled(isBusy)
                .opacity(isBusy ? 0.5 : 1)
                .accessibilityLabel(statusChip)
                .accessibilityHint("Choose a letter")
                .accessibilityValue(randomMode ? "Random mode on" : "Letter \(String(letter))")
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)

            Spacer()
        }
    }

    private func chromeButton(
        systemImage: String,
        fill: Color,
        depth: Color,
        foreground: Color,
        label: String,
        diameter: CGFloat = 54,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                SoftReefToyCircle(fill: fill, depth: depth, diameter: diameter)
                Image(systemName: systemImage)
                    .font(.system(size: diameter < 50 ? 15 : 18, weight: .bold))
                    .foregroundStyle(foreground)
                    .offset(y: -1)
            }
        }
        .buttonStyle(SoftReefPressStyle())
        .disabled(isBusy && systemImage != "chevron.left")
        .opacity(isBusy && systemImage != "chevron.left" ? 0.5 : 1)
        .accessibilityLabel(label)
    }

    private func padRect(in size: CGSize) -> CGRect {
        let picker = canvas.toolPickerInsets
        let chromeLeading: CGFloat = 16
        let chromeTop: CGFloat = 78
        let trailingPad: CGFloat = 22
        let bottomPad: CGFloat = 18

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

    private func toggleGuide(speakWhenShown: Bool) {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        withAnimation(.easeInOut(duration: 0.2)) {
            guideVisible.toggle()
            guideEmphasis = false
        }
        if guideVisible {
            if speakWhenShown {
                speak(LetterCoachLines.showGuide(letter), chip: LetterCoachLines.chipTrace(letter))
            }
            guideEmphasis = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                guideEmphasis = false
            }
        }
    }

    private func flashGuide(for seconds: Double) {
        withAnimation(.easeInOut(duration: 0.2)) {
            guideVisible = true
            guideEmphasis = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            guideEmphasis = false
        }
    }

    private func goTo(_ next: Character, announce: Bool) {
        guard !isBusy else { return }
        letter = next
        canvas.clearUndoably()
        guideEmphasis = false
        if announce {
            speak(LetterCoachLines.introduce(next), chip: LetterCoachLines.chipIntroduce(next))
        } else {
            statusChip = LetterCoachLines.chipIntroduce(next)
        }
    }

    private func advanceAfterSuccess() -> Character {
        if randomMode {
            return LetterRound.randomLetter(excluding: letter, lowercase: letter.isLowercase)
        }
        return LetterRound.letter(after: letter)
    }

    private func checkLetter(in size: CGSize) {
        guard !isBusy else { return }
        isBusy = true
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()

        let pad = padRect(in: size)
        let ink = canvas.exportImage(scale: 2) ?? canvas.exportImage(size: pad.size, scale: 2)
        let result = LetterJudge.evaluate(inkImage: ink, letter: letter)

        switch result {
        case .blank:
            flashGuide(for: 1.8)
            speak(LetterCoachLines.blank(letter), chip: LetterCoachLines.chipDrawFirst) {
                isBusy = false
            }

        case .needsPractice:
            flashGuide(for: 2.0)
            speak(LetterCoachLines.needsPractice(letter), chip: LetterCoachLines.chipTryAgain) {
                isBusy = false
            }

        case .lookingGood:
            withAnimation(.easeOut(duration: 0.15)) { celebrate = true }
            speak(LetterCoachLines.lookingGood(letter), chip: LetterCoachLines.chipGreat) {
                withAnimation(.easeOut(duration: 0.2)) { celebrate = false }
                let next = advanceAfterSuccess()
                letter = next
                canvas.clearUndoably()
                speak(LetterCoachLines.introduce(next), chip: LetterCoachLines.chipIntroduce(next)) {
                    isBusy = false
                }
            }
        }
    }

    private func speak(_ line: CoachLine, chip: String, onFinished: (() -> Void)? = nil) {
        coachLine = line.text
        statusChip = chip
        speaker.speak(line, onFinished: onFinished)
    }
}

// MARK: - Letter picker sheet

private struct LetterPickerSheet: View {
    let selected: Character
    let randomMode: Bool
    @Binding var guideVisible: Bool
    let onSelect: (Character) -> Void
    let onRandomMode: () -> Void
    let onSelectCase: (_ lowercase: Bool) -> Void
    let onToggleGuide: () -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 5)
    private let cellHeight: CGFloat = 64

    var body: some View {
        VStack(spacing: 18) {
            Text("Pick a letter")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(OokoTheme.reefInk)
                .padding(.top, 8)

            caseSwitch
                .padding(.horizontal, 18)

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(LetterRound.alphabet, id: \.self) { base in
                    let item = LetterRound.matchingCase(base, of: selected)
                    let isSelected = item == selected && !randomMode
                    Button {
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                        onSelect(item)
                    } label: {
                        Text(String(item))
                            .font(Font(LetterGuideFont.uiFont(size: 30)))
                            .foregroundStyle(isSelected ? OokoTheme.foam : OokoTheme.reefInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: cellHeight)
                            .background {
                                gridTile(
                                    fill: isSelected ? OokoTheme.ookoPurple : OokoTheme.foam,
                                    depth: isSelected ? OokoTheme.deepPurple : OokoTheme.foamDeep
                                )
                            }
                    }
                    .buttonStyle(SoftReefPressStyle())
                    .accessibilityLabel("Letter \(String(item))")
                    .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
                }

                Button {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    onRandomMode()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(OokoTheme.reefInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: cellHeight)
                        .background {
                            gridTile(
                                fill: randomMode ? OokoTheme.sun : OokoTheme.sun.opacity(0.72),
                                depth: OokoTheme.sunDeep
                            )
                        }
                }
                .buttonStyle(SoftReefPressStyle())
                .accessibilityLabel(randomMode ? "Random mode on" : "Turn on random mode")
                .accessibilityAddTraits(randomMode ? [.isSelected, .isButton] : .isButton)

                Button {
                    onToggleGuide()
                } label: {
                    Image(systemName: guideVisible ? "eye.fill" : "eye.slash.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(guideVisible ? OokoTheme.foam : OokoTheme.reefInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: cellHeight)
                        .background {
                            gridTile(
                                fill: guideVisible ? OokoTheme.coral : OokoTheme.coral.opacity(0.45),
                                depth: OokoTheme.coralDeep
                            )
                        }
                }
                .buttonStyle(SoftReefPressStyle())
                .accessibilityLabel(guideVisible ? "Hide guide letter" : "Show guide letter")
            }
            .padding(.horizontal, 18)

            Spacer(minLength: 8)
        }
        .background(OokoTheme.pool.ignoresSafeArea())
    }

    /// Big ABC / abc toy switch — picks which letters the grid, Random, and Next use.
    private var caseSwitch: some View {
        HStack(spacing: 12) {
            caseButton(title: "ABC", lowercase: false, accessibility: "Big letters")
            caseButton(title: "abc", lowercase: true, accessibility: "Little letters")
        }
    }

    private func caseButton(title: String, lowercase: Bool, accessibility: String) -> some View {
        let isOn = selected.isLowercase == lowercase
        return Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            onSelectCase(lowercase)
        } label: {
            Text(title)
                .font(Font(LetterGuideFont.uiFont(size: 26)))
                .foregroundStyle(isOn ? OokoTheme.foam : OokoTheme.reefInk)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background {
                    gridTile(
                        fill: isOn ? OokoTheme.ookoPurple : OokoTheme.foam,
                        depth: isOn ? OokoTheme.deepPurple : OokoTheme.foamDeep
                    )
                }
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel(accessibility)
        .accessibilityAddTraits(isOn ? [.isSelected, .isButton] : .isButton)
    }

    private func gridTile(fill: Color, depth: Color) -> some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(fill)
            .shadow(color: depth.opacity(0.9), radius: 0, y: 3)
    }
}

#Preview {
    NavigationStack {
        LettersView()
    }
}
