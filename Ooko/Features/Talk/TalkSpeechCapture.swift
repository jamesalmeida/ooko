import AVFoundation
import Foundation
import Speech

/// Hold-to-talk capture using iOS 26 `SpeechAnalyzer` + `DictationTranscriber`.
/// Heavy setup runs in `prepare()` when entering Talk so each hold only starts the mic.
@MainActor
final class TalkSpeechCapture {
    enum Failure: Error, Equatable {
        case permissionDenied
        case localeNotSupported
        case assetUnavailable
        case audioSetupFailed
        case notPrepared
    }

    private(set) var finalizedText = ""
    private(set) var volatileText = ""
    private(set) var isListening = false
    private(set) var isPrepared = false

    /// Called whenever live transcript text changes.
    var onLiveTextChange: ((String) -> Void)?

    var liveText: String { finalizedText + volatileText }

    private let audioEngine = AVAudioEngine()
    private var transcriber: DictationTranscriber?
    private var analyzer: SpeechAnalyzer?
    private var inputBuilder: AsyncStream<AnalyzerInput>.Continuation?
    private var analyzerFormat: AVAudioFormat?
    private var resultsTask: Task<Void, Never>?
    private var reservedLocale: Locale?

    /// Permissions, speech assets, analyzer — call when entering Talk.
    func prepare() async throws {
        if isPrepared { return }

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
        if try await AssetInventory.reserve(locale: locale) {
            reservedLocale = locale
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer

        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw Failure.audioSetupFailed
        }
        analyzerFormat = format

        try await analyzer.prepareToAnalyze(in: format)
        try configureAudioSession()

        // Keep an open input stream for the whole Talk visit so hold only starts the mic.
        let (sequence, builder) = AsyncStream<AnalyzerInput>.makeStream()
        inputBuilder = builder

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
                    self.onLiveTextChange?(self.liveText)
                }
            } catch {
                // Stream ends on teardown.
            }
        }

        do {
            try await analyzer.start(inputSequence: sequence)
        } catch {
            await teardown()
            throw Failure.audioSetupFailed
        }

        isPrepared = true
    }

    func startListening() throws {
        guard isPrepared, let format = analyzerFormat, let builder = inputBuilder else {
            throw Failure.notPrepared
        }
        guard !isListening else { return }

        finalizedText = ""
        volatileText = ""
        onLiveTextChange?(liveText)

        try startMicrophone(builder: builder, target: format)
        isListening = true
    }

    /// Stops the mic, finalizes buffered audio, returns transcript.
    @discardableResult
    func stopListening() async -> String {
        guard isListening else {
            return liveText.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        isListening = false

        try? await analyzer?.finalize(through: nil)

        // Brief pause so final results can land on the open stream.
        try? await Task.sleep(for: .milliseconds(100))

        return liveText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func teardown() async {
        if isListening {
            if audioEngine.isRunning {
                audioEngine.stop()
            }
            audioEngine.inputNode.removeTap(onBus: 0)
            isListening = false
        }

        inputBuilder?.finish()
        inputBuilder = nil

        await analyzer?.cancelAndFinishNow()
        resultsTask?.cancel()
        resultsTask = nil
        analyzer = nil
        transcriber = nil
        analyzerFormat = nil

        if let reservedLocale {
            _ = await AssetInventory.release(reservedLocale: reservedLocale)
            self.reservedLocale = nil
        }

        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        isPrepared = false
        finalizedText = ""
        volatileText = ""
        onLiveTextChange?("")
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
        // Capture only locals — tap runs on a real-time audio thread.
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
