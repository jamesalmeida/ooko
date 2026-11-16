import AVFoundation
import UIKit

final class CameraController: NSObject, ObservableObject {
    enum State: Equatable {
        case idle
        case configuring
        case ready
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var isCapturing = false
    @Published private(set) var captureRotationAngle: CGFloat = 90
    @Published private(set) var isFrontCamera = false
    @Published private(set) var isTorchOn = false
    @Published private(set) var isTorchAvailable = false

    let session = AVCaptureSession()

    private(set) var videoDevice: AVCaptureDevice?

    private let sessionQueue = DispatchQueue(
        label: "com.gsv.ooko.camera-session",
        qos: .userInitiated
    )
    private let photoOutput = AVCapturePhotoOutput()
    private var isConfigured = false
    private var captureCompletion: ((Result<UIImage, Error>) -> Void)?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservations = [NSKeyValueObservation]()
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var rotationBoundDeviceID: String?
    private var subjectAreaObserver: NSObjectProtocol?
    private var currentInput: AVCaptureDeviceInput?
    private var cameraPosition: AVCaptureDevice.Position = .back
    /// The camera the session opens with (front for a profile selfie).
    private let startPosition: AVCaptureDevice.Position
    private var torchOn = false
    /// The light can come and go (it reads unavailable before the session runs,
    /// or while the phone is hot), so the button follows the device.
    private var torchAvailabilityObservation: NSKeyValueObservation?

    init(position: AVCaptureDevice.Position = .back) {
        startPosition = position
        _isFrontCamera = Published(initialValue: position == .front)
        super.init()
    }

    func start() {
        updateState(.configuring)

        sessionQueue.async { [weak self] in
            guard let self else { return }
            do {
                if !self.isConfigured {
                    try self.configureSession()
                }
                guard !self.session.isRunning else {
                    self.updateState(.ready)
                    self.installRotationCoordinatorOnMain()
                    return
                }
                self.session.startRunning()
                self.updateState(.ready)
                self.installRotationCoordinatorOnMain()
            } catch {
                self.updateState(.failed(error.localizedDescription))
            }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.setTorchEnabledLocked(false)
            self.session.stopRunning()
        }
    }

    /// Hook the live preview so RotationCoordinator can keep preview + capture upright.
    func attachPreviewLayer(_ previewLayer: AVCaptureVideoPreviewLayer) {
        self.previewLayer = previewLayer
        installRotationCoordinatorIfPossible()
        applyPreviewMirroring()
    }

    func toggleTorch() {
        setTorchEnabled(!isTorchOn)
    }

    func setTorchEnabled(_ enabled: Bool) {
        sessionQueue.async { [weak self] in
            self?.setTorchEnabledLocked(enabled)
        }
    }

