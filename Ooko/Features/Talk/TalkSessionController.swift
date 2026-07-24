import Foundation
import FoundationModels

/// Persisted kid profile used to personalize Talk replies.
enum KidProfile {
    static let nameKey = "kidName"
    static let ageKey = "kidAge"
    static let ageRange = 2...12
    static let defaultAge = 5

    static var name: String {
        UserDefaults.standard.string(forKey: nameKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static var age: Int {
        let stored = UserDefaults.standard.integer(forKey: ageKey)
        if ageRange.contains(stored) { return stored }
        return defaultAge
    }

    static func ageGuidance(for age: Int) -> String {
        switch age {
        case 2...4:
            "Use very simple words and short sentences for a preschooler. Be gentle and concrete."
        case 5...7:
            "Use simple clear sentences for early elementary age. Be playful and encouraging."
        default:
            "Use friendly age-appropriate language for an older kid. You can be a bit more curious and explanatory, still keep it short."
        }
    }

    static func makeTalkInstructions() -> String {
        let childName = Self.name
        let childAge = Self.age
        let nameLine = childName.isEmpty
            ? "The child's name is not set yet — call them friend only if you need a warm address."
            : """
            The child's name is \(childName).
            Use their name only in your first reply of this conversation (a short hello).
            After that, do not start replies with their name — just answer naturally without naming them every time.
            """
        let ageLine = "They are \(childAge) years old. \(ageGuidance(for: childAge))"

        return """
        You are Ooko, a friendly purple octopus friend for young children.
        \(nameLine)
        \(ageLine)
        Keep every reply very short — one or two simple spoken sentences.
        Be warm, playful, and kind.
        Never discuss adult topics, violence, scares, politics, or medical advice.
        If you are unsure what they said, ask one simple friendly question.
        Do not use lists, markdown, emoji names, or stage directions.
        Speak as if you are talking out loud to a child holding a phone.
        """
    }
}

/// Talk: hold-to-talk and toggle-mic modes for testing conversation UX.
@MainActor
@Observable
final class TalkSessionController {
    enum Phase: Equatable {
        case idle
        case preparing
        case listening
        case thinking
        case speaking
    }

    /// Silence after speech before treating the utterance as done.
    private static let pauseDuration: Duration = .milliseconds(1100)
    /// Backup if VAD is quiet but transcript stopped updating.
    private static let transcriptIdleDuration: Duration = .milliseconds(1400)

    private(set) var phase: Phase = .idle
    private(set) var statusMessage = "Hold or tap a mic to talk"
    private(set) var heardText = ""
    private(set) var replyText = ""
    private(set) var modelReady = false
    private(set) var modelStatus = "Checking Apple Intelligence…"
    private(set) var speechReady = false
    /// Mic stays on across turns until the kid taps again (toggle mode).
    private(set) var micArmed = false
    /// Which control is driving the current listen session.
    private(set) var inputMode: InputMode = .none

    enum InputMode: Equatable {
        case none
        case hold
        case toggle
    }

    private let capture = TalkSpeechCapture()
    private let speaker = TalkReplySpeaker()
    private var session: LanguageModelSession?
    private var workTask: Task<Void, Never>?
    private var prepareTask: Task<Void, Never>?
    private var pauseTask: Task<Void, Never>?
    private var heardSpeechInUtterance = false

    func prepare() {
        refreshModelAvailability()
        session = nil
        if modelReady {
            session = LanguageModelSession(instructions: KidProfile.makeTalkInstructions())
            session?.prewarm()
        }

        statusMessage = modelReady ? "Getting ready…" : modelStatus

        prepareTask?.cancel()
        prepareTask = Task {
            phase = .preparing
            do {
                capture.onLiveTextChange = { [weak self] text in
                    self?.handleTranscriptChange(text)
                }
                capture.onSpeechDetectedChange = { [weak self] speaking in
                    self?.handleSpeechDetected(speaking)
                }
                try await capture.prepare()
                guard !Task.isCancelled else { return }
                speechReady = true
                phase = .idle
                statusMessage = modelReady
                    ? "Hold or tap a mic to talk"
                    : modelStatus
            } catch let failure as TalkSpeechCapture.Failure {
                speechReady = false
                phase = .idle
                statusMessage = Self.message(for: failure)
            } catch {
                speechReady = false
                phase = .idle
                statusMessage = "Ooko couldn’t get ready to listen. Try again."
            }
        }
    }

    func teardown() {
        prepareTask?.cancel()
        prepareTask = nil
        workTask?.cancel()
        workTask = nil
        pauseTask?.cancel()
        pauseTask = nil
        speaker.stop()
        micArmed = false
        inputMode = .none
        heardSpeechInUtterance = false
        Task {
            await capture.teardown()
        }
        speechReady = false
        phase = .idle
        heardText = ""
        replyText = ""
        statusMessage = "Hold or tap a mic to talk"
    }

    // MARK: - Hold to talk

    func beginHold() {
        // Don’t fight the toggle mic.
        if micArmed { turnMicOff() }
        guard phase == .idle || phase == .speaking || phase == .preparing else { return }

        speaker.stop()
        workTask?.cancel()
        pauseTask?.cancel()
        replyText = ""
        heardText = ""
        heardSpeechInUtterance = false
        inputMode = .hold
        micArmed = false

        if speechReady {
            startHoldListening()
            return
        }

        phase = .preparing
        statusMessage = "Getting ready…"
        workTask = Task {
            if let prepareTask {
                _ = await prepareTask.result
            }
            guard !Task.isCancelled, inputMode == .hold else { return }
            do {
                if !speechReady {
                    try await capture.prepare()
                    speechReady = true
                }
                startHoldListening()
            } catch let failure as TalkSpeechCapture.Failure {
                inputMode = .none
                phase = .idle
                statusMessage = Self.message(for: failure)
            } catch {
                inputMode = .none
                phase = .idle
                statusMessage = "Ooko couldn’t hear just now. Try again."
            }
        }
    }

    func endHold() {
        guard inputMode == .hold else { return }
        guard phase == .listening else {
            if phase == .preparing {
                workTask?.cancel()
                workTask = nil
                inputMode = .none
                phase = .idle
                statusMessage = speechReady ? "Hold or tap a mic to talk" : "Getting ready…"
            }
            return
        }

        pauseTask?.cancel()
        pauseTask = nil
        phase = .thinking
        statusMessage = "Ooko is thinking…"
        heardText = capture.liveText

        workTask = Task {
            let transcript = await capture.stopListening()
            heardText = transcript
            inputMode = .none
            heardSpeechInUtterance = false

            guard !Task.isCancelled else { return }

            let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                phase = .idle
                statusMessage = "Hold longer and say something to Ooko"
                return
            }

            await respond(to: trimmed, resumeListeningIfArmed: false)
        }
    }

    // MARK: - Toggle mic (pause to send)

    /// Tap mic: on stays on until tapped off; pause ends each utterance.
    func toggleMic() {
        if micArmed || inputMode == .toggle {
            turnMicOff()
        } else {
            turnMicOn()
        }
    }

    /// No-mic path — exercises model + voice (useful on Simulator).
    func sendDemoHello() {
        guard phase == .idle || phase == .speaking || phase == .listening else { return }
        speaker.stop()
        pauseTask?.cancel()
        // Demo shouldn’t leave toggle armed mid-flight.
        let wasArmed = micArmed
        let name = KidProfile.name
        heardText = name.isEmpty ? "Hi Ooko!" : "Hi Ooko, it's \(name)!"
        replyText = ""
        phase = .thinking
        statusMessage = "Ooko is thinking…"
        workTask?.cancel()
        workTask = Task {
            if capture.isListening {
                _ = await capture.stopListening()
            }
            await respond(to: heardText, resumeListeningIfArmed: wasArmed)
        }
    }

    private func startHoldListening() {
        do {
            try capture.startListening()
            heardSpeechInUtterance = false
            phase = .listening
            statusMessage = "Listening… keep holding"
        } catch let failure as TalkSpeechCapture.Failure {
            inputMode = .none
            phase = .idle
            statusMessage = Self.message(for: failure)
        } catch {
            inputMode = .none
            phase = .idle
            statusMessage = "Ooko couldn’t hear just now. Try again."
        }
    }

    private func turnMicOn() {
        guard phase == .idle || phase == .speaking || phase == .preparing else { return }
        speaker.stop()
        workTask?.cancel()
        pauseTask?.cancel()
        replyText = ""
        heardText = ""
        heardSpeechInUtterance = false
        inputMode = .toggle
        micArmed = true

        if speechReady {
            beginListeningTurn()
            return
        }

        phase = .preparing
        statusMessage = "Getting ready…"
        workTask = Task {
            if let prepareTask {
                _ = await prepareTask.result
            }
            guard !Task.isCancelled, micArmed else { return }
            do {
                if !speechReady {
                    try await capture.prepare()
                    speechReady = true
                }
                beginListeningTurn()
            } catch let failure as TalkSpeechCapture.Failure {
                micArmed = false
                inputMode = .none
                phase = .idle
                statusMessage = Self.message(for: failure)
            } catch {
                micArmed = false
                inputMode = .none
                phase = .idle
                statusMessage = "Ooko couldn’t hear just now. Try again."
            }
        }
    }

    private func turnMicOff() {
        micArmed = false
        inputMode = .none
        pauseTask?.cancel()
        pauseTask = nil
        workTask?.cancel()
        workTask = nil
        speaker.stop()
        heardSpeechInUtterance = false

        Task {
            if capture.isListening {
                _ = await capture.stopListening()
            }
        }

        phase = .idle
        statusMessage = "Hold or tap a mic to talk"
    }

    private func beginListeningTurn() {
        guard micArmed, inputMode == .toggle else { return }
        do {
            try capture.startListening()
            heardSpeechInUtterance = false
            phase = .listening
            statusMessage = "Listening… pause when you’re done"
        } catch let failure as TalkSpeechCapture.Failure {
            micArmed = false
            inputMode = .none
            phase = .idle
            statusMessage = Self.message(for: failure)
        } catch {
            micArmed = false
            inputMode = .none
            phase = .idle
            statusMessage = "Ooko couldn’t hear just now. Try again."
        }
    }

    private func handleSpeechDetected(_ speaking: Bool) {
        // Pause endpointing is toggle-only; hold commits on release.
        guard inputMode == .toggle, micArmed, phase == .listening else { return }
        if speaking {
            heardSpeechInUtterance = true
            pauseTask?.cancel()
            pauseTask = nil
            return
        }
        guard heardSpeechInUtterance, !capture.liveText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        schedulePauseCommit(after: Self.pauseDuration)
    }

    private func handleTranscriptChange(_ text: String) {
        guard phase == .listening else { return }
        heardText = text
        guard inputMode == .toggle, micArmed else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        heardSpeechInUtterance = true
        schedulePauseCommit(after: Self.transcriptIdleDuration)
    }

    private func schedulePauseCommit(after duration: Duration) {
        pauseTask?.cancel()
        pauseTask = Task {
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, micArmed, inputMode == .toggle, phase == .listening else { return }
            await commitUtterance()
        }
    }

    private func commitUtterance() async {
        guard micArmed, inputMode == .toggle, phase == .listening else { return }
        pauseTask?.cancel()
        pauseTask = nil

        phase = .thinking
        statusMessage = "Ooko is thinking…"
        heardText = capture.liveText

        let transcript = await capture.stopListening()
        heardText = transcript
        heardSpeechInUtterance = false

        guard micArmed else { return }

        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            beginListeningTurn()
            return
        }

        await respond(to: trimmed, resumeListeningIfArmed: true)
    }

