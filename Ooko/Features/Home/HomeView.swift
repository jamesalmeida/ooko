import AVFoundation
import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var photoStore: PhotoStore
    @State private var showingCamera = false
    @State private var alertMessage: String?
    @State private var savedPulse = false

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [
                        OokoTheme.sand,
                        OokoTheme.ocean.opacity(0.14),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                VStack(spacing: 26) {
                    OokoFace(size: 104)

                    VStack(spacing: 6) {
                        Text(savedPulse ? "Nice photo!" : "What do you see?")
                            .font(.system(size: 31, weight: .bold, design: .rounded))
                            .foregroundStyle(OokoTheme.ink)
                            .contentTransition(.numericText())
                        Text("Ooko is ready to explore with you.")
                            .font(.headline)
                            .foregroundStyle(OokoTheme.ink.opacity(0.62))
                    }
                    .multilineTextAlignment(.center)

                    Button(action: openCamera) {
                        VStack(spacing: 12) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 48, weight: .semibold))
                            Text("Take a Photo")
                                .font(.title2.bold())
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 176)
                        .background(
                            OokoTheme.ocean,
                            in: RoundedRectangle(cornerRadius: 36)
                        )
                        .shadow(
                            color: OokoTheme.deepOcean.opacity(0.22),
                            radius: 18,
                            y: 10
                        )
                    }
                    .buttonStyle(PressableButtonStyle())
                    .accessibilityHint("Opens the camera")

                    NavigationLink {
                        GalleryView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.title2)
                            Text("My Photos")
                                .font(.title3.bold())
                            Spacer()
                            Text("\(photoStore.photos.count)")
                                .font(.headline.monospacedDigit())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(OokoTheme.ocean.opacity(0.12), in: Capsule())
                            Image(systemName: "chevron.right")
                                .font(.headline)
                        }
                        .foregroundStyle(OokoTheme.ink)
                        .padding(.horizontal, 22)
                        .frame(maxWidth: .infinity)
                        .frame(height: 70)
                        .background(
                            OokoTheme.foam,
                            in: RoundedRectangle(cornerRadius: 26)
                        )
                    }
                    .buttonStyle(PressableButtonStyle())

                    Text("Photos stay private on this phone.")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(OokoTheme.ink.opacity(0.52))
                        .padding(.top, 2)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 24)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker { image in
                do {
                    try photoStore.save(image: image)
                    showingCamera = false
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                        savedPulse = true
                    }
                    Task {
                        try? await Task.sleep(for: .seconds(1.6))
                        await MainActor.run {
                            withAnimation { savedPulse = false }
                        }
                    }
                } catch {
                    showingCamera = false
                    alertMessage = error.localizedDescription
                }
            } onCancel: {
                showingCamera = false
            }
            .ignoresSafeArea()
        }
        .alert(
            "Camera unavailable",
            isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )
        ) {
            Button("OK") { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private func openCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            alertMessage = "Use Ooko on an iPhone with a camera. The camera is not available in this Simulator."
            return
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            showingCamera = true

        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { allowed in
                Task { @MainActor in
                    if allowed {
                        showingCamera = true
                    } else {
                        alertMessage = "A parent can allow Camera access in Settings."
                    }
                }
            }

        case .denied, .restricted:
            alertMessage = "A parent can allow Camera access in Settings."

        @unknown default:
            alertMessage = "The camera is not available right now."
        }
    }
}

private struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
