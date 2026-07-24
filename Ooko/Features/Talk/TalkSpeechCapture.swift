import AVFoundation
import Foundation
import Speech

/// Tap-to-talk capture using iOS 26 `SpeechAnalyzer` + `DictationTranscriber` + `SpeechDetector`.
///
/// On Talk enter we install the speech stack and keep the mic engine ready.
/// Listening only flips a gate so the mic feels instant.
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
    private(set) var speechDetected = false

    /// Called whenever live transcript text changes.
    var onLiveTextChange: ((String) -> Void)?
    /// Voice-activity updates from `SpeechDetector` (true = speech, false = pause/silence).
    var onSpeechDetectedChange: ((Bool) -> Void)?

    var liveText: String { finalizedText + volatileText }

    private let audioEngine = AVAudioEngine()
    /// Shared with the audio tap thread — only flip the bool; never touch UI from the tap.
    private let listeningGate = ListeningGate()
    private var transcriber: DictationTranscriber?
    private var speechDetector: SpeechDetector?
    private var analyzer: SpeechAnalyzer?
    private var inputBuilder: AsyncStream<AnalyzerInput>.Continuation?
    private var analyzerFormat: AVAudioFormat?
    private var resultsTask: Task<Void, Never>?
    private var detectorTask: Task<Void, Never>?
    private var reservedLocale: Locale?
    private var tapInstalled = false

    /// Permissions, speech assets, analyzer, and a prepared mic — call when entering Talk.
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

        let detector = SpeechDetector(
            detectionOptions: .init(sensitivityLevel: .medium),
            reportResults: true
        )
        self.speechDetector = detector

        try await ensureModelInstalled(for: transcriber, locale: locale)
        if try await AssetInventory.reserve(locale: locale) {
            reservedLocale = locale
        }

        let modules: [any SpeechModule] = [transcriber, detector]
        let analyzer = SpeechAnalyzer(modules: modules)
        self.analyzer = analyzer

        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules) else {
            throw Failure.audioSetupFailed
        }
        analyzerFormat = format

        try await analyzer.prepareToAnalyze(in: format)
        try configureAudioSession()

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

        detectorTask = Task { [weak self] in
            guard let self else { return }
            do {
                for try await result in detector.results {
                    let speaking = result.speechDetected
                    if self.speechDetected != speaking {
                        self.speechDetected = speaking
                        self.onSpeechDetectedChange?(speaking)
                    }
                }
            } catch {
                // Stream ends on teardown.
            }
        }

        do {
            try await analyzer.start(inputSequence: sequence)
            try installMicrophoneTap(builder: builder, target: format)
            audioEngine.prepare()
            try audioEngine.start()
            listeningGate.isOpen = false
        } catch {
            await teardown()
            throw Failure.audioSetupFailed
        }

        isPrepared = true
    }

    /// Synchronous — flips the gate so the already-running mic feeds the analyzer.
    func startListening() throws {
        guard isPrepared, inputBuilder != nil else {
            throw Failure.notPrepared
        }
        guard !isListening else { return }

        finalizedText = ""
        volatileText = ""
        speechDetected = false
        onLiveTextChange?(liveText)

        if !audioEngine.isRunning {
            audioEngine.prepare()
            try audioEngine.start()
        }

        listeningGate.isOpen = true
        isListening = true
    }

    /// Stops feeding the analyzer (engine stays hot) and returns the transcript.
    @discardableResult
    func stopListening() async -> String {
        guard isListening else {
            return liveText.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        listeningGate.isOpen = false
        isListening = false
        speechDetected = false

        try? await analyzer?.finalize(through: nil)
        try? await Task.sleep(for: .milliseconds(60))

        return liveText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func teardown() async {
        listeningGate.isOpen = false
        isListening = false
        speechDetected = false

        if audioEngine.isRunning {
            audioEngine.stop()
        }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }

        inputBuilder?.finish()
        inputBuilder = nil

        await analyzer?.cancelAndFinishNow()
        resultsTask?.cancel()
        resultsTask = nil
        detectorTask?.cancel()
        detectorTask = nil
        analyzer = nil
        transcriber = nil
        speechDetector = nil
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

    private func installMicrophoneTap(
        builder: AsyncStream<AnalyzerInput>.Continuation,
        target: AVAudioFormat
    ) throws {
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }

        let converter = TalkAudioBufferConverter()
        let gate = listeningGate
        let input = audioEngine.inputNode
        let micFormat = input.outputFormat(forBus: 0)

        input.installTap(onBus: 0, bufferSize: 2048, format: micFormat) { buffer, _ in
            guard gate.isOpen else { return }
            guard let converted = try? converter.convert(buffer, to: target) else { return }
            builder.yield(AnalyzerInput(buffer: converted))
        }
        tapInstalled = true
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

/// Tiny bool box shared with the audio tap thread.
private final class ListeningGate: @unchecked Sendable {
    var isOpen = false
}