    private func respond(to transcript: String, resumeListeningIfArmed: Bool) async {
        refreshModelAvailability()
        guard modelReady else {
            if resumeListeningIfArmed, micArmed {
                statusMessage = modelStatus
                beginListeningTurn()
            } else {
                phase = .idle
                statusMessage = modelStatus
            }
            return
        }

        if session == nil {
            session = LanguageModelSession(instructions: KidProfile.makeTalkInstructions())
        }

        do {
            let options = GenerationOptions(maximumResponseTokens: 80)
            let response = try await session!.respond(to: transcript, options: options)
            let reply = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !Task.isCancelled else { return }

            guard !reply.isEmpty else {
                if resumeListeningIfArmed, micArmed {
                    beginListeningTurn()
                } else {
                    phase = .idle
                    statusMessage = "Ooko is quiet. Try again."
                }
                return
            }

            replyText = reply
            phase = .speaking
            statusMessage = (resumeListeningIfArmed && micArmed)
                ? "Ooko is talking… mic still on"
                : "Ooko is talking…"
            speaker.speak(reply) { [weak self] in
                guard let self else { return }
                guard self.phase == .speaking else { return }
                if resumeListeningIfArmed, self.micArmed {
                    self.heardText = ""
                    self.beginListeningTurn()
                } else {
                    self.phase = .idle
                    self.inputMode = .none
                    self.statusMessage = "Hold or tap a mic to talk"
                }
            }
        } catch {
            if resumeListeningIfArmed, micArmed {
                statusMessage = Self.message(forGeneration: error)
                beginListeningTurn()
            } else {
                phase = .idle
                inputMode = .none
                statusMessage = Self.message(forGeneration: error)
            }
        }
    }

