import Foundation

/// Which brain Talk uses for hold-to-talk replies.
enum TalkModelSettings {
    static let selectedModelKey = "talkSelectedModel"

    enum Model: String, CaseIterable, Identifiable {
        case appleIntelligence
        case geminiLive

        var id: String { rawValue }

        var title: String {
            switch self {
            case .appleIntelligence: "Apple Intelligence"
            case .geminiLive: "Gemini Live"
            }
        }

        var detail: String {
            switch self {
            case .appleIntelligence:
                "On-device speech + Apple Intelligence + system voice. Works offline when models are ready."
            case .geminiLive:
                "Cloud voice chat (needs network). Hold to talk; mic stays off while Ooko replies."
            }
        }
    }

    static var selected: Model {
        let raw = UserDefaults.standard.string(forKey: selectedModelKey) ?? ""
        return Model(rawValue: raw) ?? .geminiLive
    }
}
