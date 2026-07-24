import AVFoundation
import Foundation

/// Streams 16 kHz mono Int16 PCM chunks for Gemini Live input.
@MainActor
final class GeminiLiveMicCapture {
    enum Failure: Error, Equatable {
        case permissionDenied
        case audioSetupFailed
        case notPrepared
    }

    private let audioEngine = AVAudioEngine()
    private let listeningGate = ListeningGate()
    private let chunkSink = PCMChunkSink()
    private var tapInstalled = false
    private var targetFormat: AVAudioFormat?
    private(set) var isPrepared = false
    private(set) var isStreaming = false

    /// Invoked from the audio tap thread — keep work light (e.g. enqueue WS send).
    var onPCMChunk: ((Data) -> Void)? {
        didSet { chunkSink.handler = onPCMChunk }
    }

    func prepare() async throws {
        if isPrepared { return }

        guard await Self.requestMicPermission() else {
            throw Failure.permissionDenied
        }

        guard let target = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        ) else {
            throw Failure.audioSetupFailed
        }
        targetFormat = target

        try configureSession()
        try installTap(target: target)
        audioEngine.prepare()
        try audioEngine.start()
        listeningGate.isOpen = false
        isPrepared = true
    }

    func startStreaming() throws {
        guard isPrepared else { throw Failure.notPrepared }
        if !audioEngine.isRunning {
            audioEngine.prepare()
            try audioEngine.start()
        }
        listeningGate.isOpen = true
        isStreaming = true
    }

    func stopStreaming() {
        listeningGate.isOpen = false
        isStreaming = false
    }

    func teardown() {
        stopStreaming()
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        onPCMChunk = nil
        chunkSink.handler = nil
        isPrepared = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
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

    private func installTap(target: AVAudioFormat) throws {
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }

        let converter = TalkAudioBufferConverter()
        let gate = listeningGate
        let sink = chunkSink
        let input = audioEngine.inputNode
        let micFormat = input.outputFormat(forBus: 0)

        input.installTap(onBus: 0, bufferSize: 2048, format: micFormat) { buffer, _ in
            guard gate.isOpen else { return }
            guard let converted = try? converter.convert(buffer, to: target) else { return }
            guard let channel = converted.int16ChannelData?[0] else { return }
            let byteCount = Int(converted.frameLength) * MemoryLayout<Int16>.size
            let data = Data(bytes: channel, count: byteCount)
            guard !data.isEmpty else { return }
            sink.handler?(data)
        }
        tapInstalled = true
    }

    private static func requestMicPermission() async -> Bool {
        await withCheckedContinuation { cont in
            AVAudioApplication.requestRecordPermission { allowed in
                cont.resume(returning: allowed)
            }
        }
    }
}

private final class ListeningGate: @unchecked Sendable {
    var isOpen = false
}

private final class PCMChunkSink: @unchecked Sendable {
    var handler: ((Data) -> Void)?
}
