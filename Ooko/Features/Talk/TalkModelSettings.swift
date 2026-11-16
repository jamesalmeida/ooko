import Foundation

/// Which brain Talk uses for hold-to-talk replies.
enum TalkModelSettings {
    static let selectedModelKey = "talkSelectedModel"

    /// How Talk runs the conversation. Every cloud voice model shares one
    /// hold-to-talk pipeline (`TalkLiveSession`).
    enum Engine: Equatable {
        case appleIntelligence
        case live
    }

    /// Which cloud service a live model talks to. `keyName` labels its API key
    /// in the Keychain (and in a developer's `.env.local`).
    enum LiveProvider: Equatable {
        case gemini
        case openAI
        case xAI

        var keyName: String {
            switch self {
            case .gemini: "GEMINI_API_KEY"
            case .openAI: "OPENAI_API_KEY"
            case .xAI: "XAI_API_KEY"
            }
        }

        var displayName: String {
            switch self {
            case .gemini: "Gemini"
            case .openAI: "OpenAI"
            case .xAI: "Grok"
            }
        }

        /// The key to connect with: saved by a parent in Settings, or a
        /// developer's `.env.local` key in Debug builds. Empty when there is none.
        var apiKey: String {
            TalkAPIKeyStore.shared.key(for: self)
        }

        var hasAPIKey: Bool {
            !apiKey.isEmpty
        }
    }

    enum Model: String, CaseIterable, Identifiable {
        case appleIntelligence
        /// Raw value kept as "geminiLive" so existing parent settings still resolve.
        case geminiLive
        case gemini38Live
        case gemini25NativeAudio
        case openAIRealtime
        case grokVoice

        var id: String { rawValue }

        var engine: Engine {
            liveProvider == nil ? .appleIntelligence : .live
        }

        var liveProvider: LiveProvider? {
            switch self {
            case .appleIntelligence: nil
            case .geminiLive, .gemini38Live, .gemini25NativeAudio: .gemini
            case .openAIRealtime: .openAI
            case .grokVoice: .xAI
            }
        }

        /// Model ID sent to the provider when the session connects.
        var liveModelID: String? {
            switch self {
            case .appleIntelligence: nil
            case .geminiLive: "models/gemini-3.1-flash-live-preview"
            case .gemini38Live: "models/gemini-3.8-live"
            case .gemini25NativeAudio: "models/gemini-2.5-flash-native-audio-latest"
            case .openAIRealtime: "gpt-realtime-2.1"
            case .grokVoice: "grok-voice-latest"
            }
        }

        var title: String {
            switch self {
            case .appleIntelligence: "Apple Intelligence"
            case .geminiLive: "Gemini 3.1 Flash Live"
            case .gemini38Live: "Gemini 3.8 Live"
            case .gemini25NativeAudio: "Gemini 2.5 Flash Native Audio"
            case .openAIRealtime: "OpenAI Realtime"
            case .grokVoice: "Grok Voice"
            }
        }

        var detail: String {
            switch self {
            case .appleIntelligence:
                "On-device speech + Apple Intelligence + system voice. Works offline when models are ready."
            case .geminiLive:
                "Cloud voice chat (needs network). Quick replies. Hold to talk; mic stays off while Ooko replies."
            case .gemini38Live:
                "Newest Gemini Live (needs network). Quick, chattier replies. Hold to talk; mic stays off while Ooko replies."
            case .gemini25NativeAudio:
                "Older Gemini native-audio voice (needs network). Shorter replies, slower to start. Hold to talk."
            case .openAIRealtime:
                "OpenAI gpt-realtime voice “Marin” (needs network and an OpenAI API key). Hold to talk."
            case .grokVoice:
                "xAI Grok Voice “Eve” (needs network and an xAI API key). Hold to talk."
            }
        }
    }

    /// The current kid's model.
    static var selected: Model {
        let raw = ProfileSettings.current.string(forKey: selectedModelKey) ?? ""
        return Model(rawValue: raw) ?? .geminiLive
    }
}
