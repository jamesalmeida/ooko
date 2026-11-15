import AVFoundation
import Foundation

/// On-device spoken replies via `AVSpeechSynthesizer`.
/// Uses the parent-selected voice from Settings when set; otherwise auto-picks
/// the best installed quality.
@MainActor
final class TalkReplySpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var onFinished: (() -> Void)?
    private var utteranceLength = 0

    /// Character end index (UTF-16) of speech that has started — for captions.
    var onSpeakUpTo: ((Int) -> Void)?

    override init() {
        super.init()
        // Follow Talk’s shared session so AirPods / speaker routing stay consistent.
        synthesizer.usesApplicationAudioSession = true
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

        // Refresh route (AirPods may have connected since Talk opened).
        // Without microphone permission, stay output-only so nothing prompts.
        if TalkPermissions.microphoneGranted {
            try? TalkAudioSession.activateForTalk()
        } else {
            try? TalkAudioSession.activateForPlayback()
        }

        self.onFinished = onFinished
        utteranceLength = (trimmed as NSString).length

        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = TalkVoiceSettings.resolvedVoice()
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
        utteranceLength = 0
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString characterRange: NSRange,
        utterance: AVSpeechUtterance
    ) {
        let end = characterRange.location + characterRange.length
        Task { @MainActor in
            self.onSpeakUpTo?(end)
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in
            self.onSpeakUpTo?(self.utteranceLength)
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
}
