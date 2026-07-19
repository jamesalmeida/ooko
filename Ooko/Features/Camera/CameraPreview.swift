import AVFoundation
import AVKit
import SwiftUI
import UIKit

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    var onAttachPreviewLayer: ((AVCaptureVideoPreviewLayer) -> Void)?
    var onHardwareCapture: (() -> Void)?
    var onTapToFocus: ((CGPoint) -> Void)?

    func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView()
        view.previewLayer.session = session
        view.onHardwareCapture = onHardwareCapture
        view.onTapToFocus = onTapToFocus
        view.configureHardwareShutter()
        view.configureTapToFocus()
        return view
    }

    func updateUIView(_ uiView: CameraPreviewView, context: Context) {
        uiView.previewLayer.session = session
        uiView.onHardwareCapture = onHardwareCapture
        uiView.onTapToFocus = onTapToFocus
        onAttachPreviewLayer?(uiView.previewLayer)
    }
}

final class CameraPreviewView: UIView {
    var onHardwareCapture: (() -> Void)?
    var onTapToFocus: ((CGPoint) -> Void)?

    private var captureEventInteraction: UIInteraction?
    private let focusIndicator = UIView(frame: CGRect(x: 0, y: 0, width: 88, height: 88))

    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        previewLayer.videoGravity = .resizeAspectFill
        backgroundColor = .black
        isUserInteractionEnabled = true

        focusIndicator.isUserInteractionEnabled = false
        focusIndicator.layer.borderColor = UIColor.white.cgColor
        focusIndicator.layer.borderWidth = 2.5
        focusIndicator.layer.cornerRadius = 10
        focusIndicator.alpha = 0
        addSubview(focusIndicator)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configureHardwareShutter() {
        guard #available(iOS 17.2, *) else { return }
        guard captureEventInteraction == nil else { return }

        // Single handler: Camera Control, volume down, and volume up (when no
        // secondary handler is registered) all fire this path.
        let interaction = AVCaptureEventInteraction { [weak self] event in
            guard event.phase == .ended else { return }
            self?.onHardwareCapture?()
        }
        interaction.isEnabled = true
        addInteraction(interaction)
        captureEventInteraction = interaction
    }

    func configureTapToFocus() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleFocusTap(_:)))
        addGestureRecognizer(tap)
    }

    @objc private func handleFocusTap(_ gesture: UITapGestureRecognizer) {
        let viewPoint = gesture.location(in: self)
        let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: viewPoint)
        showFocusIndicator(at: viewPoint)
        onTapToFocus?(devicePoint)
    }

    private func showFocusIndicator(at point: CGPoint) {
        focusIndicator.center = point
        focusIndicator.transform = CGAffineTransform(scaleX: 1.35, y: 1.35)
        focusIndicator.alpha = 1

        UIView.animate(
            withDuration: 0.18,
            delay: 0,
            options: [.curveEaseOut]
        ) {
            self.focusIndicator.transform = .identity
        }

        UIView.animate(
            withDuration: 0.25,
            delay: 0.85,
            options: [.curveEaseIn]
        ) {
            self.focusIndicator.alpha = 0
        }
    }
}
