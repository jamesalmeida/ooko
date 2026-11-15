import SwiftUI
import UIKit

/// Kid chrome for Talk — single hold-to-talk control.
struct TalkChrome: View {
    @Bindable var session: TalkSessionController
    let onClose: () -> Void
    @State private var isHolding = false
    @Environment(\.kidControls) private var kid

    /// The hold-to-talk button: 96pt on a phone, bigger on big screens.
    private var holdSize: CGFloat { max(96, (kid.primary * 1.2).rounded()) }
    /// Captions grow with the button so they stay readable from a propped-up iPad.
    private var captionSize: CGFloat { holdSize > 120 ? 24 : 18 }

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

            #if DEBUG
            // Developer shortcut for the Simulator (no microphone). Never in release builds.
            if session.canDemo {
                Button("Wave hello") {
                    session.sendDemoHello()
                }
                .ookoFont(17, weight: .bold, relativeTo: .body)
                .foregroundStyle(OokoTheme.foam.opacity(0.9))
                .padding(.bottom, 10)
                .disabled(session.phase == .thinking || session.phase == .preparing || isHolding)
                .accessibilityHint("Sends a hello without using the microphone")
            }
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var captionBlock: some View {
        VStack(spacing: 12) {
            // Something a parent has to fix: one calm picture and two short
            // lines, never the technical reason (that goes to Settings).
            if session.problem != nil {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(OokoTheme.foam)
                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                    .accessibilityHidden(true)
            }

            Text(session.statusMessage)
                .ookoFont(captionSize, weight: .bold, relativeTo: .body)
                .foregroundStyle(OokoTheme.foam)
                .multilineTextAlignment(.center)
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)

            if session.problem != nil {
                Text(TalkDiagnostics.kidHint)
                    .ookoFont(captionSize, weight: .semibold, relativeTo: .body)
                    .foregroundStyle(OokoTheme.foam.opacity(0.85))
            }

            #if DEBUG
            if let problem = session.problem {
                Text(problem)
                    .font(.caption.monospaced())
                    .foregroundStyle(OokoTheme.foam.opacity(0.7))
                    .multilineTextAlignment(.center)
            }
            #endif

            if !session.heardText.isEmpty {
                Text(session.heardText)
                    .ookoFont(captionSize, weight: .semibold, relativeTo: .body)
                    .foregroundStyle(OokoTheme.foam.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !session.replyText.isEmpty {
                TalkSpokenCaption(
                    text: session.replyText,
                    spokenProgress: session.spokenProgress,
                    revealAll: session.phase != .speaking && session.spokenProgress >= 1
                )
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: holdSize > 120 ? 560 : 360)
        .frame(minHeight: 120, alignment: .top)
        .animation(.easeOut(duration: 0.2), value: session.statusMessage)
        .animation(.easeOut(duration: 0.2), value: session.problem)
        .animation(.easeOut(duration: 0.2), value: session.heardText)
        .animation(.easeOut(duration: 0.15), value: session.replyText)
        .animation(.easeOut(duration: 0.1), value: session.spokenProgress)
    }

    private var holdToTalkButton: some View {
        let holding = isHolding || session.isHolding
        let busy = session.phase == .thinking
        let accent = session.selectedModel.engine == .live ? OokoTheme.ookoPurple : OokoTheme.coral
        let accentDeep = session.selectedModel.engine == .live ? OokoTheme.deepPurple : OokoTheme.coralDeep

        return ZStack {
            SoftReefToyCircle(
                fill: holding ? accent : OokoTheme.foam,
                depth: holding ? accentDeep : OokoTheme.foamDeep,
                diameter: holdSize
            )
            .scaleEffect(holding ? 1.08 : 1)

            Image(systemName: busy ? "ellipsis" : "hand.raised.fill")
                .font(.system(size: 34 * holdSize / 96, weight: .bold, design: .rounded))
                .foregroundStyle(holding ? OokoTheme.foam : accent)
                .offset(y: -1)
        }
        .frame(width: holdSize + 8, height: holdSize + 8 + OokoTheme.toyDepth)
        .contentShape(Circle())
        .opacity(busy ? 0.45 : 1)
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
        .accessibilityHint("Hold down, speak, then let go")
        .accessibilityAddTraits(.isButton)
        .disabled(busy)
        .animation(.spring(response: 0.35, dampingFraction: 0.78), value: holding)
    }
}
