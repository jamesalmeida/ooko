import Foundation

/// Hold-to-talk client for the OpenAI-style Realtime WebSocket protocol, which
/// both OpenAI (`gpt-realtime-*`) and xAI (`grok-voice-*`) speak. Turn detection
/// is off: the kid's release commits the audio and asks for a reply.
@MainActor
final class RealtimeVoiceSession: TalkLiveSession {
    enum Provider {
        case openAI
        case xAI

        fileprivate var endpoint: String {
            switch self {
            case .openAI: "wss://api.openai.com/v1/realtime"
            case .xAI: "wss://api.x.ai/v1/realtime"
            }
        }

        fileprivate var apiKey: String {
            switch self {
            case .openAI: Secrets.openAIAPIKey
            case .xAI: Secrets.xaiAPIKey
            }
        }

        fileprivate var keyName: String {
            switch self {
            case .openAI: "OPENAI_API_KEY"
            case .xAI: "XAI_API_KEY"
            }
        }

        fileprivate var displayName: String {
            switch self {
            case .openAI: "OpenAI"
            case .xAI: "Grok"
            }
        }

        /// OpenAI only takes 24 kHz PCM in; xAI takes our mic's 16 kHz as-is.
        fileprivate var inputRate: Int {
            switch self {
            case .openAI: 24_000
            case .xAI: 16_000
            }
        }
    }

    private static let optionalUpdateID = "ooko-input-transcription"
    /// Both APIs reject a commit with less than ~100 ms of audio.
    private static let minimumTurnSeconds = 0.1

    let provider: Provider
    private(set) var state: TalkLiveState = .idle
    private(set) var connectedModel: String?

    var onInputTranscript: ((String) -> Void)?
    var onOutputTranscript: ((String) -> Void)?
    var onAudioPCM: ((Data) -> Void)?
    var onInterrupted: (() -> Void)?
    var onModelTurnStarted: (() -> Void)?
    var onTurnComplete: (() -> Void)?
    var onError: ((String) -> Void)?

    private var webSocket: URLSessionWebSocketTask?
    private var session: URLSession?
    private var receiveTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var setupWaiter: CheckedContinuation<Void, Error>?
    private var responseActive = false
    private var modelTurnActive = false
    private var turnBytes = 0
    private var inputTranscript = ""
    private var outputTranscript = ""

    init(provider: Provider) {
        self.provider = provider
    }

    func connect(systemInstruction: String, model: String) async throws {
        disconnect()
        connectedModel = model

        let key = provider.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw Failure.missingAPIKey(provider) }

        guard var components = URLComponents(string: provider.endpoint) else { throw Failure.badURL }
        components.queryItems = [URLQueryItem(name: "model", value: model)]
        guard let url = components.url else { throw Failure.badURL }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")

