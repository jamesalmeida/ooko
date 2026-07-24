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

/// Talk: hold-to-talk (on-device) and toggle-mic (Gemini Live) for A/B testing.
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

    private(set) var phase: Phase = .idle
    private(set) var statusMessage = "Hold or tap a mic to talk"
    private(set) var heardText = ""
    private(set) var replyText = ""
    private(set) var modelReady = false
    private(set) var modelStatus = "Checking Apple Intelligence…"
    private(set) var speechReady = false
    private(set) var geminiReady = false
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
    private let liveSession = GeminiLiveSession()
    private let liveMic = GeminiLiveMicCapture()
    private let livePlayer = GeminiLivePCMPlayer()
    private var session: LanguageModelSession?
    private var workTask: Task<Void, Never>?
    private var prepareTask: Task<Void, Never>?
    private var pauseTask: Task<Void, Never>?
    private var heardSpeechInUtterance = false
    private var liveOutputBuffer = ""

    func prepare() {
        refreshModelAvailability()
        geminiReady = Secrets.hasGeminiAPIKey
        session = nil
        if modelReady {
            session = LanguageModelSession(instructions: KidProfile.makeTalkInstructions())
            session?.prewarm()
        }

        wireLiveCallbacks()
        statusMessage = idleStatusMessage()

        prepareTask?.cancel()
        prepareTask = Task {
            phase = .preparing
            statusMessage = "Getting ready…"
            do {
                capture.onLiveTextChange = { [weak self] text in
                    self?.handleTranscriptChange(text)
                }
                capture.onSpeechDetectedChange = { [weak self] speaking in
                    self?.handleSpeechDetected(speaking)
                }
                // Hold path: SpeechAnalyzer. Toggle path: Gemini Live mic (prepared lazily / here).
                async let speechPrep: Void = capture.prepare()
                if geminiReady {
                    async let livePrep: Void = liveMic.prepare()
                    try await speechPrep
                    try await livePrep
                    try livePlayer.prepare()
                } else {
                    try await speechPrep
                }
                guard !Task.isCancelled else { return }
                speechReady = true
                phase = .idle
                statusMessage = idleStatusMessage()
            } catch let failure as TalkSpeechCapture.Failure {
                speechReady = false
                phase = .idle
                statusMessage = Self.message(for: failure)
            } catch let failure as GeminiLiveMicCapture.Failure {
                // Hold can still work without Live mic.
                speechReady = capture.isPrepared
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
        livePlayer.teardown()
        liveMic.teardown()
        liveSession.disconnect()
        micArmed = false
        inputMode = .none
        heardSpeechInUtterance = false
        liveOutputBuffer = ""
        Task {
            await capture.teardown()
        }
        speechReady = false
        phase = .idle
        heardText = ""
        replyText = ""
        statusMessage = "Hold or tap a mic to talk"
    }

    // MARK: - Hold to talk (on-device)

    func beginHold() {
        // Don’t fight the toggle mic.
        if micArmed { turnMicOff() }
        guard phase == .idle || phase == .speaking || phase == .preparing else { return }

        speaker.stop()
        livePlayer.stop()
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
                statusMessage = speechReady ? idleStatusMessage() : "Getting ready…"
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

            await respondOnDevice(to: trimmed, resumeListeningIfArmed: false)
        }
    }

    // MARK: - Toggle mic (Gemini Live)

    /// Tap mic: on stays on until tapped off; Gemini VAD ends each utterance.
    func toggleMic() {
        if micArmed || inputMode == .toggle {
            turnMicOff()
        } else {
            turnMicOn()
        }
    }

    /// No-mic path — exercises reply path (useful on Simulator).
    func sendDemoHello() {
        guard phase == .idle || phase == .speaking || phase == .listening else { return }
        speaker.stop()
        livePlayer.stop()
        pauseTask?.cancel()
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
            if geminiReady {
                do {
                    try await ensureLiveConnected()
                    liveSession.sendText(heardText)
                    phase = .listening
                    statusMessage = wasArmed
                        ? "Listening… pause when you’re done"
                        : "Ooko is thinking…"
                    if !wasArmed {
                        // One-shot demo: keep connection briefly for the reply.
                        micArmed = false
                        inputMode = .none
                    }
                } catch {
                    phase = .idle
                    statusMessage = Self.message(forLive: error)
                }
            } else {
                await respondOnDevice(to: heardText, resumeListeningIfArmed: wasArmed)
            }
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

        guard geminiReady else {
            statusMessage = "Add GEMINI_API_KEY to .env.local, then run scripts/sync-secrets.sh."
            return
        }

        speaker.stop()
        livePlayer.stop()
        workTask?.cancel()
        pauseTask?.cancel()
        replyText = ""
        heardText = ""
        liveOutputBuffer = ""
        heardSpeechInUtterance = false
        inputMode = .toggle
        micArmed = true

        phase = .preparing
        statusMessage = "Connecting to Ooko…"
        workTask = Task {
            if let prepareTask {
                _ = await prepareTask.result
            }
            guard !Task.isCancelled, micArmed else { return }
            do {
                if !liveMic.isPrepared {
                    try await liveMic.prepare()
                }
                try livePlayer.prepare()
                try await ensureLiveConnected()
                try beginLiveListening()
            } catch let failure as GeminiLiveMicCapture.Failure {
                micArmed = false
                inputMode = .none
                phase = .idle
                statusMessage = Self.message(for: failure)
            } catch {
                micArmed = false
                inputMode = .none
                phase = .idle
                statusMessage = Self.message(forLive: error)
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
        livePlayer.stop()
        heardSpeechInUtterance = false
        liveOutputBuffer = ""

        liveMic.stopStreaming()
        liveSession.signalAudioStreamEnd()
        // Keep the Live socket warm for a quick re-arm; disconnect on Talk exit.
        Task {
            if capture.isListening {
                _ = await capture.stopListening()
            }
        }

        phase = .idle
        statusMessage = idleStatusMessage()
    }

    private func ensureLiveConnected() async throws {
        if liveSession.state == .ready { return }
        try await liveSession.connect(systemInstruction: KidProfile.makeTalkInstructions())
    }

    private func beginLiveListening() throws {
        guard micArmed, inputMode == .toggle else { return }
        liveMic.onPCMChunk = { [weak self] data in
            // Tap thread → hop to main for WS send bookkeeping.
            Task { @MainActor in
                self?.liveSession.sendAudioPCM(data)
            }
        }
        try liveMic.startStreaming()
        phase = .listening
        statusMessage = "Listening… pause when you’re done"
    }

    private func wireLiveCallbacks() {
        liveSession.onInputTranscript = { [weak self] text in
            guard let self, self.inputMode == .toggle else { return }
            self.heardText = text
            if self.phase == .listening || self.phase == .thinking {
                self.phase = .thinking
                self.statusMessage = "Ooko is thinking…"
            }
        }
        liveSession.onOutputTranscript = { [weak self] text in
            guard let self else { return }
            if self.liveOutputBuffer.isEmpty {
                self.liveOutputBuffer = text
            } else if text.count >= self.liveOutputBuffer.count, text.hasPrefix(self.liveOutputBuffer) {
                self.liveOutputBuffer = text
            } else {
                self.liveOutputBuffer += text
            }
            self.replyText = self.liveOutputBuffer
        }
        liveSession.onModelTurnStarted = { [weak self] in
            guard let self else { return }
            self.liveOutputBuffer = ""
            self.phase = .speaking
            self.statusMessage = self.micArmed
                ? "Ooko is talking… mic still on"
                : "Ooko is talking…"
        }
        liveSession.onAudioPCM = { [weak self] data in
            self?.livePlayer.enqueuePCM(data)
        }
        liveSession.onInterrupted = { [weak self] in
            guard let self else { return }
            self.livePlayer.stop()
            self.liveOutputBuffer = ""
            if self.micArmed {
                self.phase = .listening
                self.statusMessage = "Listening… pause when you’re done"
            }
        }
        liveSession.onTurnComplete = { [weak self] in
            guard let self else { return }
            // Prefer waiting until audio drains when still playing.
            if self.livePlayer.isBusy {
                self.livePlayer.onPlaybackIdle = { [weak self] in
                    self?.finishLiveModelTurn()
                }
            } else {
                self.finishLiveModelTurn()
            }
        }
        liveSession.onError = { [weak self] message in
            guard let self else { return }
            if self.micArmed {
                self.statusMessage = message
                self.phase = .listening
            } else {
                self.phase = .idle
                self.statusMessage = message
            }
        }
        livePlayer.onPlaybackIdle = { [weak self] in
            self?.finishLiveModelTurn()
        }
    }

    private func finishLiveModelTurn() {
        livePlayer.onPlaybackIdle = { [weak self] in
            self?.finishLiveModelTurn()
        }
        guard phase == .speaking || phase == .thinking else { return }
        if micArmed, inputMode == .toggle {
            phase = .listening
            statusMessage = "Listening… pause when you’re done"
        } else {
            phase = .idle
            inputMode = .none
            statusMessage = idleStatusMessage()
        }
    }

    // MARK: - On-device pause commit (unused for Gemini toggle; kept for hold)

    private func handleSpeechDetected(_ speaking: Bool) {
        guard inputMode == .hold else { return }
        if speaking {
            heardSpeechInUtterance = true
        }
    }

    private func handleTranscriptChange(_ text: String) {
        guard phase == .listening, inputMode == .hold else { return }
        heardText = text
    }

    private func respondOnDevice(to transcript: String, resumeListeningIfArmed: Bool) async {
        refreshModelAvailability()
        guard modelReady else {
            if resumeListeningIfArmed, micArmed {
                statusMessage = modelStatus
                // Toggle no longer uses on-device; leave idle messaging.
                phase = .idle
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
                phase = .idle
                statusMessage = "Ooko is quiet. Try again."
                return
            }

            replyText = reply
            phase = .speaking
            statusMessage = "Ooko is talking…"
            speaker.speak(reply) { [weak self] in
                guard let self else { return }
                guard self.phase == .speaking else { return }
                self.phase = .idle
                self.inputMode = .none
                self.statusMessage = self.idleStatusMessage()
            }
        } catch {
            phase = .idle
            inputMode = .none
            statusMessage = Self.message(forGeneration: error)
        }
    }

    private func idleStatusMessage() -> String {
        if geminiReady && modelReady {
            "Hold = on-device · Toggle = Gemini Live"
        } else if geminiReady {
            "Tap the purple mic to talk with Ooko"
        } else if modelReady {
            "Hold to talk (on-device) · Toggle needs GEMINI_API_KEY"
        } else {
            modelStatus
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

    private static func message(for failure: GeminiLiveMicCapture.Failure) -> String {
        switch failure {
        case .permissionDenied:
            "A parent can allow the Microphone in Settings."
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

    private static func message(forLive error: Error) -> String {
        if let failure = error as? GeminiLiveSession.Failure {
            return failure.message
        }
        return "Ooko couldn’t connect. Check internet and try again."
    }
}
