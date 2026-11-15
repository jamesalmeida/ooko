import AVFoundation
import Foundation

/// Shared Talk audio session: speakerphone by default, AirPods/headphones when connected.
enum TalkAudioSession {
    static func activateForTalk() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .voiceChat,
            options: [
                .allowBluetoothHFP,
                .allowBluetoothA2DP,
                .duckOthers,
            ]
        )
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        try preferExternalOutputOrSpeaker(session)
    }

    /// Output only. Used when the microphone isn't allowed: a record-capable
    /// session could make iOS show the microphone prompt to a child.
    static func activateForPlayback() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Built-in speaker when nothing else is plugged in; clear override for AirPods/headphones.
    static func preferExternalOutputOrSpeaker(
        _ session: AVAudioSession = .sharedInstance()
    ) throws {
        if hasExternalOutput(session) {
            try session.overrideOutputAudioPort(.none)
        } else {
            try session.overrideOutputAudioPort(.speaker)
        }
    }

    static func hasExternalOutput(
        _ session: AVAudioSession = .sharedInstance()
    ) -> Bool {
        session.currentRoute.outputs.contains { port in
            switch port.portType {
            case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .carAudio:
                true
            default:
                false
            }
        }
    }
}
