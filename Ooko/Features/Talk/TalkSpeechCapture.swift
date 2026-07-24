import AVFoundation
import Foundation
import Speech

/// Hold-to-talk capture using iOS 26 `SpeechAnalyzer` + `DictationTranscriber`.
/// Tuned with `atypicalSpeech` for kid voices.
@MainActor
final class TalkSpeechCapture {
    enum Failure: Error, Equatable {
        case permissionDenied
        case localeNotSupported
        case assetUnavailable
        case audioSetupFailed
    }

    private(set) var finalizedText = ""
    private(set) var volatileText = ""
    private(set) var isListening = false

    var liveText: String { finalizedText + volatileText }

    private let audioEngine = AVAudioEngine()
    private var transcriber: DictationTranscriber?
    private var analyzer: SpeechAnalyzer?
    private var inputBuilder: AsyncStream<AnalyzerInput>.Continuation?
    private var analyzerFormat: AVAudioFormat?
    private var resultsTask: Task<Void, Never>?

    func start() async throws {
        guard !isListening else { return }
        finalizedText = ""
        volatileText = ""

        guard await Self.requestSpeechPermission(), await Self.requestMicPermission() else {
            throw Failure.permissionDenied
        }

        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: .current) else {
            throw Failure.localeNotSupported
        }

        let transcriber = DictationTranscriber(
            locale: locale,
            contentHints: [.atypicalSpeech, .farField, .shortForm],
            transcriptionOptions: [.punctuation],
            reportingOptions: [.volatileResults, .frequentFinalization],
            attributeOptions: []
        )
        self.transcriber = transcriber

        try await ensureModelInstalled(for: transcriber, locale: locale)
        _ = try await AssetInventory.reserve(locale: locale)

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw Failure.audioSetupFailed
        }
        self.analyzerFormat = format

        resultsTask = Task { [weak self] in
            guard let self else { return }
            do {
                for try await result in transcriber.results {
                    let piece = String(result.text.characters)
                    if result.isFinal {
                        self.finalizedText += piece
                        self.volatileText = ""
                    } else {
                        self.volatileText = piece
                    }
                }
            } catch {
                // Stream ends when capture stops / cancels.
            }
        }

        let (sequence, builder) = AsyncStream<AnalyzerInput>.makeStream()
        inputBuilder = builder

        do {
            try await analyzer.start(inputSequence: sequence)
            try configureAudioSession()
            try startMicrophone(builder: builder, target: format)
        } catch {
            await abort()
            throw Failure.audioSetupFailed
        }

        isListening = true
    }

    /// Stops the mic and returns the best transcript so far.
    @discardableResult
    func stop() async -> String {
        guard isListening || inputBuilder != nil else {
            return liveText.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)

        inputBuilder?.finish()
        inputBuilder = nil

        try? await analyzer?.finalizeAndFinishThroughEndOfInput()

        // Brief pause so final results can land.
        try? await Task.sleep(for: .milliseconds(180))

        resultsTask?.cancel()
        resultsTask = nil
        analyzer = nil
        transcriber = nil
        analyzerFormat = nil
        isListening = false

        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        return liveText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func abort() async {
        _ = await stop()
        finalizedText = ""
        volatileText = ""
    }

    private func ensureModelInstalled(for transcriber: DictationTranscriber, locale: Locale) async throws {
        let installed = await Set(DictationTranscriber.installedLocales.map { $0.identifier(.bcp47) })
        if installed.contains(locale.identifier(.bcp47)) { return }

        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }

        let nowInstalled = await Set(DictationTranscriber.installedLocales.map { $0.identifier(.bcp47) })
        if !nowInstalled.contains(locale.identifier(.bcp47)) {
            throw Failure.assetUnavailable
        }
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .spokenAudio,
            options: [.defaultToSpeaker, .duckOthers]
        )
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    private func startMicrophone(
        builder: AsyncStream<AnalyzerInput>.Continuation,
        target: AVAudioFormat
    ) throws {
        let converter = TalkAudioBufferConverter()
        let input = audioEngine.inputNode
        let micFormat = input.outputFormat(forBus: 0)

        input.installTap(onBus: 0, bufferSize: 4096, format: micFormat) { buffer, _ in
            guard let converted = try? converter.convert(buffer, to: target) else { return }
            builder.yield(AnalyzerInput(buffer: converted))
        }

        audioEngine.prepare()
        try audioEngine.start()
    }

    private static func requestSpeechPermission() async -> Bool {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
    }

    private static func requestMicPermission() async -> Bool {
        await withCheckedContinuation { cont in
            AVAudioApplication.requestRecordPermission { allowed in
                cont.resume(returning: allowed)
            }
        }
    }
}
