import AVFoundation
import Foundation

/// Parent-selected Talk voice + helpers for listing / resolving system voices.
enum TalkVoiceSettings {
    static let selectedVoiceIDKey = "talkVoiceIdentifier"

    /// The current kid's voice. Empty string means automatic (best installed quality).
    static var selectedVoiceID: String {
        get { ProfileSettings.current.string(forKey: selectedVoiceIDKey) ?? "" }
        set { ProfileSettings.current.set(newValue, forKey: selectedVoiceIDKey) }
    }

    static func availableVoices(preferringLanguageCode lang: String? = nil) -> [AVSpeechSynthesisVoice] {
        let code = lang ?? Locale.current.language.languageCode?.identifier ?? "en"
        let all = AVSpeechSynthesisVoice.speechVoices()
        let matching = all.filter { $0.language.localizedCaseInsensitiveContains(code) }
        let pool = matching.isEmpty ? all.filter { $0.language.hasPrefix("en") } : matching
        return pool.sorted { lhs, rhs in
            if lhs.quality.rawValue != rhs.quality.rawValue {
                return lhs.quality.rawValue > rhs.quality.rawValue
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    static func qualityLabel(for voice: AVSpeechSynthesisVoice) -> String {
        switch voice.quality {
        case .premium: "Premium"
        case .enhanced: "Enhanced"
        default:
            if voice.identifier.localizedCaseInsensitiveContains("super-compact") {
                "Neural"
            } else {
                "Standard"
            }
        }
    }

    static func displayName(for voice: AVSpeechSynthesisVoice) -> String {
        "\(voice.name) (\(qualityLabel(for: voice)))"
    }

    /// Voice Ooko should speak with right now.
    static func resolvedVoice() -> AVSpeechSynthesisVoice? {
        let selected = selectedVoiceID
        if !selected.isEmpty, let voice = AVSpeechSynthesisVoice(identifier: selected) {
            return voice
        }
        return bestAutomaticVoice()
    }

    static func bestAutomaticVoice() -> AVSpeechSynthesisVoice? {
        let pool = availableVoices()
        if let premium = pool.first(where: { $0.quality == .premium }) {
            return premium
        }
        if let enhanced = pool.first(where: { $0.quality == .enhanced }) {
            return enhanced
        }
        if let neural = pool.first(where: {
            $0.identifier.localizedCaseInsensitiveContains("super-compact")
        }) {
            return neural
        }
        if let samantha = pool.first(where: {
            $0.identifier.localizedCaseInsensitiveContains("samantha")
        }) {
            return samantha
        }
        return pool.first
            ?? AVSpeechSynthesisVoice(language: Locale.current.identifier)
            ?? AVSpeechSynthesisVoice(language: "en-US")
    }
}
