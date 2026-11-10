import PencilKit
import SwiftUI

/// Letters — draw A–Z, a–z, or both (Aa) with Soft Reef crayon tools; Ooko coaches
/// with voice + guide. Checks never block drawing for long: feedback is quick and
/// Ooko keeps talking over the next letter.
struct LettersView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Kid/parent toggle in the letter picker. Off = visual feedback only.
    @AppStorage("lettersVoiceEnabled") private var voiceEnabled = true
    /// Big, little, or both — picked with the ABC / abc / Aa switch.
    @AppStorage("lettersCaseMode") private var caseModeRaw = LetterCaseMode.upper.rawValue
    /// Subtle baseline behind the guide.
    @AppStorage("lettersGuideLines") private var guideLinesOn = true

    @StateObject private var canvas: PencilCanvasController = {
        let c = PencilCanvasController()
        c.persistsDrawDraft = false
        c.inkWidthProfile = .letters
        return c
    }()

    /// Uppercase base letter; `caseMode` decides what's drawn.
    @State private var letter: Character = "A"
    @State private var guideVisible = true
    /// Guide shown for this letter only (after a miss or a blank check) while
    /// the show-letter setting is off. Cleared when the letter changes.
    @State private var guidePeeking = false
    @State private var guideEmphasis = false
    /// When on, a good check jumps to a random letter instead of A→B→C.
    @State private var randomMode = false
    @State private var showingLetterPicker = false
    @State private var coachLine = LetterCoachLines.introduce("A", mode: .upper).text
    @State private var statusChip = LetterCoachLines.chipIntroduce("A")
    @State private var speaker = LetterVoicePlayer()
    @State private var isBusy = false
    @State private var celebrate = false
    /// Letters/numbers right this visit — every few, Ooko praises the effort.
    @State private var successes = 0
    @State private var feedback: LetterFeedback?
    @State private var feedbackToken = 0
    @State private var shakeCount = 0
    /// iPhone Duo half-folded like a laptop: pad on the top half, big buttons
    /// and the PencilKit tray on the bottom half (same as Draw).
    @State private var isLaptopPosture = false
    /// Screen height, to keep the letter picker clear of the top edge.
    @State private var containerHeight: CGFloat = 0
    /// Picker content height, so the sheet only rises as far as it needs.
    @State private var pickerContentHeight: CGFloat = 600

    private let pageCorner: CGFloat = 28

    private var caseMode: LetterCaseMode {
        LetterCaseMode(rawValue: caseModeRaw) ?? .upper
    }

    /// What's on the pad right now: "A", "a", or "Aa".
    private var target: String { caseMode.text(for: letter) }

    var body: some View {
        ZStack {
            paperBackground

            GeometryReader { geo in
                let pad = padRect(in: geo.size)

                ZStack {
                    if isLaptopPosture {
                        laptopDeck(in: geo.size)
                    }
                    notepadStack(pad: pad)
                    topSheet(pad: pad, canvasSize: geo.size)
                    lettersChrome(pad: pad, canvasSize: geo.size)
                        .zIndex(6)
                }
                .onChange(of: geo.size) { _, newSize in
                    canvas.updateLayoutForCanvasSize(newSize)
                    containerHeight = newSize.height
                }
                .onAppear {
                    OrientationLock.setLandscapeAllowed(true)
                    LetterSecondOpinion.prewarm()
                    // Saved mode may be 123 while the round starts on "A".
                    letter = LetterRound.normalized(letter, for: caseMode)
                    containerHeight = geo.size.height
                    canvas.setCrayonWidthNotch(crayonNotch(for: caseMode))
                    DispatchQueue.main.async {
                        canvas.installToolPickerIfNeeded()
                        canvas.updateLayoutForCanvasSize(geo.size)
                        introduceCurrentLetter()
                    }
                }
                .onDisappear {
                    speaker.stop()
                    OrientationLock.setLandscapeAllowed(false)
                }
            }
            // Laptop posture splits at the hinge, so measure the whole screen.
            .ignoresSafeArea(edges: isLaptopPosture ? .all : [])
            .background {
                LaptopPostureReader { isLaptop in
                    withAnimation(.easeInOut(duration: 0.25)) {
                        isLaptopPosture = isLaptop
                    }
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
        // Aa letters are smaller, so the crayon steps down a width; it steps
        // back up for one letter or a number. Kids can still change it.
        .onChange(of: caseModeRaw) { _, _ in
            canvas.setCrayonWidthNotch(crayonNotch(for: caseMode))
        }
        .sheet(isPresented: $showingLetterPicker) {
            LetterPickerSheet(
                selected: letter,
                caseMode: caseMode,
                randomMode: randomMode,
                guideVisible: $guideVisible,
                guideLinesOn: guideLinesOn,
                voiceEnabled: voiceEnabled,
                onSelect: { chosen in
                    showingLetterPicker = false
                    randomMode = false
                    goTo(chosen, announce: true)
                },
                onRandomMode: {
                    showingLetterPicker = false
                    randomMode = true
                    goTo(LetterRound.randomLetter(excluding: letter, in: caseMode), announce: true)
                },
                onSelectCase: { mode in
                    guard mode != caseMode else { return }
                    caseModeRaw = mode.rawValue
                    goTo(LetterRound.normalized(letter, for: mode), announce: true)
                },
                onToggleLines: {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    withAnimation(.easeInOut(duration: 0.2)) { guideLinesOn.toggle() }
                },
                onToggleGuide: {
                    toggleGuide(speakWhenShown: true)
                },
                onToggleVoice: {
                    toggleVoice()
                },
                compact: containerHeight > 0 && containerHeight < 760,
                onContentHeight: { height in
                    pickerContentHeight = height
                }
            )
            // Only as tall as the grid, and never up at the screen's top edge:
            // closing a full-height sheet's handle kept pulling down Search/Siri.
            .presentationDetents([.height(pickerSheetHeight)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(28)
        }
    }

    /// Crayon width notch (1…5): 2 for the smaller Aa pair, 3 for one glyph.
    private func crayonNotch(for mode: LetterCaseMode) -> Int {
        mode == .both ? 2 : 3
    }

    private var pickerSheetHeight: CGFloat {
        let fitted = pickerContentHeight + 12
        guard containerHeight > 0 else { return fitted }
        return min(fitted, containerHeight * 0.85)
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
        ZStack {
            RoundedRectangle(cornerRadius: pageCorner, style: .continuous)
                .fill(OokoTheme.foam)
                .overlay {
                    RoundedRectangle(cornerRadius: pageCorner, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.12), radius: 14, y: 8)
                .allowsHitTesting(false)

            LetterGuideView(
                letter: letter,
                mode: caseMode,
                showLetter: guideVisible || guidePeeking,
                showLines: guideLinesOn,
                emphasis: guideEmphasis
            )
            .allowsHitTesting(false)

            PencilCanvasView(controller: canvas, isInteractionEnabled: !isBusy)
                .clipShape(RoundedRectangle(cornerRadius: pageCorner, style: .continuous))

            if let feedback {
                LetterFeedbackBadge(kind: feedback)
                    .id(feedbackToken)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .scale(scale: 0.4).combined(with: .opacity)
                    )
                    .allowsHitTesting(false)
                    .zIndex(2)
            }

            // Laptop posture moves these to the bottom-half deck.
            if !isLaptopPosture {
                VStack {
                    Spacer(minLength: 0)
                    HStack(spacing: 10) {
                        eraserButton(diameter: Self.actionSize)
                        Spacer(minLength: 0)
                        letterPill(large: false)
                        Spacer(minLength: 0)
                        checkButton(diameter: Self.actionSize, canvasSize: canvasSize)
                    }
                    .padding(.horizontal, Self.cornerInset)
                    .padding(.bottom, Self.cornerInset)
                }
                .allowsHitTesting(!isBusy)
            }
        }
        .frame(width: pad.width, height: pad.height)
        .modifier(PadShake(animatableData: CGFloat(shakeCount)))
        .position(x: pad.midX, y: pad.midY)
        .zIndex(3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Letter \(target) drawing pad")
        .accessibilityHint("Two-finger tap to undo. Pink eraser clears. Green check checks your letter.")
    }

    /// Back sits on the paper's top-left corner; the letter pill sits between
    /// Eraser and Check at the bottom of the pad. Laptop posture: all of it on
    /// the bottom-half deck, bigger (see `laptopChrome`).
    @ViewBuilder
    private func lettersChrome(pad: CGRect, canvasSize: CGSize) -> some View {
        if isLaptopPosture {
            laptopChrome(in: canvasSize)
        } else {
            backButton(diameter: OokoTheme.backButtonSize)
                .position(
                    x: pad.minX + Self.cornerInset + OokoTheme.backButtonSize / 2,
                    y: pad.minY + Self.cornerInset + OokoTheme.backButtonSize / 2
                )
        }
    }

    /// Bottom half of the half-folded Duo, above the tray: Back in the top-left
    /// corner, the letter pill centered along the top, and a game-controller
    /// pair on the right — a big Check with a half-size Eraser above it and
    /// nudged right.
    private func laptopChrome(in size: CGSize) -> some View {
        let margin: CGFloat = 24
        let back = OokoTheme.laptopButtonSize
        let eraser = OokoTheme.laptopButtonSize
        let depth = OokoTheme.toyDepth
        let deckTop = size.height / 2
        let deckBottom = size.height - canvas.toolPickerInsets.bottom - 16
        let topRowY = deckTop + margin + back / 2
        let topRowBottom = deckTop + margin + back + depth
        // Check is twice the eraser, unless the deck is too short for that.
        let room = deckBottom - topRowBottom - 16 - (eraser + depth + 8) - depth
        let check = max(eraser, min(eraser * 2, room))
        let checkCenter = CGPoint(
            x: size.width - margin - 12 - check / 2,
            y: deckBottom - depth - check / 2
        )
        let eraserCenter = CGPoint(
            x: size.width - margin - eraser / 2,
            y: checkCenter.y - check / 2 - 8 - eraser / 2
        )

        return ZStack {
            backButton(diameter: back)
                .position(x: margin + back / 2, y: topRowY)

            letterPill(large: true)
                .frame(maxWidth: max(160, size.width - 2 * (margin + back + 24)))
                .position(x: size.width / 2, y: topRowY)

            eraserButton(diameter: eraser)
                .position(eraserCenter)

            checkButton(diameter: check, canvasSize: size)
                .position(checkCenter)
        }
        .frame(width: size.width, height: size.height)
    }

    /// Bottom half of the half-folded Duo: a soft desk under the buttons and tray.
    private func laptopDeck(in size: CGSize) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: size.height / 2)
            OokoTheme.foamDeep.opacity(0.5)
        }
        .allowsHitTesting(false)
    }

    private func backButton(diameter: CGFloat) -> some View {
        chromeButton(
            systemImage: "chevron.left",
            fill: OokoTheme.foam,
            depth: OokoTheme.foamDeep,
            foreground: OokoTheme.reefInk,
            label: "Back",
            diameter: diameter,
            iconSize: OokoTheme.backIconSize * diameter / OokoTheme.backButtonSize
        ) {
            speaker.stop()
            dismiss()
        }
    }

    private func eraserButton(diameter: CGFloat) -> some View {
        chromeButton(
            systemImage: "eraser.fill",
            fill: OokoTheme.eraserPink,
            depth: OokoTheme.eraserPinkDeep,
            foreground: .white,
            label: "Start over",
            diameter: diameter
        ) {
            guard !isBusy else { return }
            canvas.clearUndoably()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func checkButton(diameter: CGFloat, canvasSize: CGSize) -> some View {
        chromeButton(
            systemImage: "checkmark",
            fill: OokoTheme.kelp,
            depth: OokoTheme.kelpDeep,
            foreground: .white,
            label: "Check letter",
            diameter: diameter
        ) {
            checkLetter(in: canvasSize)
        }
    }

    /// Status pill ("Draw A", "Try again"…) — tap to open the letter picker.
    private func letterPill(large: Bool) -> some View {
        Button {
            guard !isBusy else { return }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            showingLetterPicker = true
        } label: {
            HStack(spacing: 8) {
                if randomMode {
                    Image(systemName: "shuffle")
                        .font(.system(size: large ? 20 : 16, weight: .bold))
                }
                Text(statusChip)
                    .ookoFont(large ? 26 : 20, weight: .bold, relativeTo: .title3, singleStoryA: true)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Image(systemName: "chevron.up")
                    .font(.system(size: large ? 17 : 14, weight: .bold))
                    .opacity(0.55)
            }
            .foregroundStyle(OokoTheme.reefInk)
            .padding(.horizontal, large ? 28 : 20)
            .frame(minHeight: large ? 64 : OokoTheme.minTarget)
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
        .accessibilityValue(randomMode ? "Random mode on" : "Letter \(target)")
    }

    private static let cornerInset: CGFloat = 14
    private static let actionSize: CGFloat = 54

    private func chromeButton(
        systemImage: String,
        fill: Color,
        depth: Color,
        foreground: Color,
        label: String,
        diameter: CGFloat = 54,
        iconSize: CGFloat? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                SoftReefToyCircle(fill: fill, depth: depth, diameter: diameter)
                Image(systemName: systemImage)
                    .font(.system(size: iconSize ?? 18 * diameter / 54, weight: .bold))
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
        if isLaptopPosture {
            // Top (standing) half only; the stack peeks out above the hinge.
            let inset: CGFloat = 20
            return CGRect(
                x: inset,
                y: inset,
                width: max(120, size.width - inset - 30),
                height: max(120, size.height / 2 - inset - 22)
            )
        }
        let picker = canvas.toolPickerInsets
        let chromeLeading: CGFloat = 16
        // Paper runs to the top; Back floats on its top-left corner.
        let chromeTop: CGFloat = 12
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
            guidePeeking = false
            guideEmphasis = false
        }
        if guideVisible {
            if speakWhenShown {
                speak(LetterCoachLines.showGuide(letter, mode: caseMode), chip: LetterCoachLines.chipTrace(target))
            }
            guideEmphasis = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                guideEmphasis = false
            }
        }
    }

    /// Show the guide to help after a miss. With the setting off it's a peek:
    /// it stays up for this letter, and the next letter starts hidden again.
    private func flashGuide(for seconds: Double) {
        withAnimation(.easeInOut(duration: 0.2)) {
            if !guideVisible { guidePeeking = true }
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
        guidePeeking = false
        if announce {
            introduceCurrentLetter()
        } else {
            statusChip = LetterCoachLines.chipIntroduce(target)
        }
    }

    private func introduceCurrentLetter() {
        speak(LetterCoachLines.introduce(letter, mode: caseMode), chip: LetterCoachLines.chipIntroduce(target))
    }

    private func advanceAfterSuccess() -> Character {
        if randomMode {
            return LetterRound.randomLetter(excluding: letter, in: caseMode)
        }
        return LetterRound.letter(after: letter, in: caseMode)
    }

    /// Feedback is instant and never holds the pad: try-again / draw-first let
    /// kids keep drawing right away; a good letter moves on in under a second
    /// while Ooko's praise (then the next intro) plays over the new letter.
    /// A near miss gets a brief on-device second look first (`LetterSecondOpinion`).
    private func checkLetter(in size: CGSize) {
        guard !isBusy else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()

        let pad = padRect(in: size)
        let ink = canvas.exportImage(scale: 2) ?? canvas.exportImage(size: pad.size, scale: 2)
        let scores = LetterJudge.scores(inkImage: ink, letter: letter, mode: caseMode)

        switch LetterJudge.result(for: scores) {
        case .blank:
            flashGuide(for: 1.2)
            showFeedback(.drawFirst, hold: 0.9)
            speak(LetterCoachLines.blank(letter, mode: caseMode), chip: LetterCoachLines.chipDrawFirst)

        case .needsPractice:
            guard let ink, let scores,
                  LetterSecondOpinion.isAvailable,
                  LetterSecondOpinion.isNearMiss(scores)
            else {
                showTryAgain()
                return
            }
            isBusy = true
            statusChip = LetterCoachLines.chipLookingCloser
            let checked = letter
            let mode = caseMode
            Task {
                let passes = await LetterSecondOpinion.confirms(
                    inkImage: ink, letter: checked, mode: mode, scores: scores
                )
                isBusy = false
                // The kid may have switched letters while Ooko looked.
                guard letter == checked, caseMode == mode else { return }
                if passes {
                    celebrateAndAdvance()
                } else {
                    showTryAgain()
                }
            }

        case .lookingGood:
            celebrateAndAdvance()
        }
    }

    private func showTryAgain() {
        flashGuide(for: 1.4)
        showFeedback(.tryAgain, hold: 0.9)
        if !reduceMotion {
            withAnimation(.linear(duration: 0.4)) { shakeCount += 1 }
        }
        speak(LetterCoachLines.needsPractice(letter, mode: caseMode), chip: LetterCoachLines.chipTryAgain)

        // Wipe the miss once the shake lands so they can go again on a clean page
        // (two-finger tap brings it back). Skip if they've already started over.
        let missed = letter
        let strokes = canvas.drawing.strokes.count
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard letter == missed, canvas.drawing.strokes.count == strokes else { return }
            canvas.clearUndoably()
        }
    }

    private func celebrateAndAdvance() {
        isBusy = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.easeOut(duration: 0.12)) { celebrate = true }
        showFeedback(.success, hold: 0.6)
        let next = advanceAfterSuccess()
        let mode = caseMode
        successes += 1
        let praise = LetterCoachLines.milestone(after: successes) ?? LetterCoachLines.lookingGood(letter)
        // Praise, then the next letter's name — audio only; the pad moves on now.
        speak(praise, chip: LetterCoachLines.chipGreat) {
            guard letter == next, caseMode == mode else { return }
            speak(LetterCoachLines.introduce(next, mode: mode), chip: nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            withAnimation(.easeOut(duration: 0.15)) { celebrate = false }
            letter = next
            canvas.clearUndoably()
            guideEmphasis = false
            guidePeeking = false
            statusChip = LetterCoachLines.chipIntroduce(target)
            isBusy = false
        }
    }

    /// Voice on: Ooko says the line (interrupting any earlier line). Voice off:
    /// the chip + badge carry it, and `onFinished` runs after `silentDelay`.
    private func speak(
        _ line: CoachLine,
        chip: String?,
        silentDelay: Double = 1.0,
        onFinished: (() -> Void)? = nil
    ) {
        coachLine = line.text
        if let chip {
            statusChip = chip
        }
        if voiceEnabled {
            speaker.speak(line, onFinished: onFinished)
        } else if let onFinished {
            DispatchQueue.main.asyncAfter(deadline: .now() + silentDelay) {
                onFinished()
            }
        }
    }

    private func showFeedback(_ kind: LetterFeedback, hold: Double) {
        feedbackToken += 1
        let token = feedbackToken
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.55)) {
            feedback = kind
        }
        AccessibilityNotification.Announcement(kind.accessibilityLabel).post()
        DispatchQueue.main.asyncAfter(deadline: .now() + hold) {
            guard token == feedbackToken else { return }
            withAnimation(.easeOut(duration: 0.2)) { feedback = nil }
        }
    }

    private func toggleVoice() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        voiceEnabled.toggle()
        if voiceEnabled {
            introduceCurrentLetter()
        } else {
            speaker.stop()
        }
    }
}

