import Foundation
import FoundationModels

/// Persisted kid profile used to personalize Talk replies.
enum KidProfile {
    static let nameKey = "kidName"
    static let ageKey = "kidAge"
    static let ageRange = 2...12
    static let defaultAge = 5

    static var name: String {
        UserDefaults.standard.string(forKey: nameKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static var age: Int {
        let stored = UserDefaults.standard.integer(forKey: ageKey)
        if ageRange.contains(stored) { return stored }
        return defaultAge
    }

    static func ageGuidance(for age: Int) -> String {
        switch age {
        case 2...4:
            "Use very simple words and short sentences for a preschooler. Be gentle and concrete."
        case 5...7:
            "Use simple clear sentences for early elementary age. Be playful and encouraging."
        default:
            "Use friendly age-appropriate language for an older kid. You can be a bit more curious and explanatory, still keep it short."
        }
    }

    static func makeTalkInstructions() -> String {
        let childName = Self.name
        let childAge = Self.age
        let nameLine = childName.isEmpty
            ? "The child's name is not set yet — call them friend."
            : "The child's name is \(childName). Use their name naturally sometimes."
        let ageLine = "They are \(childAge) years old. \(ageGuidance(for: childAge))"

        return """
        You are Ooko, a friendly purple octopus friend for young children.
        \(nameLine)
        \(ageLine)
        Keep every reply very short — one or two simple spoken sentences.
        Be warm, playful, and kind.
        Never discuss adult topics, violence, scares, politics, or medical advice.
        If you are unsure what they said, ask one simple friendly question.
        Do not use lists, markdown, emoji names, or stage directions.
        Speak as if you are talking out loud to a child holding a phone.
        """
    }
}

/// Talk prototype: hold-to-talk → on-device STT → Apple Intelligence → TTS.
@MainActor
@Observable
final class TalkSessionController {
    enum Phase: Equatable {
        case idle
        case preparing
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
    private(set) var speechReady = false

    private let capture = TalkSpeechCapture()
    private let speaker = TalkReplySpeaker()
    private var session: LanguageModelSession?
    private var holdTask: Task<Void, Never>?
    private var prepareTask: Task<Void, Never>?

    func prepare() {
        refreshModelAvailability()
        // Rebuild so Settings name/age edits apply for this Talk visit.
        session = nil
        if modelReady {
            session = LanguageModelSession(instructions: KidProfile.makeTalkInstructions())
            session?.prewarm()
        }

        statusMessage = modelReady ? "Getting ready…" : modelStatus

        prepareTask?.cancel()
        prepareTask = Task {
            phase = .preparing
            do {
                capture.onLiveTextChange = { [weak self] text in
                    self?.heardText = text
                }
                try await capture.prepare()
                guard !Task.isCancelled else { return }
                speechReady = true
                phase = .idle
                statusMessage = modelReady
                    ? "Hold the button and talk to Ooko"
                    : modelStatus
            } catch let failure as TalkSpeechCapture.Failure {
                speechReady = false
                phase = .idle
                statusMessage = Self.message(for: failure)
            } catch {
                speechReady = false
                phase = .idle
                statusMessage = "Ooko couldn’t get ready to listen. Try again."
            }
        }
    }

    func teardown() {
        prepareTask?.cancel()
        prepareTask = nil
        holdTask?.cancel()
        holdTask = nil
        speaker.stop()
        Task {
            await capture.teardown()
        }
        speechReady = false
        phase = .idle
        heardText = ""
        replyText = ""
        statusMessage = "Hold the button and talk to Ooko"
    }

    func beginHold() {
        guard phase == .idle || phase == .speaking || phase == .preparing else { return }
        speaker.stop()
        holdTask?.cancel()
        replyText = ""
        heardText = ""
        phase = .listening
        statusMessage = "Listening…"

        holdTask = Task {
            // Finish prewarm first so hold doesn't redo heavy setup.
            if let prepareTask {
                _ = await prepareTask.result
            }
            guard !Task.isCancelled else { return }

            do {
                if !speechReady {
                    try await capture.prepare()
                    speechReady = true
                }
                try capture.startListening()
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
        phase = .thinking
        statusMessage = "Ooko is thinking…"
        heardText = capture.liveText

        holdTask = Task {
            let transcript = await capture.stopListening()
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

    /// No-mic path — exercises model + voice (useful on Simulator).
    func sendDemoHello() {
        guard phase == .idle || phase == .speaking else { return }
        speaker.stop()
        let name = KidProfile.name
        heardText = name.isEmpty ? "Hi Ooko!" : "Hi Ooko, it's \(name)!"
        replyText = ""
        phase = .thinking
        statusMessage = "Ooko is thinking…"
        holdTask?.cancel()
        holdTask = Task {
            await respond(to: heardText)
        }
    }

    private func respond(to transcript: String) async {
        refreshModelAvailability()
        guard modelReady else {
            phase = .idle
            statusMessage = modelStatus
            return
        }

        if session == nil {
            session = LanguageModelSession(instructions: KidProfile.makeTalkInstructions())
        }

        do {
            let options = GenerationOptions(maximumResponseTokens: 80)
            let response = try await session!.respond(to: transcript, options: options)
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
        case .notPrepared:
            "Ooko is still getting ready. Try again."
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
