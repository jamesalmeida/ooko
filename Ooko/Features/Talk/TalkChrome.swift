import SwiftUI
import UIKit

/// Kid chrome for the Talk water scene — exit, captions, hold-to-talk mic.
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

            holdToTalkButton
                .padding(.bottom, 28)

            // Lets Simulator / no-mic testing exercise model + voice.
            if session.modelReady {
                Button("Wave hello") {
                    session.sendDemoHello()
                }
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(OokoTheme.foam.opacity(0.9))
                .padding(.bottom, 10)
                .disabled(session.phase == .thinking || session.phase == .listening)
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

    private var holdToTalkButton: some View {
        let listening = session.phase == .listening || isHolding
        let busy = session.phase == .thinking

        return ZStack {
            SoftReefToyCircle(
                fill: listening ? OokoTheme.ookoPurple : OokoTheme.foam,
                depth: listening ? OokoTheme.deepPurple : OokoTheme.foamDeep,
                diameter: 92
            )
            .scaleEffect(listening ? 1.08 : 1)

            Image(systemName: busy ? "ellipsis" : "mic.fill")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(listening ? OokoTheme.foam : OokoTheme.ookoPurple)
                .offset(y: -1)
        }
        .frame(width: 100, height: 100 + OokoTheme.toyDepth)
        .contentShape(Circle())
        .opacity(busy ? 0.55 : 1)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !busy else { return }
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
        .accessibilityHint("Hold down, speak to Ooko, then let go")
        .accessibilityAddTraits(.isButton)
        .disabled(busy)
        .animation(.spring(response: 0.35, dampingFraction: 0.78), value: listening)
    }
}
