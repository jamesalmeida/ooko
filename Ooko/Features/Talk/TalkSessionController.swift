import Foundation
import FoundationModels
import Observation

/// Talk prototype: hold-to-talk → on-device STT → Apple Intelligence → TTS.
@MainActor
@Observable
final class TalkSessionController {
    enum Phase: Equatable {
        case idle
        case listening
        case thinking
        case speaking
    }

    private(set) var phase: Phase = .idle
    private(set) var statusMessage = "Hold the button and talk to Ooko"
    private(set) var heardText = ""
    private(set) var replyText = ""
    private(set) var modelReady = false
    private(set) var modelStatus = "Checking Apple Intelligence…"

    private let capture = TalkSpeechCapture()
    private let speaker = TalkReplySpeaker()
    private var session: LanguageModelSession?
    private var replyTask: Task<Void, Never>?
    private var liveCaptionTask: Task<Void, Never>?

    func prepare() {
        refreshModelAvailability()
        if modelReady {
            ensureSession()
            session?.prewarm()
            statusMessage = "Hold the button and talk to Ooko"
        }
    }

    func teardown() {
        replyTask?.cancel()
        replyTask = nil
        liveCaptionTask?.cancel()
        liveCaptionTask = nil
        speaker.stop()
        Task {
            await capture.abort()
        }
        phase = .idle
        heardText = ""
        replyText = ""
        statusMessage = "Hold the button and talk to Ooko"
    }

    func beginHold() {
        guard phase == .idle || phase == .speaking else { return }
        speaker.stop()
        replyTask?.cancel()
        replyTask = nil
        replyText = ""
        heardText = ""
        phase = .listening
        statusMessage = "Listening…"

        replyTask = Task {
            do {
                try await capture.start()
                startLiveCaptionPolling()
            } catch let failure as TalkSpeechCapture.Failure {
                phase = .idle
                statusMessage = Self.message(for: failure)
            } catch {
                phase = .idle
                statusMessage = "Ooko couldn’t hear just now. Try again."
            }
        }
    }

    func endHold() {
        guard phase == .listening else { return }
        liveCaptionTask?.cancel()
        liveCaptionTask = nil
        phase = .thinking
        statusMessage = "Ooko is thinking…"
        heardText = capture.liveText

        replyTask = Task {
            let transcript = await capture.stop()
            heardText = transcript

            guard !Task.isCancelled else { return }

            guard !transcript.isEmpty else {
                phase = .idle
                statusMessage = "Hold longer and say something to Ooko"
                return
            }

            await respond(to: transcript)
        }
    }

    /// Simulator / no-mic path — exercises model + voice without speech capture.
    func sendDemoHello() {
        guard phase == .idle || phase == .speaking else { return }
        speaker.stop()
        heardText = "Hi Ooko!"
        replyText = ""
        phase = .thinking
        statusMessage = "Ooko is thinking…"
        replyTask?.cancel()
        replyTask = Task {
            await respond(to: "Hi Ooko!")
        }
    }

    private func respond(to transcript: String) async {
        refreshModelAvailability()
        guard modelReady else {
            phase = .idle
            statusMessage = modelStatus
            return
        }

        ensureSession()
        guard let session else {
            phase = .idle
            statusMessage = modelStatus
            return
        }

        do {
            let options = GenerationOptions(maximumResponseTokens: 80)
            let response = try await session.respond(to: transcript, options: options)
            let reply = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !Task.isCancelled else { return }

            guard !reply.isEmpty else {
                phase = .idle
                statusMessage = "Ooko is quiet. Try again."
                return
            }

            replyText = reply
            phase = .speaking
            statusMessage = "Ooko is talking…"
            speaker.speak(reply) { [weak self] in
                guard let self else { return }
                if self.phase == .speaking {
                    self.phase = .idle
                    self.statusMessage = "Hold the button and talk to Ooko"
                }
            }
        } catch {
            phase = .idle
            statusMessage = Self.message(forGeneration: error)
        }
    }

    private func startLiveCaptionPolling() {
        liveCaptionTask?.cancel()
        liveCaptionTask = Task {
            while !Task.isCancelled, phase == .listening {
                heardText = capture.liveText
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
    }

    private func ensureSession() {
        guard modelReady else {
            session = nil
            return
        }
        if session == nil {
            session = LanguageModelSession(instructions: Self.ookoInstructions)
        }
    }

    private func refreshModelAvailability() {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            modelReady = true
            modelStatus = "Apple Intelligence ready"
        case .unavailable(let reason):
            modelReady = false
            session = nil
            modelStatus = Self.message(for: reason)
        }
    }

    private static let ookoInstructions = """
    You are Ooko, a friendly purple octopus friend for young children ages 3 to 7.
    Keep every reply very short — one or two simple spoken sentences.
    Be warm, playful, and kind. Use easy words a little kid understands.
    Never discuss adult topics, violence, scares, politics, or medical advice.
    If you are unsure what they said, ask one simple friendly question.
    Do not use lists, markdown, emoji names, or stage directions.
    Speak as if you are talking out loud to a child holding a phone.
    """

    private static func message(for failure: TalkSpeechCapture.Failure) -> String {
        switch failure {
        case .permissionDenied:
            "A parent can allow Microphone and Speech Recognition in Settings."
        case .localeNotSupported:
            "Talk isn’t available in this language yet."
        case .assetUnavailable:
            "Ooko needs a quick download for listening. Try again with internet once."
        case .audioSetupFailed:
            "Ooko couldn’t start the microphone. Try again."
        }
    }

    private static func message(for reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible:
            "Apple Intelligence isn’t available on this device."
        case .appleIntelligenceNotEnabled:
            "Turn on Apple Intelligence in Settings to talk with Ooko."
        case .modelNotReady:
            "Apple Intelligence is still getting ready. Try again in a moment."
        @unknown default:
            "Apple Intelligence isn’t available right now."
        }
    }

    private static func message(forGeneration error: Error) -> String {
        if let generation = error as? LanguageModelSession.GenerationError {
            switch generation {
            case .guardrailViolation:
                return "Let’s talk about something else."
            case .rateLimited:
                return "Ooko needs a tiny rest. Try again."
            default:
                break
            }
        }
        return "Ooko got stuck. Try again."
    }
}
