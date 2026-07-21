import SwiftUI
import UIKit

struct OokoCameraView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var photoStore: PhotoStore

    @StateObject private var camera = CameraController()
    @State private var showingGallery = false
    @State private var errorMessage: String?

    @State private var flyImage: UIImage?
    @State private var flyWidth: CGFloat = 0
    @State private var flyHeight: CGFloat = 0
    @State private var flyCenter: CGPoint = .zero
    @State private var flyCornerRadius: CGFloat = 0
    @State private var flyBorderWidth: CGFloat = 0
    @State private var isCaptureAnimating = false
    @State private var canvasSize: CGSize = .zero
    @State private var thumbnailFrame: CGRect = .zero
    @State private var flyTask: Task<Void, Never>?

    private let thumbnailSize: CGFloat = 70
    private let thumbCorner: CGFloat = 18

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                CameraPreview(
                    session: camera.session,
                    onAttachPreviewLayer: { layer in
                        camera.attachPreviewLayer(layer)
                    },
                    onHardwareCapture: {
                        guard !isCaptureAnimating else { return }
                        capture()
                    },
                    onTapToFocus: { devicePoint in
                        camera.focus(at: devicePoint)
                    }
                )
                .ignoresSafeArea()

                cameraChrome

                if let flyImage {
                    Image(uiImage: flyImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: flyWidth, height: flyHeight)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: flyCornerRadius))
                        .overlay {
                            RoundedRectangle(cornerRadius: flyCornerRadius)
                                .stroke(OokoTheme.foam, lineWidth: flyBorderWidth)
                        }
                        .shadow(
                            color: .black.opacity(flyBorderWidth > 0 ? 0.35 : 0),
                            radius: 18,
                            y: 10
                        )
                        .position(flyCenter)
                        .allowsHitTesting(false)
                }
            }
            .background(Color.black)
            .coordinateSpace(name: "cameraRoot")
            .onAppear {
                canvasSize = geometry.size
                camera.start()
                OrientationLock.setLandscapeAllowed(true)
            }
            .onChange(of: geometry.size) { _, newSize in
                canvasSize = newSize
            }
            .onPreferenceChange(GalleryThumbnailFrameKey.self) { thumbnailFrame = $0 }
            .onDisappear {
                flyTask?.cancel()
                flyTask = nil
                camera.stop()
                OrientationLock.setLandscapeAllowed(false)
            }
        }
        .onChange(of: showingGallery) { _, showing in
            if showing {
                camera.stop()
                // Photos stays portrait even when opened from Camera.
                OrientationLock.setLandscapeAllowed(false)
            } else {
                camera.start()
                OrientationLock.setLandscapeAllowed(true)
            }
        }
        .fullScreenCover(isPresented: $showingGallery) {
            NavigationStack {
                GalleryView()
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                showingGallery = false
                            } label: {
                                Label("Camera", systemImage: "camera.fill")
                            }
                        }
                    }
            }
            .tint(OokoTheme.coral)
        }
        .alert(
            "Camera problem",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var cameraChrome: some View {
        VStack {
            HStack {
                chromeButton(
                    systemImage: "chevron.left",
                    accessibilityLabel: "Back"
                ) {
                    dismiss()
                }

                Spacer().allowsHitTesting(false)

                if camera.isTorchAvailable {
                    torchButton
                } else {
                    Color.clear.frame(width: 54, height: 54 + OokoTheme.toyDepth)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, OokoTheme.screenMargin)
            .padding(.top, 8)

            Spacer().allowsHitTesting(false)

            HStack(alignment: .center) {
                galleryButton

                Spacer().allowsHitTesting(false)

                captureButton

                Spacer().allowsHitTesting(false)

                flipCameraButton
            }
            .padding(.horizontal, OokoTheme.screenMargin)
            .padding(.bottom, 18)
            .padding(.top, 36)
            .background {
                // Keep a dark fade so the viewfinder stays readable; Soft Reef
                // lives on the controls, not a colored scrubber over the lens.
                LinearGradient(
                    colors: [.clear, .black.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
    }

    private var galleryButton: some View {
        Button {
            showingGallery = true
        } label: {
            ZStack {
                SoftReefToyTile(
                    fill: OokoTheme.foam,
                    depth: OokoTheme.foamDeep,
                    cornerRadius: thumbCorner
                )

                if !isCaptureAnimating {
                    if
                        let latest = photoStore.photos.first,
                        let thumbnail = photoStore.thumbnail(for: latest)
                    {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                            .padding(5)
                            .clipShape(RoundedRectangle(cornerRadius: thumbCorner - 4, style: .continuous))
                            .offset(y: -OokoTheme.toyDepth * 0.35)
                    } else {
                        Image(systemName: "photo.on.rectangle")
                            .font(.title2.bold())
                            .foregroundStyle(OokoTheme.aqua)
                            .offset(y: -OokoTheme.toyDepth * 0.35)
                    }
                }
            }
            .frame(width: thumbnailSize, height: thumbnailSize + OokoTheme.toyDepth)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: GalleryThumbnailFrameKey.self,
                        value: proxy.frame(in: .named("cameraRoot"))
                    )
                }
            }
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel("Open My Photos")
        .accessibilityHint("Shows photos saved privately in Ooko")
    }

    private var captureButton: some View {
        Button(action: capture) {
            SoftReefShutter(isBusy: camera.isCapturing)
        }
        .buttonStyle(SoftReefPressStyle())
        .disabled(camera.state != .ready || camera.isCapturing || isCaptureAnimating)
        .opacity(camera.state == .ready && !isCaptureAnimating ? 1 : 0.55)
        .accessibilityLabel("Take photo")
        .accessibilityHint("Saves immediately, then flies into My Photos")
    }

    private var torchButton: some View {
        Button {
            camera.toggleTorch()
        } label: {
            ZStack {
                SoftReefToyCircle(
                    fill: camera.isTorchOn ? OokoTheme.sun : OokoTheme.foam,
                    depth: camera.isTorchOn ? OokoTheme.sunDeep : OokoTheme.foamDeep
                )

                Image(systemName: camera.isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                    .font(.title3.bold())
                    .foregroundStyle(OokoTheme.reefInk)
                    .offset(y: -1)
            }
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel(camera.isTorchOn ? "Turn off flashlight" : "Turn on flashlight")
        .accessibilityAddTraits(camera.isTorchOn ? .isSelected : [])
    }

    private var flipCameraButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            camera.flipCamera()
        } label: {
            ZStack {
                SoftReefToyCircle(
                    fill: OokoTheme.foam,
                    depth: OokoTheme.foamDeep,
                    diameter: thumbnailSize
                )

                Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                    .font(.title2.bold())
                    .foregroundStyle(OokoTheme.reefInk)
                    .offset(y: -1)
            }
            .frame(width: thumbnailSize, height: thumbnailSize + OokoTheme.toyDepth)
        }
        .buttonStyle(SoftReefPressStyle())
        .disabled(camera.state != .ready || camera.isCapturing || isCaptureAnimating)
        .opacity(camera.state == .ready && !isCaptureAnimating ? 1 : 0.55)
        .accessibilityLabel(
            camera.isFrontCamera ? "Switch to back camera" : "Switch to selfie camera"
        )
    }

    private func chromeButton(
        systemImage: String,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                SoftReefToyCircle(fill: OokoTheme.foam, depth: OokoTheme.foamDeep)

                Image(systemName: systemImage)
                    .font(systemImage == "chevron.left" ? .body.weight(.bold) : .title3.bold())
                    .foregroundStyle(OokoTheme.reefInk)
                    .offset(y: -1)
            }
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel(accessibilityLabel)
    }

    private func capture() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        camera.capture { result in
            switch result {
            case .success(let image):
                do {
                    try photoStore.save(image: image)
                    playCaptureAnimation(image)
                } catch {
                    errorMessage = error.localizedDescription
                }

            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
    }

    private func playCaptureAnimation(_ image: UIImage) {
        flyTask?.cancel()

        let size: CGSize = {
            if canvasSize != .zero { return canvasSize }
            if let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first
            {
                return scene.screen.bounds.size
            }
            return CGSize(width: 393, height: 852)
        }()
        let thumb = resolvedThumbnailFrame(in: size)

        isCaptureAnimating = true
        flyImage = image

        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            flyWidth = size.width
            flyHeight = size.height
            flyCenter = CGPoint(x: size.width / 2, y: size.height / 2)
            flyCornerRadius = 0
            flyBorderWidth = 0
        }

        // Total choreography ~0.76s after freeze so the next shot is ready within 1s.
        flyTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 40_000_000)
            guard !Task.isCancelled else { return }

            withAnimation(.easeOut(duration: 0.16)) {
                flyWidth = size.width * 0.8
                flyHeight = size.height * 0.8
                flyCornerRadius = 28
                flyBorderWidth = 8
            }

            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }

            withAnimation(.easeIn(duration: 0.52)) {
                flyWidth = thumb.width
                flyHeight = thumb.height
                flyCenter = CGPoint(x: thumb.midX, y: thumb.midY)
                flyCornerRadius = thumbCorner
                flyBorderWidth = 4
            }

            try? await Task.sleep(nanoseconds: 540_000_000)
            guard !Task.isCancelled else { return }

            flyImage = nil
            isCaptureAnimating = false
            flyTask = nil
        }
    }

    private func resolvedThumbnailFrame(in canvas: CGSize) -> CGRect {
        if thumbnailFrame.width > 0, thumbnailFrame.height > 0 {
            return thumbnailFrame
        }

        return CGRect(
            x: OokoTheme.screenMargin,
            y: canvas.height - 18 - thumbnailSize,
            width: thumbnailSize,
            height: thumbnailSize
        )
    }
}

private struct GalleryThumbnailFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 {
            value = next
        }
    }
}
