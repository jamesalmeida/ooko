import SwiftUI
import UIKit

struct OokoCameraView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var photoStore: PhotoStore

    @StateObject private var camera = CameraController()
    @State private var frozenImage: UIImage?
    @State private var showingGallery = false
    @State private var errorMessage: String?

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                CameraPreview(session: camera.session)
                    .ignoresSafeArea()

                if let frozenImage {
                    Image(uiImage: frozenImage)
                        .resizable()
                        .scaledToFill()
                        .frame(
                            width: geometry.size.width * 0.8,
                            height: geometry.size.height * 0.8
                        )
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 28))
                        .overlay {
                            RoundedRectangle(cornerRadius: 28)
                                .stroke(.white, lineWidth: 8)
                        }
                        .shadow(color: .black.opacity(0.38), radius: 24, y: 12)
                        .transition(
                            .asymmetric(
                                insertion: .identity,
                                removal: .move(edge: .bottom)
                                    .combined(with: .opacity)
                            )
                        )
                        .allowsHitTesting(false)
                }

                cameraChrome
            }
            .background(Color.black)
        }
        .onAppear { camera.start() }
        .onDisappear { camera.stop() }
        .onChange(of: showingGallery) { _, showing in
            if showing {
                camera.stop()
            } else {
                camera.start()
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
            .tint(OokoTheme.deepOcean)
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
                    systemImage: "xmark",
                    accessibilityLabel: "Close camera"
                ) {
                    dismiss()
                }

                Spacer()

                HStack(spacing: 8) {
                    Text("🐙")
                        .font(.title2)
                    Text("Ooko Camera")
                        .font(.headline.weight(.bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 15)
                .frame(height: 50)
                .background(.ultraThinMaterial, in: Capsule())

                Spacer()

                Color.clear.frame(width: 54, height: 54)
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)

            Spacer()

            HStack(alignment: .center) {
                galleryButton

                Spacer()

                captureButton

                Spacer()

                Color.clear.frame(width: 70, height: 70)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
            .padding(.top, 36)
            .background {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.64)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            }
        }
    }

    private var galleryButton: some View {
        Button {
            showingGallery = true
        } label: {
            Group {
                if
                    let latest = photoStore.photos.first,
                    let thumbnail = photoStore.thumbnail(for: latest)
                {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo.on.rectangle")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.ultraThinMaterial)
                }
            }
            .frame(width: 70, height: 70)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(.white.opacity(0.9), lineWidth: 3)
            }
        }
        .buttonStyle(CameraPressStyle())
        .accessibilityLabel("Open My Photos")
        .accessibilityHint("Shows photos saved privately in Ooko")
    }

    private var captureButton: some View {
        Button(action: capture) {
            ZStack {
                Circle()
                    .stroke(.white, lineWidth: 7)
                    .frame(width: 88, height: 88)
                Circle()
                    .fill(OokoTheme.coral)
                    .frame(width: 68, height: 68)

                if camera.isCapturing {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 27, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
        .buttonStyle(CameraPressStyle())
        .disabled(camera.state != .ready || camera.isCapturing)
        .opacity(camera.state == .ready ? 1 : 0.55)
        .accessibilityLabel("Take photo")
        .accessibilityHint("Saves immediately, then returns to the live camera")
    }

    private func chromeButton(
        systemImage: String,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.bold())
                .foregroundStyle(.white)
                .frame(width: 54, height: 54)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(CameraPressStyle())
        .accessibilityLabel(accessibilityLabel)
    }

    private func capture() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        camera.capture(rotationAngle: CameraRotation.currentAngle) { result in
            switch result {
            case .success(let image):
                do {
                    try photoStore.save(image: image)
                    showFrozenFrame(image)
                } catch {
                    errorMessage = error.localizedDescription
                }

            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
    }

    private func showFrozenFrame(_ image: UIImage) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            frozenImage = image
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            withAnimation(.easeIn(duration: 0.45)) {
                frozenImage = nil
            }
        }
    }
}

private struct CameraPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.91 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