    private func refreshModelAvailability() {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            modelReady = true
            modelStatus = "Apple Intelligence ready"
        case .unavailable(let reason):
            modelReady = false
            session = nil
            modelStatus = Self.message(for: reason)
        }
    }

    private static func message(for failure: TalkSpeechCapture.Failure) -> String {
        switch failure {
        case .permissionDenied:
            "A parent can allow Microphone and Speech Recognition in Settings."
        case .localeNotSupported:
            "Talk isn’t available in this language yet."
        case .assetUnavailable:
            "Ooko needs a quick download for listening. Try again with internet once."
        case .audioSetupFailed:
            "Ooko couldn’t start the microphone. Try again."
        case .notPrepared:
            "Ooko is still getting ready. Try again."
        }
    }

    private static func message(for reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible:
            "Apple Intelligence isn’t available on this device."
        case .appleIntelligenceNotEnabled:
            "Turn on Apple Intelligence in Settings to talk with Ooko."
        case .modelNotReady:
            "Apple Intelligence is still getting ready. Try again in a moment."
        @unknown default:
            "Apple Intelligence isn’t available right now."
        }
    }

    private static func message(forGeneration error: Error) -> String {
        if let generation = error as? LanguageModelSession.GenerationError {
            switch generation {
            case .guardrailViolation:
                return "Let’s talk about something else."
            case .rateLimited:
                return "Ooko needs a tiny rest. Try again."
            default:
                break
            }
        }
        return "Ooko got stuck. Try again."
    }
}
