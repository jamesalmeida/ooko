import AVFoundation
import Foundation

/// On-device spoken replies via `AVSpeechSynthesizer`.
/// Prefers premium / enhanced / neural (super-compact) voices and avoids the
/// accessibility audio graph that makes neural voices sound robotic on device.
@MainActor
final class TalkReplySpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var onFinished: (() -> Void)?

    override init() {
        super.init()
        // Critical: using the app audio session routes neural voices through an
        // accessibility processing graph that sounds harsh/robotic on device.
        synthesizer.usesApplicationAudioSession = false
        synthesizer.delegate = self
    }

    var isSpeaking: Bool { synthesizer.isSpeaking }

    func speak(_ text: String, onFinished: (() -> Void)? = nil) {
        stop()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            onFinished?()
            return
        }

        self.onFinished = onFinished

        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = Self.bestVoice()
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.94
        utterance.pitchMultiplier = 1.02
        utterance.preUtteranceDelay = 0.02
        utterance.postUtteranceDelay = 0.02
        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        onFinished = nil
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in
            let finished = self.onFinished
            self.onFinished = nil
            finished?()
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in
            self.onFinished = nil
        }
    }

    /// Prefer premium → enhanced → neural super-compact → any matching locale voice.
    private static func bestVoice() -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices()
        let lang = Locale.current.language.languageCode?.identifier ?? "en"
        let matching = voices.filter {
            $0.language.localizedCaseInsensitiveContains(lang)
        }
        let pool = matching.isEmpty ? voices : matching

        if let premium = pool.first(where: { $0.quality == .premium }) {
            return premium
        }
        if let enhanced = pool.first(where: { $0.quality == .enhanced }) {
            return enhanced
        }
        // Apple's highest-quality on-device neural voices use this identifier token.
        if let neural = pool.first(where: { $0.identifier.localizedCaseInsensitiveContains("super-compact") }) {
            return neural
        }
        if let samantha = pool.first(where: { $0.identifier.localizedCaseInsensitiveContains("samantha") }) {
            return samantha
        }
        return AVSpeechSynthesisVoice(language: Locale.current.identifier)
            ?? AVSpeechSynthesisVoice(language: "en-US")
    }
}
