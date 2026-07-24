import AVFoundation
import Foundation

/// On-device spoken replies via `AVSpeechSynthesizer`.
/// Uses the parent-selected voice from Settings when set; otherwise auto-picks
/// the best installed quality. Avoids the accessibility audio graph that makes
/// neural voices sound robotic on device.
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
}
