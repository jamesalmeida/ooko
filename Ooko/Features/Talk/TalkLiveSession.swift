import Foundation

/// Connection state shared by every cloud voice session.
enum TalkLiveState: Equatable {
    case idle
    case connecting
    case ready
    case failed(String)
}

/// A cloud speech-to-speech session Talk can hold-to-talk with (Gemini Live,
/// OpenAI Realtime, xAI Grok Voice). Mic audio in is 16 kHz mono Int16 PCM;
/// reply audio out is 24 kHz mono Int16 PCM.
@MainActor
protocol TalkLiveSession: AnyObject {
    var state: TalkLiveState { get }
    /// Model the current (or last) connection was set up with.
    var connectedModel: String? { get }

    var onInputTranscript: ((String) -> Void)? { get set }
    var onOutputTranscript: ((String) -> Void)? { get set }
    var onAudioPCM: ((Data) -> Void)? { get set }
    var onInterrupted: (() -> Void)? { get set }
    var onModelTurnStarted: (() -> Void)? { get set }
    var onTurnComplete: (() -> Void)? { get set }
    var onError: ((String) -> Void)? { get set }

    func connect(systemInstruction: String, model: String) async throws
    func sendAudioPCM(_ data: Data)
    func sendText(_ text: String)
    /// The kid let go: end the turn and ask for a reply.
    func signalAudioStreamEnd()
    func disconnect()
}

/// Something that can explain itself to a parent in the Talk status line.
protocol TalkLiveFailure: Error {
    var message: String { get }
}
