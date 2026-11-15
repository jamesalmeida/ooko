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
    /// Why Talk can't work right now, in words for a parent. While this is set
    /// kids see one calm state (`TalkDiagnostics.kidMessage`); the detail goes
    /// to Settings.
    private(set) var problem: String?

    /// Where transcripts are saved for parents. Home sets it when Talk opens.
    @ObservationIgnored var conversationStore: ConversationStore?
    @ObservationIgnored private var conversationID = UUID()
    /// The current turn is already in the conversation log.
    @ObservationIgnored private var turnLogged = false
    /// A note for parents to store with the current turn (Ooko couldn't answer, reply stopped).
    @ObservationIgnored private var pendingNote: String?
    /// The safety filter stopped this reply; ignore the rest of the model's turn.
    @ObservationIgnored private var replyBlocked = false
    /// Ooko says the "ask a grown-up" line once per visit, not on every try.
    @ObservationIgnored private var spokeProblem = false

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
        problem = nil
        spokeProblem = false
        conversationID = UUID()
        turnLogged = false
        pendingNote = nil
        replyBlocked = false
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
                // Checked before the audio session: a record-capable session
                // can make iOS show the microphone prompt, and Talk never prompts.
                if let blocker = standingProblem() {
                    speechReady = false
                    fail(blocker)
                    return
                }

                try TalkAudioSession.activateForTalk()
                wireCaptureTranscript()

                switch selectedModel.engine {
                case .appleIntelligence:
                    try await capture.prepare()
                    speechReady = true
                case .live:
                    try await liveMic.prepare()
                    try livePlayer.prepare()
                    speechReady = true
                }

                guard !Task.isCancelled else { return }
                phase = .idle
                statusMessage = idleStatusMessage()
            } catch let failure as TalkSpeechCapture.Failure {
                speechReady = false
                fail(Self.detail(for: failure))
            } catch let failure as GeminiLiveMicCapture.Failure {
                speechReady = false
                fail(Self.detail(for: failure))
            } catch {
                speechReady = false
                fail("Talk couldn’t get ready to listen: \(error.localizedDescription)")
            }
        }
    }

    func teardown() {
        prepareTask?.cancel()
        prepareTask = nil
        workTask?.cancel()
        workTask = nil
        logTurnIfNeeded()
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
        problem = nil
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

        // The child cut Ooko off: keep what was said so far before starting over.
        logTurnIfNeeded()
        speaker.stop()
        livePlayer.stop()
        workTask?.cancel()
        replyText = ""
        heardText = ""
        liveOutputBuffer = ""
        spokenProgress = 0
        startNewTurn()
        problem = nil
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
                if let blocker = standingProblem() {
                    fail(blocker)
                    return
                }
                try TalkAudioSession.activateForTalk()
                switch selectedModel.engine {
                case .appleIntelligence:
                    if !capture.isPrepared {
                        try await capture.prepare()
                    }
                    speechReady = true
                case .live:
                    if !liveMic.isPrepared {
                        try await liveMic.prepare()
                    }
                    try livePlayer.prepare()
                    speechReady = true
                }
                startHoldListening()
            } catch let failure as TalkSpeechCapture.Failure {
                fail(Self.detail(for: failure))
            } catch let failure as GeminiLiveMicCapture.Failure {
                fail(Self.detail(for: failure))
            } catch {
                fail("Talk couldn’t start listening: \(error.localizedDescription)")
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
        logTurnIfNeeded()
        heardText = name.isEmpty ? "Hi Ooko!" : "Hi Ooko, it's \(name)!"
        replyText = ""
        liveOutputBuffer = ""
        spokenProgress = 0
        startNewTurn()
        problem = nil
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
                    fail(Self.detail(forLive: error))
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
                fail(Self.detail(for: failure))
            } catch {
                fail("Talk couldn’t start listening: \(error.localizedDescription)")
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
                    fail(Self.detail(for: failure))
                } catch {
                    fail(Self.detail(forLive: error))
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

    // MARK: - Problems (parent detail, calm kid state)

    /// A reason Talk can't work that won't fix itself: no permission, no key,
    /// no on-device model. `nil` when Talk can try.
    private func standingProblem() -> String? {
        let engine = selectedModel.engine
        if !TalkPermissions.isGranted(for: engine) {
            if TalkPermissions.microphoneNotAskedYet {
                return "The microphone hasn’t been allowed yet. Tap Allow microphone in Ooko’s Settings."
            }
            if !TalkPermissions.microphoneGranted {
                return "The microphone is turned off for Ooko. Turn it on in the Settings app → Apps → Ooko."
            }
            return "Speech Recognition is off for Ooko. Tap Allow in Ooko’s Settings, or turn it on in the Settings app → Apps → Ooko."
        }
        switch engine {
        case .appleIntelligence:
            return modelReady ? nil : modelStatus
        case .live:
            guard !liveReady else { return nil }
            let key = selectedModel.liveProvider?.keyName ?? "GEMINI_API_KEY"
            return "\(selectedModel.title) has no API key in this build. Add \(key) to .env.local and rebuild."
        }
    }

    /// Talk can't go on. The child sees and hears one calm message; the real
    /// reason is kept for parents (Settings, and the conversation log).
    private func fail(_ detail: String) {
        liveMic.stopStreaming()
        isHolding = false
        problem = detail
        TalkDiagnostics.record(detail)
        pendingNote = "Ooko couldn’t answer. \(detail)"
        logTurnIfNeeded()
        phase = .idle
        statusMessage = TalkDiagnostics.kidMessage

        guard !spokeProblem else { return }
        spokeProblem = true
        speaker.speak(TalkDiagnostics.kidSpokenLine)
    }

    // MARK: - Conversation log

    private func startNewTurn() {
        turnLogged = false
        pendingNote = nil
        replyBlocked = false
    }

    /// Saves the current turn's text for parents, once. Safe to call from every
    /// place a turn can end (finished, cut off, failed, Talk closed).
    private func logTurnIfNeeded() {
        guard !turnLogged else { return }
        let heard = heardText.trimmingCharacters(in: .whitespacesAndNewlines)
        let reply = replyText.trimmingCharacters(in: .whitespacesAndNewlines)

        var turns: [TalkTurn] = []
        if !heard.isEmpty {
            turns.append(TalkTurn(speaker: .child, text: heard))
        }
        if let pendingNote {
            turns.append(TalkTurn(speaker: .note, text: pendingNote))
        }
        if !reply.isEmpty {
            turns.append(TalkTurn(speaker: .ooko, text: reply))
        }
        // A note with nothing said (Talk opened and couldn't start) is not a conversation.
        guard turns.contains(where: { $0.speaker != .note }) else { return }

        turnLogged = true
        pendingNote = nil
        conversationStore?.record(turns, in: conversationID, modelTitle: selectedModel.title)
    }

    /// The safety filter caught something in Ooko's reply: stop the audio and
    /// say the fallback line instead.
    private func blockReply(original: String) {
        guard !replyBlocked else { return }
        replyBlocked = true
        livePlayer.stop()
        pendingNote = "Ooko’s reply was stopped by the safety filter. It began: “\(original)”"
        liveOutputBuffer = TalkReplyFilter.fallbackLine
        replyText = TalkReplyFilter.fallbackLine
        spokenProgress = 1
        phase = .speaking
        statusMessage = "Ooko is talking…"
        speaker.speak(TalkReplyFilter.fallbackLine) { [weak self] in
            guard let self, self.phase == .speaking else { return }
            self.logTurnIfNeeded()
            self.phase = .idle
            self.statusMessage = self.idleStatusMessage()
        }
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
            guard !self.replyBlocked else { return }
            self.livePlayer.enqueuePCM(data)
        }
        liveSession.onInterrupted = { [weak self] in
            guard let self else { return }
            self.livePlayer.stop()
            // Keep caption text so the kid can still read what was said.
            if self.phase == .speaking, !self.replyBlocked {
                self.spokenProgress = 1
                self.logTurnIfNeeded()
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
            self?.fail(message)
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
        guard !piece.isEmpty, !replyBlocked else { return }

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
        if TalkReplyFilter.shouldBlock(liveOutputBuffer) {
            blockReply(original: liveOutputBuffer)
            return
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
        // A blocked reply ends when the fallback line finishes, not when the model does.
        guard !replyBlocked else { return }
        guard phase == .speaking || phase == .thinking else { return }
        spokenProgress = 1
        logTurnIfNeeded()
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
            fail(modelStatus)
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
                pendingNote = "Ooko gave no answer."
                logTurnIfNeeded()
                phase = .idle
                statusMessage = "Ooko is quiet. Try again."
                return
            }

            if TalkReplyFilter.shouldBlock(reply) {
                blockReply(original: reply)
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
                self.logTurnIfNeeded()
                self.phase = .idle
                self.statusMessage = self.idleStatusMessage()
            }
        } catch {
            let kidMessage = Self.message(forGeneration: error)
            pendingNote = "Ooko couldn’t answer (\(kidMessage))"
            logTurnIfNeeded()
            phase = .idle
            statusMessage = kidMessage
        }
    }

    /// Kid words only. Anything a parent has to fix lives in `problem`.
    private func idleStatusMessage() -> String {
        problem == nil ? "Hold to talk" : TalkDiagnostics.kidMessage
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

    // Parent-facing details. Kids never see these (see `fail`).

    private static func detail(for failure: TalkSpeechCapture.Failure) -> String {
        switch failure {
        case .permissionDenied:
            "Microphone or Speech Recognition isn’t allowed for Ooko. Tap Allow in Ooko’s Settings."
        case .localeNotSupported:
            "On-device listening isn’t available in this phone’s language yet."
        case .assetUnavailable:
            "On-device listening needs a one-time download. Open Talk once with internet."
        case .audioSetupFailed:
            "The microphone couldn’t start."
        case .notPrepared:
            "Listening wasn’t ready yet."
        }
    }

    private static func detail(for failure: GeminiLiveMicCapture.Failure) -> String {
        switch failure {
        case .permissionDenied:
            "The microphone isn’t allowed for Ooko. Tap Allow microphone in Ooko’s Settings."
        case .audioSetupFailed:
            "The microphone couldn’t start."
        case .notPrepared:
            "The microphone wasn’t ready yet."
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

    private static func detail(forLive error: Error) -> String {
        if let failure = error as? TalkLiveFailure {
            return failure.message
        }
        return "Couldn’t connect to the voice service. Check the internet connection. (\(error.localizedDescription))"
    }
}
