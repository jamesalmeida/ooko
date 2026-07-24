import AVFoundation
import Foundation

/// Plays Gemini Live native audio (24 kHz mono 16-bit PCM LE → float engine).
@MainActor
final class GeminiLivePCMPlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var format: AVAudioFormat?
    private var isStarted = false
    private var pendingBuffers = 0
    private var framesQueued: Int64 = 0
    private var framesPlayed: Int64 = 0

    var onPlaybackIdle: (() -> Void)?
    /// 0…1 estimate of how much queued audio has finished playing.
    var onPlaybackProgress: ((Double) -> Void)?

    func prepare() throws {
        if format == nil {
            guard let fmt = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1) else {
                throw Failure.badFormat
            }
            format = fmt
        }

        if player.engine == nil {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
        }

        try configureSession()
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
        isStarted = true
    }

    func enqueuePCM(_ data: Data) {
        guard !data.isEmpty, let format else { return }
        do {
            if !isStarted {
                try prepare()
            }
        } catch {
            return
        }

        let frameCount = data.count / MemoryLayout<Int16>.size
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount))
        else { return }

        buffer.frameLength = AVAudioFrameCount(frameCount)
        guard let dst = buffer.floatChannelData?[0] else { return }

        data.withUnsafeBytes { raw in
            guard let src = raw.bindMemory(to: Int16.self).baseAddress else { return }
            for i in 0..<frameCount {
                dst[i] = Float(src[i]) / Float(Int16.max)
            }
        }

        framesQueued += Int64(frameCount)
        pendingBuffers += 1
        if !player.isPlaying {
            player.play()
        }
        let framesInBuffer = Int64(frameCount)
        player.scheduleBuffer(buffer) { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.framesPlayed += framesInBuffer
                self.pendingBuffers = max(0, self.pendingBuffers - 1)
                self.emitProgress()
                if self.pendingBuffers == 0 {
                    self.onPlaybackProgress?(1)
                    self.onPlaybackIdle?()
                }
            }
        }
        emitProgress()
    }

    func stop() {
        player.stop()
        pendingBuffers = 0
        framesQueued = 0
        framesPlayed = 0
        onPlaybackProgress?(0)
    }

    func teardown() {
        stop()
        if engine.isRunning {
            engine.stop()
        }
        isStarted = false
    }

    var isBusy: Bool { pendingBuffers > 0 || player.isPlaying }

    private func emitProgress() {
        guard framesQueued > 0 else {
            onPlaybackProgress?(0)
            return
        }
        let progress = min(1, Double(framesPlayed) / Double(framesQueued))
        onPlaybackProgress?(progress)
    }

    private func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .voiceChat,
            options: [.defaultToSpeaker, .duckOthers]
        )
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    enum Failure: Error {
        case badFormat
    }
}
