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
    @Published private(set) var isMacroEnabled = false
    @Published private(set) var isMacroSupported = false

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
    private var supportsVirtualMacro = false
    private var macroSupported = false
    private var macroEnabled = false
    private var wideAngleDevice: AVCaptureDevice?
    private var ultraWideDevice: AVCaptureDevice?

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
            self.session.stopRunning()
        }
    }

    /// Hook the live preview so RotationCoordinator can keep preview + capture upright.
    func attachPreviewLayer(_ previewLayer: AVCaptureVideoPreviewLayer) {
        self.previewLayer = previewLayer
        installRotationCoordinatorIfPossible()
    }

    func setMacroEnabled(_ enabled: Bool) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.macroSupported else { return }
            guard enabled != self.macroEnabled else { return }

            do {
                if self.supportsVirtualMacro {
                    try self.applyVirtualMacro(enabled)
                } else {
                    try self.applyUltraWideMacro(enabled)
                }

                self.macroEnabled = enabled
                DispatchQueue.main.async {
                    self.isMacroEnabled = enabled
                }
            } catch {
                // Macro toggle is best-effort.
            }
        }
    }

    func toggleMacro() {
        setMacroEnabled(!isMacroEnabled)
    }

    private func installRotationCoordinatorOnMain() {
        DispatchQueue.main.async { [weak self] in
            self?.installRotationCoordinatorIfPossible()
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

        let camera = try Self.preferredBackCamera()
        wideAngleDevice = AVCaptureDevice.default(
            .builtInWideAngleCamera,
            for: .video,
            position: .back
        )
        ultraWideDevice = AVCaptureDevice.default(
            .builtInUltraWideCamera,
            for: .video,
            position: .back
        )

        supportsVirtualMacro =
            camera.deviceType == .builtInDualWideCamera
            || camera.deviceType == .builtInTripleCamera
        macroSupported = supportsVirtualMacro || ultraWideDevice != nil
        macroEnabled = false

        try configureDeviceDefaults(camera)

        let input = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(input) else {
            throw CameraError.cannotAddInput
        }
        session.addInput(input)
        currentInput = input
        videoDevice = camera
        observeSubjectAreaChanges(for: camera)

        if supportsVirtualMacro {
            try applyVirtualMacro(false, on: camera)
        }

        guard session.canAddOutput(photoOutput) else {
            throw CameraError.cannotAddOutput
        }
        session.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .balanced
        isConfigured = true

        let supported = macroSupported
        DispatchQueue.main.async { [weak self] in
            self?.isMacroSupported = supported
            self?.isMacroEnabled = false
        }
    }

    private static func preferredBackCamera() throws -> AVCaptureDevice {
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

    private func applyVirtualMacro(_ enabled: Bool, on device: AVCaptureDevice? = nil) throws {
        guard let device = device ?? videoDevice else { return }

        let wideZoom = Self.wideAngleZoomFactor(for: device)

        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }

        if enabled {
            // Apple's macro-control pattern: engage the ultra-wide lens, lock onto
            // it, then restore ~1× framing so close subjects can focus without the
            // preview jumping to a 0.5× fisheye view.
            device.videoZoomFactor = device.minAvailableVideoZoomFactor
            if device.activePrimaryConstituentDeviceSwitchingBehavior != .unsupported {
                device.setPrimaryConstituentDeviceSwitchingBehavior(
                    .locked,
                    restrictedSwitchingBehaviorConditions: []
                )
            }
            device.videoZoomFactor = wideZoom
        } else {
            if device.activePrimaryConstituentDeviceSwitchingBehavior != .unsupported {
                device.setPrimaryConstituentDeviceSwitchingBehavior(
                    .auto,
                    restrictedSwitchingBehaviorConditions: []
                )
            }
            device.videoZoomFactor = wideZoom
        }
    }

    /// Zoom factor for the virtual device's wide-angle (≈1×) constituent.
    private static func wideAngleZoomFactor(for device: AVCaptureDevice) -> CGFloat {
        let wideZoom = device.virtualDeviceSwitchOverVideoZoomFactors.first
            .map { CGFloat(truncating: $0) }
            ?? max(1.0, device.minAvailableVideoZoomFactor)
        return min(
            max(wideZoom, device.minAvailableVideoZoomFactor),
            device.maxAvailableVideoZoomFactor
        )
    }

    private func applyUltraWideMacro(_ enabled: Bool) throws {
        let target = enabled ? ultraWideDevice : (wideAngleDevice ?? videoDevice)
        guard let target else { return }
        guard target.uniqueID != videoDevice?.uniqueID else { return }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if let currentInput {
            session.removeInput(currentInput)
        }

        try configureDeviceDefaults(target)
        let input = try AVCaptureDeviceInput(device: target)
        guard session.canAddInput(input) else {
            throw CameraError.cannotAddInput
        }
        session.addInput(input)
        currentInput = input
        videoDevice = target
        observeSubjectAreaChanges(for: target)

        // Force RotationCoordinator to rebind to the new device.
        rotationBoundDeviceID = nil
        installRotationCoordinatorOnMain()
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
