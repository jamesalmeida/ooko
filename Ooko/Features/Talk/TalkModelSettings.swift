import Foundation

/// Which brain Talk uses for hold-to-talk replies.
enum TalkModelSettings {
    static let selectedModelKey = "talkSelectedModel"

    /// How Talk runs the conversation. Gemini Live variants share one pipeline.
    enum Engine: Equatable {
        case appleIntelligence
        case geminiLive
    }

    enum Model: String, CaseIterable, Identifiable {
        case appleIntelligence
        /// Raw value kept as "geminiLive" so existing parent settings still resolve.
        case geminiLive
        case gemini38Live
        case gemini25NativeAudio

        var id: String { rawValue }

        var engine: Engine {
            switch self {
            case .appleIntelligence: .appleIntelligence
            case .geminiLive, .gemini38Live, .gemini25NativeAudio: .geminiLive
            }
        }

        /// `BidiGenerateContent` model for Gemini Live variants.
        var geminiModelID: String? {
            switch self {
            case .appleIntelligence: nil
            case .geminiLive: "models/gemini-3.1-flash-live-preview"
            case .gemini38Live: "models/gemini-3.8-live"
            case .gemini25NativeAudio: "models/gemini-2.5-flash-native-audio-latest"
            }
        }

        var title: String {
            switch self {
            case .appleIntelligence: "Apple Intelligence"
            case .geminiLive: "Gemini 3.1 Flash Live"
            case .gemini38Live: "Gemini 3.8 Live"
            case .gemini25NativeAudio: "Gemini 2.5 Flash Native Audio"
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
            }
        }
    }

    static var selected: Model {
        let raw = UserDefaults.standard.string(forKey: selectedModelKey) ?? ""
        return Model(rawValue: raw) ?? .geminiLive
    }
}
