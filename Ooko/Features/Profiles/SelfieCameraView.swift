import AVFoundation
import SwiftUI
import UIKit

/// Takes a kid's profile picture: the front camera in a big circle, so they
/// see exactly what their avatar will be. Then keep it, or try again.
/// A parent can flip to the back camera to take it for them.
struct SelfieCameraView: View {
    /// The square, upright picture, or `nil` when they went back without one.
    let onDone: (UIImage?) -> Void

    @Environment(\.kidControls) private var kid
    @StateObject private var camera = CameraController(position: .front)
    @State private var taken: UIImage?

    /// There is a camera and Ooko may use it. The Simulator has none.
    static var isAvailable: Bool {
        guard AVCaptureDevice.default(for: .video) != nil else { return false }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        return status == .authorized || status == .notDetermined
    }

    var body: some View {
        GeometryReader { geo in
            let circle = min(geo.size.width - 48, geo.size.height * 0.62, 560)

            ZStack {
                SoftReefHomeBackground()

                VStack(spacing: 0) {
                    HStack {
                        SoftReefChromeIconButton(
                            systemImage: "chevron.left",
                            diameter: kid.back,
                            font: .system(size: KidControlSize.backIcon(for: kid.back), weight: .bold),
                            accessibilityLabel: "Back"
                        ) {
                            onDone(nil)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, OokoTheme.screenMargin)
                    .padding(.top, 8)

                    Spacer(minLength: 12)

                    ZStack {
                        Circle()
                            .fill(OokoTheme.foamDeep)
                            .offset(y: OokoTheme.toyDepth)

                        if let taken {
                            Image(uiImage: taken)
                                .resizable()
                                .scaledToFill()
                        } else {
                            CameraPreview(
                                session: camera.session,
                                onAttachPreviewLayer: { camera.attachPreviewLayer($0) },
                                onHardwareCapture: { capture() }
                            )
                        }
                    }
                    .frame(width: circle, height: circle)
                    .clipShape(Circle())
                    .overlay {
                        Circle().stroke(OokoTheme.foam, lineWidth: 8)
                    }
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 8)

                    Spacer(minLength: 12)

                    controls
                        .padding(.bottom, 24)
                }
            }
        }
        .onAppear { camera.start() }
        .onDisappear { camera.stop() }
    }

    @ViewBuilder
    private var controls: some View {
        let shutter = max(88, kid.primary)

        if taken != nil {
            HStack(spacing: 40) {
                SoftReefChromeIconButton(
                    systemImage: "arrow.counterclockwise",
                    diameter: kid.standard,
                    font: .system(size: kid.standard * 0.36, weight: .bold),
                    accessibilityLabel: "Take it again"
                ) {
                    taken = nil
                }

                Button {
                    onDone(taken)
                } label: {
                    ZStack {
                        SoftReefToyCircle(fill: OokoTheme.kelp, depth: OokoTheme.kelpDeep, diameter: shutter)
                        Image(systemName: "checkmark")
                            .font(.system(size: shutter * 0.4, weight: .heavy))
                            .foregroundStyle(.white)
                    }
                    .kidHitSlop()
                }
                .buttonStyle(SoftReefPressStyle())
                .accessibilityLabel("Use this picture")
            }
        } else {
            HStack(spacing: 40) {
                Color.clear.frame(width: kid.standard, height: kid.standard)

                Button(action: capture) {
                    SoftReefShutter(isBusy: camera.isCapturing, diameter: shutter)
                        .kidHitSlop()
                }
                .buttonStyle(SoftReefPressStyle())
                .disabled(camera.state != .ready)
                .accessibilityLabel("Take picture")

                SoftReefChromeIconButton(
                    systemImage: "arrow.triangle.2.circlepath.camera.fill",
                    diameter: kid.standard,
                    accessibilityLabel: "Flip camera"
                ) {
                    camera.flipCamera()
                }
            }
        }
    }

    private func capture() {
        guard taken == nil else { return }
        let mirror = camera.isFrontCamera
        camera.capture { result in
            guard case .success(let image) = result else { return }
            // The front preview is a mirror; keep the picture the way they saw it.
            let upright = mirror ? Self.mirrored(image) : image
            taken = ProfileStore.squarePicture(from: upright, side: ProfileStore.pictureSide)
        }
    }

    static func mirrored(_ image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { context in
            context.cgContext.translateBy(x: image.size.width, y: 0)
            context.cgContext.scaleBy(x: -1, y: 1)
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }
}
