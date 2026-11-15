import AVFoundation
import Speech

/// Microphone and speech-recognition permission for Talk.
///
/// Only parent screens (setup, Settings) ever ask. Talk itself never shows a
/// system prompt: a child alone under Guided Access who taps "Don't Allow"
/// would break Talk until a parent found the switch in system Settings.
enum TalkPermissions {
    static var microphoneGranted: Bool {
        AVAudioApplication.shared.recordPermission == .granted
    }

    /// Nobody has answered the microphone question yet, so asking still shows the prompt.
    static var microphoneNotAskedYet: Bool {
        AVAudioApplication.shared.recordPermission == .undetermined
    }

    static var speechGranted: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized
    }

    static var speechNotAskedYet: Bool {
        SFSpeechRecognizer.authorizationStatus() == .notDetermined
    }

    /// What Talk needs for `engine` without prompting.
    static func isGranted(for engine: TalkModelSettings.Engine) -> Bool {
        switch engine {
        case .live: microphoneGranted
        case .appleIntelligence: microphoneGranted && speechGranted
        }
    }

    /// Parent-facing. Shows the system prompt the first time.
    @discardableResult
    static func requestMicrophone() async -> Bool {
        await withCheckedContinuation { cont in
            AVAudioApplication.requestRecordPermission { allowed in
                cont.resume(returning: allowed)
            }
        }
    }

    /// Parent-facing. Only the on-device model needs this.
    @discardableResult
    static func requestSpeech() async -> Bool {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
    }

    /// Asks for everything `engine` needs that hasn't been answered yet.
    static func request(for engine: TalkModelSettings.Engine) async {
        if microphoneNotAskedYet {
            await requestMicrophone()
        }
        if engine == .appleIntelligence, speechNotAskedYet {
            await requestSpeech()
        }
    }
}