    func flipCamera() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let next: AVCaptureDevice.Position = self.cameraPosition == .back ? .front : .back
            do {
                try self.switchToCamera(position: next)
            } catch {
                // Flip is best-effort.
            }
        }
    }

    private func setTorchEnabledLocked(_ enabled: Bool) {
        guard let device = videoDevice else { return }
        guard device.hasTorch, device.isTorchAvailable else {
            torchOn = false
            publishTorchState(on: false, available: false)
            return
        }

        do {
            try device.lockForConfiguration()
            if enabled {
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else if device.torchMode != .off {
                device.torchMode = .off
            }
            device.unlockForConfiguration()
            torchOn = enabled
            publishTorchState(on: enabled, available: true)
        } catch {
            torchOn = false
            publishTorchState(on: false, available: device.hasTorch && device.isTorchAvailable)
        }
    }

    private func observeTorchAvailability(for device: AVCaptureDevice) {
        torchAvailabilityObservation = device.observe(
            \.isTorchAvailable,
            options: [.new]
        ) { [weak self] device, _ in
            let available = device.hasTorch && device.isTorchAvailable
            DispatchQueue.main.async {
                guard let self, self.videoDevice === device else { return }
                self.isTorchAvailable = available
                if !available { self.isTorchOn = false }
            }
        }
    }

    private func publishTorchState(on: Bool, available: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.isTorchOn = on
            self?.isTorchAvailable = available
        }
    }

    private func installRotationCoordinatorOnMain() {
        DispatchQueue.main.async { [weak self] in
            self?.installRotationCoordinatorIfPossible()
            self?.applyPreviewMirroring()
        }
    }

    private func installRotationCoordinatorIfPossible() {
        assert(Thread.isMainThread)
        guard let previewLayer, let device = videoDevice else { return }

        if rotationCoordinator != nil,
           rotationBoundDeviceID == device.uniqueID,
           self.previewLayer === previewLayer {
            return
        }

        rotationObservations = []
        let coordinator = AVCaptureDevice.RotationCoordinator(
            device: device,
            previewLayer: previewLayer
        )
        rotationCoordinator = coordinator
        rotationBoundDeviceID = device.uniqueID

        let previewObservation = coordinator.observe(
            \.videoRotationAngleForHorizonLevelPreview,
            options: [.initial, .new]
        ) { [weak previewLayer] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            guard
                let connection = previewLayer?.connection,
                connection.isVideoRotationAngleSupported(angle)
            else { return }
            connection.videoRotationAngle = angle
        }

        let captureObservation = coordinator.observe(
            \.videoRotationAngleForHorizonLevelCapture,
            options: [.initial, .new]
        ) { [weak self] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelCapture
            DispatchQueue.main.async {
                self?.captureRotationAngle = angle
            }
        }

        rotationObservations = [previewObservation, captureObservation]
        captureRotationAngle = coordinator.videoRotationAngleForHorizonLevelCapture
    }

    private func applyPreviewMirroring() {
        assert(Thread.isMainThread)
        guard let connection = previewLayer?.connection else { return }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = isFrontCamera
        }
    }

    func focus(at devicePoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoDevice else { return }

            do {
                try device.lockForConfiguration()

                if device.isFocusPointOfInterestSupported,
                   device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = devicePoint
                    device.focusMode = .autoFocus
                }

                if device.isExposurePointOfInterestSupported,
                   device.isExposureModeSupported(.autoExpose) {
                    device.exposurePointOfInterest = devicePoint
                    device.exposureMode = .autoExpose
                }

                device.isSubjectAreaChangeMonitoringEnabled = true
                device.unlockForConfiguration()
            } catch {
                // Focus is best-effort; ignore lock failures.
            }
        }
    }

    func capture(completion: @escaping (Result<UIImage, Error>) -> Void) {
        guard state == .ready, !isCapturing else { return }
        isCapturing = true
        captureCompletion = completion

        let rotationAngle = captureRotationAngle

        sessionQueue.async { [weak self] in
            guard let self else { return }

            if let connection = self.photoOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(rotationAngle) {
                connection.videoRotationAngle = rotationAngle
            }

            let settings = AVCapturePhotoSettings()
            // Balanced keeps shutter snappy for kids; .quality added noticeable lag.
            settings.photoQualityPrioritization = .balanced
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    private func configureSession() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        session.sessionPreset = .photo

        let camera = try Self.camera(for: startPosition)
        cameraPosition = startPosition
        try configureDeviceDefaults(camera)

        let input = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(input) else {
            throw CameraError.cannotAddInput
        }
        session.addInput(input)
        currentInput = input
        videoDevice = camera
        observeSubjectAreaChanges(for: camera)
        observeTorchAvailability(for: camera)

        guard session.canAddOutput(photoOutput) else {
            throw CameraError.cannotAddOutput
        }
        session.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .balanced
        isConfigured = true

        let torchAvailable = camera.hasTorch && camera.isTorchAvailable
        let front = startPosition == .front
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isFrontCamera = front
            self.isTorchOn = false
            self.isTorchAvailable = torchAvailable
            self.applyPreviewMirroring()
        }
    }

    private func switchToCamera(position: AVCaptureDevice.Position) throws {
        guard position != cameraPosition else { return }

        setTorchEnabledLocked(false)

        let camera = try Self.camera(for: position)

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if let currentInput {
            session.removeInput(currentInput)
        }

        try configureDeviceDefaults(camera)
        let input = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(input) else {
            throw CameraError.cannotAddInput
        }
        session.addInput(input)
        currentInput = input
        videoDevice = camera
        cameraPosition = position
        observeSubjectAreaChanges(for: camera)
        observeTorchAvailability(for: camera)

        // Force RotationCoordinator to rebind to the new device.
        rotationBoundDeviceID = nil

        let torchAvailable = camera.hasTorch && camera.isTorchAvailable
        let front = position == .front
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isFrontCamera = front
            self.isTorchOn = false
            self.isTorchAvailable = torchAvailable
            self.installRotationCoordinatorIfPossible()
            self.applyPreviewMirroring()
        }
    }

    private static func camera(for position: AVCaptureDevice.Position) throws -> AVCaptureDevice {
        if position == .front {
            if let front = AVCaptureDevice.default(
                .builtInWideAngleCamera,
                for: .video,
                position: .front
            ) {
                return front
            }
            throw CameraError.cameraUnavailable
        }

        if let triple = AVCaptureDevice.default(
            .builtInTripleCamera,
            for: .video,
            position: .back
        ) {
            return triple
        }
        if let dualWide = AVCaptureDevice.default(
            .builtInDualWideCamera,
            for: .video,
            position: .back
        ) {
            return dualWide
        }
        if let wide = AVCaptureDevice.default(
            .builtInWideAngleCamera,
            for: .video,
            position: .back
        ) {
            return wide
        }
        throw CameraError.cameraUnavailable
    }

    private func configureDeviceDefaults(_ camera: AVCaptureDevice) throws {
        try camera.lockForConfiguration()
        if camera.isFocusModeSupported(.continuousAutoFocus) {
            camera.focusMode = .continuousAutoFocus
        }
        if camera.isExposureModeSupported(.continuousAutoExposure) {
            camera.exposureMode = .continuousAutoExposure
        }
        camera.isSubjectAreaChangeMonitoringEnabled = true
        camera.unlockForConfiguration()
    }

    private func observeSubjectAreaChanges(for device: AVCaptureDevice) {
        if let subjectAreaObserver {
            NotificationCenter.default.removeObserver(subjectAreaObserver)
        }

        subjectAreaObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureDevice.subjectAreaDidChangeNotification,
            object: device,
            queue: nil
        ) { [weak self] _ in
            self?.sessionQueue.async {
                guard let device = self?.videoDevice else { return }
                do {
                    try device.lockForConfiguration()
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                    device.unlockForConfiguration()
                } catch {
                    // Best-effort reset.
                }
            }
        }
    }

    private func updateState(_ state: State) {
        DispatchQueue.main.async { [weak self] in
            self?.state = state
        }
    }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let result: Result<UIImage, Error>

        if let error {
            result = .failure(error)
        } else if
            let data = photo.fileDataRepresentation(),
            let image = UIImage(data: data)
        {
            result = .success(image)
        } else {
            result = .failure(CameraError.imageUnavailable)
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isCapturing = false
            let completion = self.captureCompletion
            self.captureCompletion = nil
            completion?(result)
        }
    }
}

enum CameraError: LocalizedError {
    case cameraUnavailable
    case cannotAddInput
    case cannotAddOutput
    case imageUnavailable

    var errorDescription: String? {
        switch self {
        case .cameraUnavailable:
            "Ooko can’t find this iPhone’s camera."
        case .cannotAddInput, .cannotAddOutput:
            "Ooko couldn’t start the camera."
        case .imageUnavailable:
            "Ooko couldn’t capture that photo."
        }
    }
}
