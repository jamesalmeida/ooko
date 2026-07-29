import PencilKit
import SwiftUI

/// Letters — draw A–Z with Soft Reef crayon tools; Ooko coaches with voice + guide.
struct LettersView: View {
    @Environment(\.dismiss) private var dismiss

    @StateObject private var canvas: PencilCanvasController = {
        let c = PencilCanvasController()
        c.persistsDrawDraft = false
        return c
    }()

    @State private var letter: Character = "A"
    /// Ghost letter on the pad — kid can hide it to draw from memory.
    @State private var guideVisible = true
    @State private var guideEmphasis = false
    @State private var coachLine = LetterCoachLines.introduce("A")
    @State private var speaker = TalkReplySpeaker()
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
                    lettersChrome(in: geo.size)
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
                        speak(LetterCoachLines.introduce(letter))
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
                    .font(.system(size: min(pad.width, pad.height) * 0.55, weight: .bold, design: .rounded))
                    .foregroundStyle(OokoTheme.reefInk.opacity(guideEmphasis ? 0.28 : 0.12))
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: guideEmphasis)
                    .animation(.easeInOut(duration: 0.2), value: letter)
            }

            PencilCanvasView(controller: canvas, isInteractionEnabled: !isBusy)
                .clipShape(RoundedRectangle(cornerRadius: pageCorner, style: .continuous))

            // Pad actions sit on the card so the kid’s drawing targets stay near the ink.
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

    @ViewBuilder
    private func lettersChrome(in size: CGSize) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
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

                Text(coachLine)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(OokoTheme.reefInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)

            HStack(spacing: 12) {
                chromeButton(
                    systemImage: "chevron.backward",
                    fill: OokoTheme.foam,
                    depth: OokoTheme.foamDeep,
                    foreground: OokoTheme.reefInk,
                    label: "Previous letter",
                    diameter: 48
                ) {
                    goTo(LetterRound.letter(before: letter), announce: true)
                }

                chromeButton(
                    systemImage: guideVisible ? "eye.fill" : "eye.slash.fill",
                    fill: guideVisible ? OokoTheme.ookoPurple : OokoTheme.foam,
                    depth: guideVisible ? OokoTheme.deepPurple : OokoTheme.foamDeep,
                    foreground: guideVisible ? .white : OokoTheme.reefInk,
                    label: guideVisible ? "Hide guide letter" : "Show guide letter",
                    diameter: 48
                ) {
                    toggleGuide()
                }

                Text(String(letter))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(OokoTheme.reefInk)
                    .frame(minWidth: 44)
                    .accessibilityLabel("Current letter \(String(letter))")

                chromeButton(
                    systemImage: "shuffle",
                    fill: OokoTheme.sun,
                    depth: OokoTheme.sunDeep,
                    foreground: OokoTheme.reefInk,
                    label: "Surprise letter",
                    diameter: 48
                ) {
                    goTo(LetterRound.randomLetter(excluding: letter), announce: true)
                }

                chromeButton(
                    systemImage: "chevron.forward",
                    fill: OokoTheme.foam,
                    depth: OokoTheme.foamDeep,
                    foreground: OokoTheme.reefInk,
                    label: "Next letter",
                    diameter: 48
                ) {
                    goTo(LetterRound.letter(after: letter), announce: true)
                }
            }
            .padding(.horizontal, 16)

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
        let landscape = size.width > size.height
        let picker = canvas.toolPickerInsets
        let chromeLeading: CGFloat = 16
        let chromeTop: CGFloat = landscape ? 118 : 132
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

    private func toggleGuide() {
        guard !isBusy else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        withAnimation(.easeInOut(duration: 0.2)) {
            guideVisible.toggle()
            guideEmphasis = false
        }
        if guideVisible {
            speak(LetterCoachLines.showGuide(letter))
            guideEmphasis = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                guideEmphasis = false
            }
        }
    }

    /// Briefly reveals the guide when coaching after a weak attempt.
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
            speak(LetterCoachLines.introduce(next))
        }
    }

    private func checkLetter(in size: CGSize) {
        guard !isBusy else { return }
        isBusy = true
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()

        let pad = padRect(in: size)
        // Ink only (no paper fill) so alpha maps cleanly for judging.
        let ink = canvas.exportImage(scale: 2) ?? canvas.exportImage(size: pad.size, scale: 2)
        let result = LetterJudge.evaluate(inkImage: ink, letter: letter)

        switch result {
        case .blank:
            coachLine = LetterCoachLines.blank(letter)
            flashGuide(for: 1.8)
            speak(coachLine) {
                isBusy = false
            }

        case .needsPractice:
            coachLine = LetterCoachLines.needsPractice(letter)
            flashGuide(for: 2.0)
            speak(coachLine) {
                isBusy = false
            }

        case .lookingGood:
            coachLine = LetterCoachLines.lookingGood(letter)
            withAnimation(.easeOut(duration: 0.15)) { celebrate = true }
            speak(coachLine) {
                withAnimation(.easeOut(duration: 0.2)) { celebrate = false }
                let next = LetterRound.letter(after: letter)
                letter = next
                canvas.clearUndoably()
                coachLine = LetterCoachLines.introduce(next)
                speak(coachLine) {
                    isBusy = false
                }
            }
        }
    }

    private func speak(_ line: String, onFinished: (() -> Void)? = nil) {
        coachLine = line
        speaker.speak(line, onFinished: onFinished)
    }
}

#Preview {
    NavigationStack {
        LettersView()
    }
}
