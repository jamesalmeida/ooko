import Foundation

/// Minimal Gemini Live (`BidiGenerateContent`) WebSocket client for Talk.
@MainActor
final class GeminiLiveSession {
    enum State: Equatable {
        case idle
        case connecting
        case ready
        case failed(String)
    }

    nonisolated static let defaultModel = "models/gemini-3.1-flash-live-preview"
    private static let endpoint =
        "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"

    private(set) var state: State = .idle
    /// Model the current (or last) connection was set up with.
    private(set) var connectedModel: String?

    var onStateChange: ((State) -> Void)?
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
    private var setupWaiter: CheckedContinuation<Void, Error>?
    /// Ensures `onModelTurnStarted` fires once per model turn (not per audio chunk).
    private var modelTurnActive = false

    func connect(systemInstruction: String, model: String = GeminiLiveSession.defaultModel) async throws {
        disconnect()
        connectedModel = model

        let key = Secrets.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw Failure.missingAPIKey
        }

        guard var components = URLComponents(string: Self.endpoint) else {
            throw Failure.badURL
        }
        components.queryItems = [URLQueryItem(name: "key", value: key)]
        guard let url = components.url else { throw Failure.badURL }

        setState(.connecting)

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.waitsForConnectivity = true
        let urlSession = URLSession(configuration: config)
        session = urlSession