// MARK: - Letter picker sheet

private struct LetterPickerSheet: View {
    /// Uppercase base letter.
    let selected: Character
    let caseMode: LetterCaseMode
    let randomMode: Bool
    @Binding var guideVisible: Bool
    let guideLinesOn: Bool
    let voiceEnabled: Bool
    let onSelect: (Character) -> Void
    let onRandomMode: () -> Void
    let onSelectCase: (LetterCaseMode) -> Void
    let onToggleLines: () -> Void
    let onToggleGuide: () -> Void
    let onToggleVoice: () -> Void
    /// Short screen: smaller tiles so the whole grid fits without scrolling.
    let compact: Bool
    /// Natural height of the picker, for a sheet that fits it.
    let onContentHeight: (CGFloat) -> Void

    private var gap: CGFloat { compact ? 10 : 12 }
    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: gap), count: 5) }
    private var cellHeight: CGFloat { compact ? 56 : 64 }

    var body: some View {
        // Scrolls only when the screen is too short (phone landscape).
        ScrollView {
            content
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    onContentHeight(height)
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .ignoresSafeArea(.container, edges: .horizontal)
        .background(OokoTheme.pool.ignoresSafeArea())
    }

    private var content: some View {
        VStack(spacing: compact ? 14 : 18) {
            Text(caseMode == .numbers ? "Pick a number" : "Pick a letter")
                .ookoFont(22, weight: .bold, relativeTo: .title3, singleStoryA: true)
                .foregroundStyle(OokoTheme.reefInk)
                // Room under the grab handle.
                .padding(.top, 22)

            caseSwitch
                .padding(.horizontal, 18)

            LazyVGrid(columns: columns, spacing: gap) {
                ForEach(LetterRound.characters(for: caseMode), id: \.self) { base in
                    let item = caseMode.text(for: base)
                    let isSelected = base == selected && !randomMode
                    Button {
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                        onSelect(base)
                    } label: {
                        GuideLetterLabel(
                            text: item,
                            size: 30,
                            color: isSelected ? OokoTheme.foam : OokoTheme.reefInk
                        )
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
                    .accessibilityLabel(caseMode == .numbers ? "Number \(item)" : "Letter \(item)")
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

                Button {
                    onToggleLines()
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(guideLinesOn ? OokoTheme.foam : OokoTheme.reefInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: cellHeight)
                        .background {
                            gridTile(
                                fill: guideLinesOn ? OokoTheme.kelp : OokoTheme.kelp.opacity(0.45),
                                depth: OokoTheme.kelpDeep
                            )
                        }
                }
                .buttonStyle(SoftReefPressStyle())
                .accessibilityLabel(guideLinesOn ? "Hide writing lines" : "Show writing lines")

                Button {
                    onToggleVoice()
                } label: {
                    Image(systemName: voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(voiceEnabled ? OokoTheme.foam : OokoTheme.reefInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: cellHeight)
                        .background {
                            gridTile(
                                fill: voiceEnabled ? OokoTheme.aqua : OokoTheme.aqua.opacity(0.45),
                                depth: OokoTheme.aquaDeep
                            )
                        }
                }
                .buttonStyle(SoftReefPressStyle())
                .accessibilityLabel(voiceEnabled ? "Turn off Ooko’s voice" : "Turn on Ooko’s voice")
            }
            .padding(.horizontal, 18)
        }
        .padding(.bottom, 24)
    }

    /// Big ABC / abc / Aa / 123 toy switch — picks what the grid, Random, and Next use.
    private var caseSwitch: some View {
        HStack(spacing: gap) {
            ForEach(LetterCaseMode.allCases) { mode in
                caseButton(mode)
            }
        }
    }

    private func caseButton(_ mode: LetterCaseMode) -> some View {
        let isOn = caseMode == mode
        return Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            onSelectCase(mode)
        } label: {
            GuideLetterLabel(
                text: mode.switchTitle,
                size: 26,
                color: isOn ? OokoTheme.foam : OokoTheme.reefInk
            )
                .frame(maxWidth: .infinity)
                .frame(height: compact ? 50 : 56)
                .background {
                    gridTile(
                        fill: isOn ? OokoTheme.ookoPurple : OokoTheme.foam,
                        depth: isOn ? OokoTheme.deepPurple : OokoTheme.foamDeep
                    )
                }
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel(mode.accessibilityLabel)
        .accessibilityAddTraits(isOn ? [.isSelected, .isButton] : .isButton)
    }

    private func gridTile(fill: Color, depth: Color) -> some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(fill)
            .shadow(color: depth.opacity(0.9), radius: 0, y: 3)
    }
}

/// Picker and case-switch letters, drawn the same way as the pad guide (single-story a).
private struct GuideLetterLabel: View {
    let text: String
    let size: CGFloat
    let color: Color

    var body: some View {
        Canvas { context, canvasSize in
            context.withCGContext { cg in
                let font = LetterGuideFont.uiFont(size: size)
                let width = GuideDrawing.typographicWidth(text, font: font)
                let lineHeight = font.ascender - font.descender
                let baseline = (canvasSize.height - lineHeight) / 2 + font.ascender
                cg.saveGState()
                cg.setFillColor(UIColor(color).cgColor)
                cg.textMatrix = .identity
                cg.translateBy(x: (canvasSize.width - width) / 2, y: baseline)
                cg.scaleBy(x: 1, y: -1)
                GuideDrawing.draw(text, font: font, in: cg)
                cg.restoreGState()
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Guide

/// Guide letter(s) plus optional handwriting lines, laid out by
/// `LetterGuideLayout` so they match what `LetterJudge` checks against.
private struct LetterGuideView: View {
    let letter: Character
    let mode: LetterCaseMode
    let showLetter: Bool
    let showLines: Bool
    let emphasis: Bool

    var body: some View {
        ZStack {
            if showLines {
                Canvas { context, size in
                    drawLines(in: &context, size: size)
                }
                .transition(.opacity)
            }

            if showLetter {
                Canvas { context, size in
                    let layout = LetterGuideLayout(letter: letter, mode: mode, size: size)
                    context.withCGContext { cg in
                        layout.drawGlyphs(in: cg, color: UIColor(OokoTheme.reefInk))
                    }
                }
                .opacity(emphasis ? 0.28 : 0.12)
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.25), value: emphasis)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showLines)
        .animation(.easeInOut(duration: 0.2), value: showLetter)
    }

    /// Just a faint baseline, so descenders (g, j, p, q, y) clearly drop below it.
    /// Intern's x-height still sits ~75% of the cap, so a dashed middle and top line
    /// read as off-centre; they're left out until the guide uses a school-proportioned font.
    private func drawLines(in context: inout GraphicsContext, size: CGSize) {
        let layout = LetterGuideLayout(letter: letter, mode: mode, size: size)
        let inset: CGFloat = 22
        // Sit the 2pt rule just under the letters instead of through their bottoms.
        let y = layout.baselineRuleY + 1.5
        let line = Path { path in
            path.move(to: CGPoint(x: inset, y: y))
            path.addLine(to: CGPoint(x: size.width - inset, y: y))
        }
        context.stroke(
            line,
            with: .color(OokoTheme.reefInk.opacity(0.16)),
            style: StrokeStyle(lineWidth: 2, lineCap: .round)
        )
    }
}

// MARK: - Visual feedback

enum LetterFeedback: Equatable {
    case success
    case tryAgain
    case drawFirst

    var accessibilityLabel: String {
        switch self {
        case .success: "You did it!"
        case .tryAgain: "Try again"
        case .drawFirst: "Draw first"
        }
    }
}

/// Big toy badge on the pad after a check — readable with the voice off.
private struct LetterFeedbackBadge: View {
    let kind: LetterFeedback
    @State private var sparkle = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let diameter: CGFloat = 132

    var body: some View {
        ZStack {
            if kind == .success {
                sparkles
            }

            SoftReefToyCircle(fill: fill, depth: depth, diameter: diameter, depthOffset: 7)

            Image(systemName: symbol)
                .font(.system(size: 60, weight: .heavy))
                .foregroundStyle(foreground)
                .offset(y: -2)
        }
        .onAppear {
            guard !reduceMotion else {
                sparkle = true
                return
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.5).delay(0.08)) {
                sparkle = true
            }
        }
        .accessibilityHidden(true)
    }

    private var sparkles: some View {
        let spots: [(CGFloat, CGFloat, CGFloat)] = [
            (-92, -58, 30), (88, -70, 24), (100, 40, 28), (-96, 52, 22), (0, -100, 26),
        ]
        return ZStack {
            ForEach(Array(spots.enumerated()), id: \.offset) { _, spot in
                Image(systemName: "star.fill")
                    .font(.system(size: spot.2, weight: .bold))
                    .foregroundStyle(OokoTheme.sun)
                    .shadow(color: OokoTheme.sunDeep.opacity(0.8), radius: 0, y: 2)
                    .offset(x: sparkle ? spot.0 : 0, y: sparkle ? spot.1 : 0)
                    .scaleEffect(sparkle ? 1 : 0.2)
                    .opacity(sparkle ? 1 : 0)
            }
        }
    }

    private var symbol: String {
        switch kind {
        case .success: "checkmark"
        case .tryAgain: "arrow.counterclockwise"
        case .drawFirst: "hand.draw.fill"
        }
    }

    private var fill: Color {
        switch kind {
        case .success: OokoTheme.kelp
        case .tryAgain: OokoTheme.sun
        case .drawFirst: OokoTheme.aqua
        }
    }

    private var depth: Color {
        switch kind {
        case .success: OokoTheme.kelpDeep
        case .tryAgain: OokoTheme.sunDeep
        case .drawFirst: OokoTheme.aquaDeep
        }
    }

    private var foreground: Color {
        kind == .tryAgain ? OokoTheme.reefInk : .white
    }
}

/// Gentle side-to-side "nope" wiggle for Try again.
private struct PadShake: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 9 * sin(animatableData * .pi * 4), y: 0))
    }
}

#Preview {
    NavigationStack {
        LettersView()
    }
}