        state = .connecting
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.waitsForConnectivity = true
        let urlSession = URLSession(configuration: config)
        session = urlSession
        let task = urlSession.webSocketTask(with: request)
        webSocket = task
        task.resume()

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            setupWaiter = cont
            receiveTask = Task { [weak self] in
                await self?.receiveLoop()
            }
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled, let self, self.setupWaiter != nil else { return }
                self.failSetup(Failure.connectionFailed("\(self.provider.displayName) didn’t answer. Try again."))
            }
            sendJSON(sessionUpdate(instructions: systemInstruction))
        }

        // Kid's words as a caption. Sent separately so a transcription model the
        // account can't use doesn't stop Talk from working.
        sendJSON(transcriptionUpdate(), eventID: Self.optionalUpdateID)
    }

    func sendAudioPCM(_ data: Data) {
        guard state == .ready, !data.isEmpty else { return }
        if responseActive {
            // A new hold while Ooko was still answering: drop the old reply.
            sendJSON(["type": "response.cancel"])
            responseActive = false
        }
        let pcm = provider.inputRate == 24_000 ? Self.upsample16kTo24k(data) : data
        turnBytes += pcm.count
        sendJSON(["type": "input_audio_buffer.append", "audio": pcm.base64EncodedString()])
    }

    func sendText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard state == .ready, !trimmed.isEmpty else { return }
        sendJSON([
            "type": "conversation.item.create",
            "item": [
                "type": "message",
                "role": "user",
                "content": [["type": "input_text", "text": trimmed]],
            ],
        ])
        sendJSON(["type": "response.create"])
    }

    func signalAudioStreamEnd() {
        guard state == .ready else { return }
        let seconds = Double(turnBytes) / Double(provider.inputRate * MemoryLayout<Int16>.size)
        turnBytes = 0
        inputTranscript = ""
        guard seconds >= Self.minimumTurnSeconds else {
            sendJSON(["type": "input_audio_buffer.clear"])
            onError?("Hold longer and say something to Ooko")
            return
        }
        sendJSON(["type": "input_audio_buffer.commit"])
        sendJSON(["type": "response.create"])
    }

    func disconnect() {
        receiveTask?.cancel()
        receiveTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        responseActive = false
        modelTurnActive = false
        turnBytes = 0
        inputTranscript = ""
        outputTranscript = ""
        if let setupWaiter {
            self.setupWaiter = nil
            setupWaiter.resume(throwing: CancellationError())
        }
        webSocket?.cancel(with: .goingAway, reason: nil)
        webSocket = nil
        session?.invalidateAndCancel()
        session = nil
        state = .idle
    }

    // MARK: - Session config

    private func sessionUpdate(instructions: String) -> [String: Any] {
        let output: [String: Any] = ["format": ["type": "audio/pcm", "rate": 24_000]]
        let input: [String: Any] = ["format": ["type": "audio/pcm", "rate": provider.inputRate]]

        switch provider {
        case .openAI:
            var openAIInput = input
            openAIInput["turn_detection"] = NSNull()
            var openAIOutput = output
            openAIOutput["voice"] = "marin"
            return [
                "type": "session.update",
                "session": [
                    "type": "realtime",
                    "instructions": instructions,
                    "output_modalities": ["audio"],
                    "audio": ["input": openAIInput, "output": openAIOutput],
                ],
            ]
        case .xAI:
            return [
                "type": "session.update",
                "session": [
                    "instructions": instructions,
                    "voice": "eve",
                    // Quick replies matter more than deep thought for a kid.
                    "reasoning": ["effort": "none"],
                    "turn_detection": ["type": NSNull()],
                    "audio": ["input": input, "output": output],
                ],
            ]
        }
    }

    private func transcriptionUpdate() -> [String: Any] {
        switch provider {
        case .openAI:
            [
                "type": "session.update",
                "session": [
                    "type": "realtime",
                    "audio": ["input": ["transcription": ["model": "gpt-4o-mini-transcribe"]]],
                ],
            ]
        case .xAI:
            [
                "type": "session.update",
                "session": [
                    "audio": ["input": ["transcription": ["model": "grok-transcribe"]]],
                ],
            ]
        }
    }

    // MARK: - Receiving

    private func receiveLoop() async {
        guard let webSocket else { return }
        while !Task.isCancelled {
            do {
                let message = try await webSocket.receive()
                switch message {
                case .string(let text):
                    handle(text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) { handle(text) }
                @unknown default:
                    break
                }
            } catch {
                guard !Task.isCancelled else { break }
                let note = "\(provider.displayName) voice connection dropped"
                if setupWaiter != nil {
                    failSetup(Failure.connectionFailed(note))
                } else {
                    state = .failed(note)
                    onError?(note)
                }
                break
            }
        }
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8),
              let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = event["type"] as? String
        else { return }

        switch type {
        case "session.updated":
            if let setupWaiter {
                self.setupWaiter = nil
                timeoutTask?.cancel()
                state = .ready
                setupWaiter.resume()
            }

        case "response.created":
            responseActive = true
            outputTranscript = ""

        case "response.output_audio.delta", "response.audio.delta":
            guard let b64 = event["delta"] as? String,
                  let pcm = Data(base64Encoded: b64), !pcm.isEmpty
            else { return }
            if !modelTurnActive {
                modelTurnActive = true
                onModelTurnStarted?()
            }
            onAudioPCM?(pcm)

        case "response.output_audio_transcript.delta", "response.audio_transcript.delta":
            guard let delta = event["delta"] as? String else { return }
            outputTranscript += delta
            onOutputTranscript?(outputTranscript)

        case "conversation.item.input_audio_transcription.delta":
            guard let delta = event["delta"] as? String else { return }
            inputTranscript += delta
            onInputTranscript?(inputTranscript)

        case "conversation.item.input_audio_transcription.completed",
             "conversation.item.input_audio_transcription.updated":
            // OpenAI sends the final text; xAI sends a growing snapshot.
            guard let transcript = event["transcript"] as? String else { return }
            inputTranscript = transcript
            onInputTranscript?(transcript)

        case "response.done":
            responseActive = false
            modelTurnActive = false
            onTurnComplete?()

        case "error":
            handleError(event)

        default:
            break
        }
    }

    private func handleError(_ event: [String: Any]) {
        let error = event["error"] as? [String: Any]
        let message = (error?["message"] as? String)
            ?? (event["message"] as? String)
            ?? "\(provider.displayName) voice error"

        if setupWaiter != nil {
            failSetup(Failure.server(message))
            return
        }

        // The optional caption setup failed, or we cancelled a reply that had
        // already finished: neither should stop the conversation.
        let eventID = error?["event_id"] as? String
        let lowered = message.lowercased()
        if eventID == Self.optionalUpdateID || lowered.contains("transcri") || lowered.contains("no active response") {
            return
        }
        responseActive = false
        modelTurnActive = false
        onError?(message)
    }

    // MARK: - Sending

    private func sendJSON(_ object: [String: Any], eventID: String? = nil) {
        var object = object
        if let eventID { object["event_id"] = eventID }
        guard let webSocket,
              let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8)
        else { return }
        webSocket.send(.string(text)) { [weak self] error in
            guard let error else { return }
            Task { @MainActor in
                guard let self else { return }
                if self.setupWaiter != nil {
                    self.failSetup(error)
                } else {
                    self.onError?(error.localizedDescription)
                }
            }
        }
    }

    private func failSetup(_ error: Error) {
        let message = (error as? TalkLiveFailure)?.message ?? error.localizedDescription
        timeoutTask?.cancel()
        state = .failed(message)
        if let setupWaiter {
            self.setupWaiter = nil
            setupWaiter.resume(throwing: error)
        }
    }

    /// Linear-interpolate 16 kHz mono Int16 PCM up to 24 kHz (OpenAI's only PCM rate).
    nonisolated static func upsample16kTo24k(_ data: Data) -> Data {
        let input: [Int16] = data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        guard input.count > 1 else { return data }
        let outCount = input.count * 3 / 2
        var output = [Int16](repeating: 0, count: outCount)
        for i in 0..<outCount {
            let position = Double(i) * 2 / 3
            let index = Int(position)
            let fraction = position - Double(index)
            let a = Double(input[index])
            let b = Double(input[min(index + 1, input.count - 1)])
            output[i] = Int16(clamping: Int((a + (b - a) * fraction).rounded()))
        }
        return output.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    enum Failure: TalkLiveFailure {
        case missingAPIKey(Provider)
        case badURL
        case connectionFailed(String)
        case server(String)

        var message: String {
            switch self {
            case .missingAPIKey(let provider):
                "\(provider.displayName) API key missing. Add \(provider.keyName) to .env.local and rebuild."
            case .badURL:
                "Bad voice URL."
            case .connectionFailed(let note), .server(let note):
                note
            }
        }
    }
}