        let task = urlSession.webSocketTask(with: url)
        webSocket = task
        task.resume()

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            setupWaiter = cont
            receiveTask = Task { [weak self] in
                await self?.receiveLoop()
            }
            Task { [weak self] in
                do {
                    try await self?.sendSetup(systemInstruction: systemInstruction, model: model)
                } catch {
                    self?.failSetup(error)
                }
            }
        }
    }

    func sendAudioPCM(_ data: Data) {
        guard state == .ready, !data.isEmpty else { return }
        let payload: [String: Any] = [
            "realtimeInput": [
                "audio": [
                    "data": data.base64EncodedString(),
                    "mimeType": "audio/pcm;rate=16000",
                ],
            ],
        ]
        sendJSON(payload)
    }

    func sendText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard state == .ready, !trimmed.isEmpty else { return }
        let payload: [String: Any] = [
            "realtimeInput": [
                "text": trimmed,
            ],
        ]
        sendJSON(payload)
    }

    func signalAudioStreamEnd() {
        guard state == .ready else { return }
        sendJSON(["realtimeInput": ["audioStreamEnd": true]])
    }

    func disconnect() {
        receiveTask?.cancel()
        receiveTask = nil
        modelTurnActive = false
        if let setupWaiter {
            self.setupWaiter = nil
            setupWaiter.resume(throwing: CancellationError())
        }
        webSocket?.cancel(with: .goingAway, reason: nil)
        webSocket = nil
        session?.invalidateAndCancel()
        session = nil
        setState(.idle)
    }

    // MARK: - Private

    private func sendSetup(systemInstruction: String, model: String) async throws {
        let setup: [String: Any] = [
            "setup": [
                "model": model,
                "generationConfig": [
                    "responseModalities": ["AUDIO"],
                    "speechConfig": [
                        "voiceConfig": [
                            "prebuiltVoiceConfig": [
                                "voiceName": "Leda",
                            ],
                        ],
                    ],
                ],
                "systemInstruction": [
                    "parts": [
                        ["text": systemInstruction],
                    ],
                ],
                "inputAudioTranscription": [:] as [String: Any],
                "outputAudioTranscription": [:] as [String: Any],
                // Hold-to-talk: don't barge-in mid-reply if any stray audio arrives.
                "realtimeInputConfig": [
                    "activityHandling": "NO_INTERRUPTION",
                ],
            ],
        ]
        try await sendJSONAsync(setup)
    }

    private func receiveLoop() async {
        guard let webSocket else { return }
        while !Task.isCancelled {
            do {
                let message = try await webSocket.receive()
                switch message {
                case .string(let text):
                    handleMessageText(text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) {
                        handleMessageText(text)
                    }
                @unknown default:
                    break
                }
            } catch {
                if !Task.isCancelled {
                    let note = "Live connection dropped"
                    if setupWaiter != nil {
                        failSetup(Failure.connectionFailed(note))
                    } else {
                        setState(.failed(note))
                        onError?(note)
                    }
                }
                break
            }
        }
    }

    private func handleMessageText(_ text: String) {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }

        if json["setupComplete"] != nil {
            setState(.ready)
            if let setupWaiter {
                self.setupWaiter = nil
                setupWaiter.resume()
            }
            return
        }

        if let error = json["error"] as? [String: Any] {
            let message = (error["message"] as? String) ?? "Gemini Live error"
            if setupWaiter != nil {
                failSetup(Failure.server(message))
            } else {
                setState(.failed(message))
                onError?(message)
            }
            return
        }

        if let content = json["serverContent"] as? [String: Any] {
            handleServerContent(content)
        }

        // Some payloads nest transcriptions beside serverContent; accept both.
        if let input = transcriptionText(from: json["inputTranscription"]) {
            onInputTranscript?(input)
        }
        if let output = transcriptionText(from: json["outputTranscription"]) {
            onOutputTranscript?(output)
        }
    }

    private func handleServerContent(_ content: [String: Any]) {
        if content["interrupted"] as? Bool == true {
            modelTurnActive = false
            onInterrupted?()
        }

        if let input = transcriptionText(from: content["inputTranscription"]) {
            onInputTranscript?(input)
        }
        if let output = transcriptionText(from: content["outputTranscription"]) {
            onOutputTranscript?(output)
        }

        if let modelTurn = content["modelTurn"] as? [String: Any],
           let parts = modelTurn["parts"] as? [[String: Any]] {
            for part in parts {
                if let inline = part["inlineData"] as? [String: Any],
                   let b64 = inline["data"] as? String,
                   let pcm = Data(base64Encoded: b64),
                   !pcm.isEmpty {
                    if !modelTurnActive {
                        modelTurnActive = true
                        onModelTurnStarted?()
                    }
                    onAudioPCM?(pcm)
                }
            }
        }

        if content["turnComplete"] as? Bool == true {
            modelTurnActive = false
            onTurnComplete?()
        }
    }

    private func transcriptionText(from value: Any?) -> String? {
        if let dict = value as? [String: Any], let text = dict["text"] as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }

    private func sendJSON(_ object: [String: Any]) {
        guard let webSocket,
              let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8)
        else { return }
        webSocket.send(.string(text)) { [weak self] error in
            if let error {
                Task { @MainActor in
                    self?.onError?(error.localizedDescription)
                }
            }
        }
    }

    private func sendJSONAsync(_ object: [String: Any]) async throws {
        guard let webSocket else { throw Failure.notConnected }
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8)
        else { throw Failure.encodeFailed }

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            webSocket.send(.string(text)) { error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume()
                }
            }
        }
    }

    private func failSetup(_ error: Error) {
        let message = (error as? Failure)?.message ?? error.localizedDescription
        setState(.failed(message))
        if let setupWaiter {
            self.setupWaiter = nil
            setupWaiter.resume(throwing: error)
        }
    }

    private func setState(_ next: State) {
        state = next
        onStateChange?(next)
    }

    enum Failure: Error {
        case missingAPIKey
        case badURL
        case notConnected
        case encodeFailed
        case connectionFailed(String)
        case server(String)

        var message: String {
            switch self {
            case .missingAPIKey:
                "Gemini API key missing. Add GEMINI_API_KEY to .env.local and run scripts/sync-secrets.sh."
            case .badURL:
                "Bad Gemini Live URL."
            case .notConnected:
                "Not connected to Gemini Live."
            case .encodeFailed:
                "Couldn’t encode Live message."
            case .connectionFailed(let note):
                note
            case .server(let note):
                note
            }
        }
    }
}
