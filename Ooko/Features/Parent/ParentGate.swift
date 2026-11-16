import SwiftUI

/// Keeps parent-only screens (Settings, Trash) away from kids. Guided Access
/// can't help here: these screens are inside Ooko.
///
/// Every entry asks the challenge. The gate stays open only while the parent
/// is inside, and locks again when they leave or the app has been away a while.
@MainActor
final class ParentGate: ObservableObject {
    /// Away longer than this and the parent area locks (and closes) again.
    /// Short trips — allowing the microphone in system Settings — keep it open.
    static let backgroundGrace: TimeInterval = 60

    @Published private(set) var isUnlocked = false
    private var backgroundedAt: Date?

    func unlock() {
        isUnlocked = true
    }

    func lock() {
        isUnlocked = false
    }

    func appDidEnterBackground(at date: Date = .now) {
        backgroundedAt = date
    }

    func appDidBecomeActive(at date: Date = .now) {
        defer { backgroundedAt = nil }
        guard let backgroundedAt,
              date.timeIntervalSince(backgroundedAt) > Self.backgroundGrace
        else { return }
        lock()
    }
}

/// "Type these numbers: seven, three, nine" — easy for an adult, not for a
/// child who can't read yet. The pattern Apple describes for parental gates.
struct ParentGateChallenge: Equatable {
    static let length = 3
    private static let names = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
    ]

    let digits: [Int]

    init(digits: [Int]) {
        self.digits = digits
    }

    static func random() -> ParentGateChallenge {
        var generator = SystemRandomNumberGenerator()
        return random(using: &generator)
    }

    /// Three different digits, so the answer is never "one, one, one".
    static func random(using generator: inout some RandomNumberGenerator) -> ParentGateChallenge {
        ParentGateChallenge(digits: Array((0...9).shuffled(using: &generator).prefix(length)))
    }

    var words: String {
        digits.map { Self.names[$0] }.joined(separator: ", ")
    }

    func accepts(_ entered: [Int]) -> Bool {
        entered == digits
    }
}

/// The challenge sheet. Native iOS look (parent mode), with its own keypad so
/// it still works when Guided Access has the keyboard switched off.
struct ParentGateSheet: View {
    /// Called once, when the numbers are right, just before the sheet closes.
    let onPassed: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var challenge = ParentGateChallenge.random()
    @State private var entered: [Int] = []
    @State private var misses = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                VStack(spacing: 6) {
                    Text("For grown-ups")
                        .font(.title2.bold())
                    Text("Type these numbers")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }

                Text(challenge.words)
                    .font(.title.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .accessibilityLabel("Numbers to type: \(challenge.words)")

                enteredDots
                    .modifier(GateShake(animatableData: reduceMotion ? 0 : CGFloat(misses)))

                keypad
            }
            .padding(24)
            .frame(maxWidth: 360)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private var enteredDots: some View {
        HStack(spacing: 14) {
            ForEach(0..<ParentGateChallenge.length, id: \.self) { index in
                Circle()
                    .fill(index < entered.count ? Color.primary : Color.clear)
                    .overlay { Circle().stroke(Color.secondary, lineWidth: 1.5) }
                    .frame(width: 16, height: 16)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entered.count) of \(ParentGateChallenge.length) numbers typed")
    }

    private var keypad: some View {
        Grid(horizontalSpacing: 18, verticalSpacing: 14) {
            ForEach(0..<3, id: \.self) { row in
                GridRow {
                    ForEach(1...3, id: \.self) { column in
                        digitKey(row * 3 + column)
                    }
                }
            }
            GridRow {
                Color.clear.frame(width: 72, height: 72)
                digitKey(0)
                Button {
                    if !entered.isEmpty { entered.removeLast() }
                } label: {
                    Image(systemName: "delete.left")
                        .font(.title2)
                        .frame(width: 72, height: 72)
                }
                .buttonStyle(.plain)
                .disabled(entered.isEmpty)
                .accessibilityLabel("Delete")
            }
        }
    }

    private func digitKey(_ digit: Int) -> some View {
        Button {
            press(digit)
        } label: {
            Text("\(digit)")
                .font(.title.weight(.medium))
                .frame(width: 72, height: 72)
                .background(Color(.secondarySystemFill), in: Circle())
        }
        .buttonStyle(.plain)
    }

    private func press(_ digit: Int) {
        guard entered.count < ParentGateChallenge.length else { return }
        entered.append(digit)
        guard entered.count == ParentGateChallenge.length else { return }

        if challenge.accepts(entered) {
            onPassed()
            dismiss()
        } else {
            // New numbers each time, so tapping around never gets closer.
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            withAnimation(.linear(duration: 0.35)) { misses += 1 }
            entered = []
            challenge = .random()
        }
    }
}

private struct GateShake: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            CGAffineTransform(translationX: 8 * sin(animatableData * .pi * 4), y: 0)
        )
    }
}

private struct ParentGateModifier: ViewModifier {
    @EnvironmentObject private var gate: ParentGate
    @Binding var isPresented: Bool
    let onUnlock: () -> Void
    @State private var showingSheet = false
    @State private var passed = false

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { _, asking in
                guard asking else { return }
                if gate.isUnlocked {
                    isPresented = false
                    onUnlock()
                } else {
                    passed = false
                    showingSheet = true
                }
            }
            .sheet(isPresented: $showingSheet, onDismiss: {
                isPresented = false
                // Open the parent screen only once the sheet is gone.
                if passed { onUnlock() }
            }) {
                ParentGateSheet {
                    passed = true
                    gate.unlock()
                }
            }
    }
}

extension View {
    /// Asks the parent challenge when `isPresented` turns true, then runs
    /// `onUnlock`. Needs a `ParentGate` in the environment.
    func parentGate(isPresented: Binding<Bool>, onUnlock: @escaping () -> Void) -> some View {
        modifier(ParentGateModifier(isPresented: isPresented, onUnlock: onUnlock))
    }
}

/// The parents' gear on "Who's playing?". A tap does nothing but show a hint; holding it fills a ring
/// and then asks the parent challenge, so kids don't pop the sheet by accident.
struct ParentHoldButton: View {
    static let holdDuration: TimeInterval = 1.5

    let action: () -> Void

    @State private var isPressing = false
    @State private var showingHint = false
    @State private var hintTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 6) {
            if showingHint {
                Text("Hold for grown-ups")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(OokoTheme.reefInk.opacity(0.6))
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }

            ZStack {
                Circle()
                    .trim(from: 0, to: isPressing ? 1 : 0)
                    .stroke(
                        OokoTheme.reefInk.opacity(0.5),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 36, height: 36)
                    .animation(
                        isPressing ? .linear(duration: Self.holdDuration) : .easeOut(duration: 0.15),
                        value: isPressing
                    )

                Image(systemName: "gearshape.fill")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(OokoTheme.reefInk.opacity(0.38))
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: Self.holdDuration, maximumDistance: 30) {
                isPressing = false
                hideHint()
                action()
            } onPressingChanged: { pressing in
                isPressing = pressing
                if pressing { showHint() }
            }
        }
        .animation(.easeOut(duration: 0.2), value: showingHint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Settings, for grown-ups")
        .accessibilityHint("Asks a question only a grown-up can answer")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }

    private func showHint() {
        hintTask?.cancel()
        showingHint = true
        hintTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            showingHint = false
        }
    }

    private func hideHint() {
        hintTask?.cancel()
        showingHint = false
    }
}
