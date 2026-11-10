import AVFoundation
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

    /// Auto-injected name/age lines (not part of the editable style prompt).
    static func makeProfileLines(name: String = name, age: Int = age) -> String {
        let nameLine = name.isEmpty
            ? "The child's name is not set yet — call them friend only if you need a warm address."
            : """
            The child's name is \(name).
            Use their name only in your first reply of this conversation (a short hello).
            After that, do not start replies with their name — just answer naturally without naming them every time.
            """
        let resolvedAge = ageRange.contains(age) ? age : defaultAge
        let ageLine = "They are \(resolvedAge) years old. \(ageGuidance(for: resolvedAge))"
        return """
        \(nameLine)
        \(ageLine)
        """
    }

    static func makeTalkInstructions() -> String {
        TalkPromptSettings.makeTalkInstructions()
    }
}

/// Talk hold-to-talk — routes to Apple Intelligence or a cloud voice model
/// (Gemini Live, OpenAI Realtime, Grok Voice) per Settings.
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
    private(set) var statusMessage = "Hold to talk"
    private(set) var heardText = ""
    private(set) var replyText = ""
    /// 0…1 karaoke progress through `replyText` while Ooko is speaking.
    private(set) var spokenProgress: Double = 0
    private(set) var modelReady = false
    private(set) var modelStatus = "Checking Apple Intelligence…"
    private(set) var speechReady = false
    /// The selected cloud voice model has its API key.
    private(set) var liveReady = false
    private(set) var selectedModel: TalkModelSettings.Model = TalkModelSettings.selected
    /// True while the hold gesture is active.
    private(set) var isHolding = false

    private let capture = TalkSpeechCapture()
    private let speaker = TalkReplySpeaker()
    private var liveSession: any TalkLiveSession = GeminiLiveSession()
    private var liveSessionProvider: TalkModelSettings.LiveProvider = .gemini
    private let liveMic = GeminiLiveMicCapture()
    private let livePlayer = GeminiLivePCMPlayer()
    private var session: LanguageModelSession?
    private var workTask: Task<Void, Never>?
    private var prepareTask: Task<Void, Never>?
    private var liveOutputBuffer = ""
    private var routeObserver: NSObjectProtocol?

    var canDemo: Bool {
        switch selectedModel.engine {
        case .appleIntelligence: modelReady
        case .live: liveReady
        }
    }

    func prepare() {
        selectedModel = TalkModelSettings.selected
        refreshModelAvailability()
        liveReady = selectedModel.liveProvider?.hasAPIKey ?? false
        liveSession.disconnect()
        useLiveSession(for: selectedModel)
        session = nil
        if selectedModel.engine == .appleIntelligence, modelReady {
            session = LanguageModelSession(instructions: KidProfile.makeTalkInstructions())
            session?.prewarm()
        }

        wireLiveCallbacks()
        startRouteObserving()
        statusMessage = idleStatusMessage()

        prepareTask?.cancel()
        prepareTask = Task {
            phase = .preparing
            statusMessage = "Getting ready…"
            do {
                try TalkAudioSession.activateForTalk()
                wireCaptureTranscript()

                switch selectedModel.engine {
                case .appleIntelligence:
                    try await capture.prepare()
                    speechReady = true
                case .live:
                    guard liveReady else {
                        speechReady = false
                        phase = .idle
                        statusMessage = missingKeyMessage()
                        return
                    }
                    try await liveMic.prepare()
                    try livePlayer.prepare()
                    speechReady = true
                }

                guard !Task.isCancelled else { return }
                phase = .idle
                statusMessage = idleStatusMessage()
            } catch let failure as TalkSpeechCapture.Failure {
                speechReady = false
                phase = .idle
                statusMessage = Self.message(for: failure)
            } catch let failure as GeminiLiveMicCapture.Failure {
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
        stopRouteObserving()
        speaker.stop()
        livePlayer.teardown()
        liveMic.teardown()
        liveSession.disconnect()
        isHolding = false
        liveOutputBuffer = ""
        spokenProgress = 0
        Task {
            await capture.teardown()
        }
        speechReady = false
        phase = .idle
        heardText = ""
        replyText = ""
        statusMessage = "Hold to talk"
    }

    private func startRouteObserving() {
        stopRouteObserving()
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                try? TalkAudioSession.preferExternalOutputOrSpeaker()
                self?.statusMessage = self?.idleStatusMessage() ?? "Hold to talk"
            }
        }
    }

    private func stopRouteObserving() {
        if let routeObserver {
            NotificationCenter.default.removeObserver(routeObserver)
            self.routeObserver = nil
        }
    }

    // MARK: - Hold to talk

    func beginHold() {
        guard phase == .idle || phase == .speaking || phase == .preparing else { return }

        speaker.stop()
        livePlayer.stop()
        workTask?.cancel()
        replyText = ""
        heardText = ""
        liveOutputBuffer = ""
        spokenProgress = 0
        isHolding = true
        selectedModel = TalkModelSettings.selected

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
            guard !Task.isCancelled, isHolding else { return }
            do {
                switch selectedModel.engine {
                case .appleIntelligence:
                    if !capture.isPrepared {
                        try await capture.prepare()
                    }
                    speechReady = true
                case .live:
                    guard liveReady else {
                        isHolding = false
                        phase = .idle
                        statusMessage = missingKeyMessage()
                        return
                    }
                    if !liveMic.isPrepared {
                        try await liveMic.prepare()
                    }
                    try livePlayer.prepare()
                    speechReady = true
                }
                startHoldListening()
            } catch let failure as TalkSpeechCapture.Failure {
                isHolding = false
                phase = .idle
                statusMessage = Self.message(for: failure)
            } catch let failure as GeminiLiveMicCapture.Failure {
                isHolding = false
                phase = .idle
                statusMessage = Self.message(for: failure)
            } catch {
                isHolding = false
                phase = .idle
                statusMessage = "Ooko couldn’t hear just now. Try again."
            }
        }
    }

    func endHold() {
        guard isHolding else { return }
        isHolding = false

        guard phase == .listening else {
            if phase == .preparing {
                workTask?.cancel()
                workTask = nil
                phase = .idle
                statusMessage = speechReady ? idleStatusMessage() : "Getting ready…"
            }
            return
        }

        phase = .thinking
        statusMessage = "Ooko is thinking…"

        switch selectedModel.engine {
        case .appleIntelligence:
            endHoldApple()
        case .live:
            endHoldLive()
        }
    }

    /// No-mic path — exercises reply path (useful on Simulator).
    func sendDemoHello() {
        guard phase == .idle || phase == .speaking else { return }
        selectedModel = TalkModelSettings.selected
        speaker.stop()
        livePlayer.stop()
        liveMic.stopStreaming()
        let name = KidProfile.name
        heardText = name.isEmpty ? "Hi Ooko!" : "Hi Ooko, it's \(name)!"
        replyText = ""
        liveOutputBuffer = ""
        spokenProgress = 0
        phase = .thinking
        statusMessage = "Ooko is thinking…"
        workTask?.cancel()
        workTask = Task {
            if capture.isListening {
                _ = await capture.stopListening()
            }
            switch selectedModel.engine {
            case .appleIntelligence:
                await respondOnDevice(to: heardText)
            case .live:
                do {
                    try await ensureLiveConnected()
                    liveSession.sendText(heardText)
                } catch {
                    phase = .idle
                    statusMessage = Self.message(forLive: error)
                }
            }
        }
    }

    // MARK: - Hold helpers

    private func startHoldListening() {
        guard isHolding else { return }
        switch selectedModel.engine {
        case .appleIntelligence:
            do {
                try capture.startListening()
                phase = .listening
                statusMessage = "Listening… keep holding"
            } catch let failure as TalkSpeechCapture.Failure {
                isHolding = false
                phase = .idle
                statusMessage = Self.message(for: failure)
            } catch {
                isHolding = false
                phase = .idle
                statusMessage = "Ooko couldn’t hear just now. Try again."
            }
        case .live:
            workTask = Task {
                do {
                    try await ensureLiveConnected()
                    guard !Task.isCancelled, isHolding else { return }
                    wireLivePCM()
                    try liveMic.startStreaming()
                    phase = .listening
                    statusMessage = "Listening… keep holding"
                } catch let failure as GeminiLiveMicCapture.Failure {
                    isHolding = false
                    phase = .idle
                    statusMessage = Self.message(for: failure)
                } catch {
                    isHolding = false
                    phase = .idle
                    statusMessage = Self.message(forLive: error)
                }
            }
        }
    }

    private func endHoldApple() {
        heardText = capture.liveText
        workTask = Task {
            let transcript = await capture.stopListening()
            heardText = transcript
            guard !Task.isCancelled else { return }

            let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                phase = .idle
                statusMessage = "Hold longer and say something to Ooko"
                return
            }

            await respondOnDevice(to: trimmed)
        }
    }

    private func endHoldLive() {
        // Mic off first so Ooko can’t hear his own reply.
        liveMic.stopStreaming()
        liveMic.onPCMChunk = nil
        liveSession.signalAudioStreamEnd()
        // If we already have a transcript, show it; otherwise wait for Live input transcription.
        if heardText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            statusMessage = "Ooko is thinking…"
        }
    }

    private func ensureLiveConnected() async throws {
        useLiveSession(for: selectedModel)
        let model = selectedModel.liveModelID ?? GeminiLiveSession.defaultModel
        if liveSession.state == .ready, liveSession.connectedModel == model { return }
        try await liveSession.connect(systemInstruction: KidProfile.makeTalkInstructions(), model: model)
    }

    /// Swap in the client for `model`'s provider (Gemini, or the OpenAI-style
    /// Realtime protocol for OpenAI and xAI) and wire it up.
    private func useLiveSession(for model: TalkModelSettings.Model) {
        guard let provider = model.liveProvider, provider != liveSessionProvider else { return }
        liveSession.disconnect()
        switch provider {
        case .gemini: liveSession = GeminiLiveSession()
        case .openAI: liveSession = RealtimeVoiceSession(provider: .openAI)
        case .xAI: liveSession = RealtimeVoiceSession(provider: .xAI)
        }
        liveSessionProvider = provider
        wireLiveCallbacks()
    }

    private func missingKeyMessage() -> String {
        let key = selectedModel.liveProvider?.keyName ?? "GEMINI_API_KEY"
        return "Add \(key) to .env.local, then rebuild."
    }

    /// Stored on the capture. Kept out of the prepare `Task` so a weak self
    /// here is not nested inside that task’s strong self capture.
    private func wireCaptureTranscript() {
        capture.onLiveTextChange = { [weak self] text in
            self?.handleTranscriptChange(text)
        }
    }

    /// Stored on the mic. Same reason as `wireCaptureTranscript`: the hold
    /// `Task` already captures self strongly.
    private func wireLivePCM() {
        liveMic.onPCMChunk = { [weak self] data in
            Task { @MainActor in
                guard let self, self.isHolding, self.phase == .listening else { return }
                self.liveSession.sendAudioPCM(data)
            }
        }
    }

    private func wireLiveCallbacks() {
        liveSession.onInputTranscript = { [weak self] text in
            guard let self, self.selectedModel.engine == .live else { return }
            self.appendInputTranscript(text)
        }
        liveSession.onOutputTranscript = { [weak self] text in
            self?.appendOutputTranscript(text)
        }
        liveSession.onModelTurnStarted = { [weak self] in
            guard let self else { return }
            // Never stream mic while the model is talking.
            self.liveMic.stopStreaming()
            self.liveMic.onPCMChunk = nil
            self.isHolding = false
            // Keep accumulating reply text — do not clear mid-turn.
            if self.phase != .speaking {
                self.spokenProgress = 0
            }
            self.phase = .speaking
            self.statusMessage = "Ooko is talking…"
        }
        liveSession.onAudioPCM = { [weak self] data in
            guard let self else { return }
            self.liveMic.stopStreaming()
            self.livePlayer.enqueuePCM(data)
        }
        liveSession.onInterrupted = { [weak self] in
            guard let self else { return }
            self.livePlayer.stop()
            // Keep caption text so the kid can still read what was said.
            if self.phase == .speaking {
                self.spokenProgress = 1
                self.phase = .idle
                self.statusMessage = self.idleStatusMessage()
            }
        }
        liveSession.onTurnComplete = { [weak self] in
            guard let self else { return }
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
            self.liveMic.stopStreaming()
            self.isHolding = false
            self.phase = .idle
            self.statusMessage = message
        }
        livePlayer.onPlaybackProgress = { [weak self] progress in
            self?.spokenProgress = progress
        }
        livePlayer.onPlaybackIdle = { [weak self] in
            self?.finishLiveModelTurn()
        }
    }

    /// Merge live transcript chunks (cumulative snapshots or word deltas).
    private func appendOutputTranscript(_ text: String) {
        let piece = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !piece.isEmpty else { return }

        if liveOutputBuffer.isEmpty {
            liveOutputBuffer = piece
        } else if piece == liveOutputBuffer {
            return
        } else if piece.hasPrefix(liveOutputBuffer) {
            // Growing cumulative transcript.
            liveOutputBuffer = piece
        } else if liveOutputBuffer.hasPrefix(piece) {
            // Stale shorter snapshot.
            return
        } else if liveOutputBuffer.hasSuffix(piece) {
            return
        } else {
            // Word / phrase delta.
            let needsSpace = !(liveOutputBuffer.last?.isWhitespace ?? true)
                && !(piece.first?.isWhitespace ?? true)
            liveOutputBuffer += (needsSpace ? " " : "") + piece
        }
        replyText = liveOutputBuffer
    }

    private func appendInputTranscript(_ text: String) {
        let piece = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !piece.isEmpty else { return }
        if heardText.isEmpty || piece.hasPrefix(heardText) {
            heardText = piece
        } else if heardText.hasPrefix(piece) {
            return
        } else if !heardText.hasSuffix(piece) {
            let needsSpace = !(heardText.last?.isWhitespace ?? true)
                && !(piece.first?.isWhitespace ?? true)
            heardText += (needsSpace ? " " : "") + piece
        }
    }

    private func finishLiveModelTurn() {
        livePlayer.onPlaybackIdle = { [weak self] in
            self?.finishLiveModelTurn()
        }
        guard phase == .speaking || phase == .thinking else { return }
        spokenProgress = 1
        phase = .idle
        statusMessage = idleStatusMessage()
    }

    private func handleTranscriptChange(_ text: String) {
        guard phase == .listening, selectedModel.engine == .appleIntelligence else { return }
        heardText = text
    }

    private func respondOnDevice(to transcript: String) async {
        refreshModelAvailability()
        guard modelReady else {
            phase = .idle
            statusMessage = modelStatus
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
            spokenProgress = 0
            phase = .speaking
            statusMessage = "Ooko is talking…"
            let replyLength = max(1, (reply as NSString).length)
            speaker.onSpeakUpTo = { [weak self] end in
                guard let self else { return }
                self.spokenProgress = min(1, Double(end) / Double(replyLength))
            }
            speaker.speak(reply) { [weak self] in
                guard let self else { return }
                guard self.phase == .speaking else { return }
                self.spokenProgress = 1
                self.phase = .idle
                self.statusMessage = self.idleStatusMessage()
            }
        } catch {
            phase = .idle
            statusMessage = Self.message(forGeneration: error)
        }
    }

    private func idleStatusMessage() -> String {
        switch selectedModel.engine {
        case .appleIntelligence:
            if modelReady { return "Hold to talk" }
            return modelStatus
        case .live:
            if liveReady { return "Hold to talk" }
            return "\(selectedModel.liveProvider?.displayName ?? "Voice") isn’t configured"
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
        if let failure = error as? TalkLiveFailure {
            return failure.message
        }
        return "Ooko couldn’t connect. Check internet and try again."
    }
}
