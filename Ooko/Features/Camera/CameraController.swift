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

    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(
        label: "com.gsv.ooko.camera-session",
        qos: .userInitiated
    )
    private let photoOutput = AVCapturePhotoOutput()
    private var isConfigured = false
    private var captureCompletion: ((Result<UIImage, Error>) -> Void)?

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
                    return
                }
                self.session.startRunning()
                self.updateState(.ready)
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

    func capture(
        rotationAngle: CGFloat,
        completion: @escaping (Result<UIImage, Error>) -> Void
    ) {
        guard state == .ready, !isCapturing else { return }
        isCapturing = true
        captureCompletion = completion

        sessionQueue.async { [weak self] in
            guard let self else { return }

            if let connection = self.photoOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(rotationAngle) {
                connection.videoRotationAngle = rotationAngle
            }

            let settings = AVCapturePhotoSettings()
            settings.photoQualityPrioritization = .quality
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    private func configureSession() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        session.sessionPreset = .photo

        guard let camera = AVCaptureDevice.default(
            .builtInWideAngleCamera,
            for: .video,
            position: .back
        ) else {
            throw CameraError.cameraUnavailable
        }

        let input = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(input) else {
            throw CameraError.cannotAddInput
        }
        session.addInput(input)

        guard session.canAddOutput(photoOutput) else {
            throw CameraError.cannotAddOutput
        }
        session.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .quality
        isConfigured = true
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
