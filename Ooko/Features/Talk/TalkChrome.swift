import SwiftUI
import UIKit

/// Kid chrome for Talk — side-by-side hold-to-talk and toggle-mic for A/B testing.
struct TalkChrome: View {
    @Bindable var session: TalkSessionController
    let onClose: () -> Void
    @State private var isHolding = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TalkExitButton(action: onClose)
                Spacer()
            }
            .padding(.horizontal, OokoTheme.screenMargin)
            .padding(.top, 8)

            Spacer(minLength: 0)

            captionBlock
                .padding(.horizontal, OokoTheme.screenMargin + 8)
                .padding(.bottom, 20)

            HStack(spacing: 28) {
                labeledControl(title: "Hold") {
                    holdToTalkButton
                }
                labeledControl(title: "Toggle") {
                    micToggleButton
                }
            }
            .padding(.bottom, 28)

            if session.geminiReady || session.modelReady {
                Button("Wave hello") {
                    session.sendDemoHello()
                }
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(OokoTheme.foam.opacity(0.9))
                .padding(.bottom, 10)
                .disabled(session.phase == .thinking || session.phase == .preparing)
                .accessibilityHint("Sends a hello without using the microphone")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var captionBlock: some View {
        VStack(spacing: 10) {
            Text(session.statusMessage)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(OokoTheme.foam)
                .multilineTextAlignment(.center)
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)

            if !session.heardText.isEmpty {
                Text(session.heardText)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(OokoTheme.foam.opacity(0.92))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }

            if !session.replyText.isEmpty {
                Text(session.replyText)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(OokoTheme.foam)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
            }
        }
        .frame(maxWidth: 360)
        .frame(minHeight: 96)
        .animation(.easeOut(duration: 0.2), value: session.statusMessage)
        .animation(.easeOut(duration: 0.2), value: session.heardText)
        .animation(.easeOut(duration: 0.2), value: session.replyText)
    }

    private func labeledControl<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 8) {
            content()
            Text(title)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(OokoTheme.foam.opacity(0.85))
        }
    }

    private var holdToTalkButton: some View {
        let holding = isHolding || session.inputMode == .hold
        let busy = session.phase == .thinking
        let toggleArmed = session.micArmed

        return ZStack {
            SoftReefToyCircle(
                fill: holding ? OokoTheme.coral : OokoTheme.foam,
                depth: holding ? OokoTheme.coralDeep : OokoTheme.foamDeep,
                diameter: 84
            )
            .scaleEffect(holding ? 1.08 : 1)

            Image(systemName: busy ? "ellipsis" : "hand.raised.fill")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(holding ? OokoTheme.foam : OokoTheme.coral)
                .offset(y: -1)
        }
        .frame(width: 92, height: 92 + OokoTheme.toyDepth)
        .contentShape(Circle())
        .opacity((busy || toggleArmed) ? 0.45 : 1)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !busy, !toggleArmed else { return }
                    if !isHolding {
                        isHolding = true
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                        session.beginHold()
                    }
                }
                .onEnded { _ in
                    guard isHolding else { return }
                    isHolding = false
                    session.endHold()
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hold to talk")
        .accessibilityHint("Hold down, speak, then let go")
        .accessibilityAddTraits(.isButton)
        .disabled(busy || toggleArmed)
        .animation(.spring(response: 0.35, dampingFraction: 0.78), value: holding)
    }

    private var micToggleButton: some View {
        let armed = session.micArmed
        let busy = session.phase == .thinking
        let holding = session.inputMode == .hold || isHolding
        let notReady = session.phase == .preparing && !session.speechReady

        return Button {
            guard !holding else { return }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            session.toggleMic()
        } label: {
            ZStack {
                SoftReefToyCircle(
                    fill: armed ? OokoTheme.ookoPurple : OokoTheme.foam,
                    depth: armed ? OokoTheme.deepPurple : OokoTheme.foamDeep,
                    diameter: 84
                )
                .scaleEffect(armed && session.phase == .listening ? 1.08 : 1)

                Image(systemName: (busy || notReady) ? "ellipsis" : "mic.fill")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(armed ? OokoTheme.foam : OokoTheme.ookoPurple)
                    .offset(y: -1)
            }
            .frame(width: 92, height: 92 + OokoTheme.toyDepth)
        }
        .buttonStyle(.plain)
        .opacity((busy || holding) ? 0.45 : 1)
        .accessibilityLabel(armed ? "Turn microphone off" : "Turn microphone on")
        .accessibilityHint("Tap once to talk. Pause when finished. Tap again to stop.")
        .disabled(busy || holding)
        .animation(.spring(response: 0.35, dampingFraction: 0.78), value: armed)
    }
}
