import AVFoundation
import SwiftUI

struct ParentSetupView: View {
    let onComplete: () -> Void
    @State private var showingCameraHelp = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [OokoTheme.sand, OokoTheme.ocean.opacity(0.18)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
                    OokoFace(size: 112)

                    VStack(spacing: 10) {
                        Text("Meet Ooko")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .foregroundStyle(OokoTheme.ink)

                        Text("A private camera made for little explorers.")
                            .font(.title3.weight(.medium))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(OokoTheme.ink.opacity(0.72))
                    }

                    VStack(alignment: .leading, spacing: 18) {
                        setupRow(
                            icon: "lock.shield.fill",
                            title: "Photos stay in Ooko",
                            detail: "Nothing goes to the phone’s camera roll unless you tap Save to Photos. Nothing is sent anywhere."
                        )
                        setupRow(
                            icon: "camera.fill",
                            title: "Camera only",
                            detail: "Ooko asks for camera access when your child takes their first photo."
                        )
                        setupRow(
                            icon: "hand.raised.fill",
                            title: "Turn on Guided Access",
                            detail: "In Settings → Accessibility → Guided Access, turn it on. Then triple-click the side button while Ooko is open."
                        )
                    }
                    .padding(22)
                    .background(OokoTheme.foam, in: RoundedRectangle(cornerRadius: 28))

                    Button(action: completeSetup) {
                        Label("Set up Ooko", systemImage: "checkmark")
                            .font(.title3.bold())
                            .frame(maxWidth: .infinity)
                            .frame(height: 62)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(OokoTheme.ocean)
                    .accessibilityHint("Finishes parent setup and opens Ooko")
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 28)
            }
        }
        .alert("Camera access needed", isPresented: $showingCameraHelp) {
            Button("OK") {}
        } message: {
            Text("A parent can allow Camera access in Settings, then reopen Ooko.")
        }
    }

    private func setupRow(
        icon: String,
        title: String,
        detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(OokoTheme.deepOcean)
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(OokoTheme.ink)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(OokoTheme.ink.opacity(0.68))
            }
        }
    }

    private func completeSetup() {
        // Simulator has no camera; allow UI testing to continue.
        guard AVCaptureDevice.default(for: .video) != nil else {
            onComplete()
            return
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            onComplete()

        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { allowed in
                Task { @MainActor in
                    if allowed {
                        onComplete()
                    } else {
                        showingCameraHelp = true
                    }
                }
            }

        case .denied, .restricted:
            showingCameraHelp = true

        @unknown default:
            showingCameraHelp = true
        }
    }
}
