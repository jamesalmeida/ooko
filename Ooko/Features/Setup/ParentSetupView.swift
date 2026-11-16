import AVFoundation
import SwiftUI

struct ParentSetupView: View {
    let onComplete: () -> Void
    @EnvironmentObject private var cloudSync: CloudSync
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

                        Text("A private camera, drawing pad and octopus friend for little explorers.")
                            .font(.title3.weight(.medium))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(OokoTheme.ink.opacity(0.72))
                    }

                    VStack(alignment: .leading, spacing: 18) {
                        setupRow(
                            icon: "lock.shield.fill",
                            title: "Photos stay in Ooko",
                            detail: "Photos and drawings stay on this device. Nothing goes to the camera roll unless you tap Save to Photos, and nothing goes to iCloud unless you turn on sync."
                        )
                        setupRow(
                            icon: "camera.fill",
                            title: "Camera and microphone",
                            detail: "Ooko asks for both now, while you’re here, so your child never has to answer the question."
                        )
                        setupRow(
                            icon: "bubble.left.and.bubble.right.fill",
                            title: "Talking with Ooko",
                            detail: "Your child holds a button to talk. With a cloud voice, what they say while holding it is sent to that service for a reply. Conversations are saved on this phone as text for you to read. Change the voice, or turn saving off, in Settings: tap your kid’s circle on the home screen, then hold the gear."
                        )
                        setupRow(
                            icon: "hand.raised.fill",
                            title: "Turn on Guided Access",
                            detail: "In Settings → Accessibility → Guided Access, turn it on. Then triple-click the side button while Ooko is open."
                        )
                    }
                    .padding(22)
                    .background(OokoTheme.foam, in: RoundedRectangle(cornerRadius: 28))

                    Toggle(isOn: Binding(
                        get: { cloudSync.isEnabled },
                        set: { cloudSync.setEnabled($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Sync with iCloud")
                                .font(.headline)
                                .foregroundStyle(OokoTheme.ink)
                            Text("Already use Ooko on another device? Turn this on to bring your kids, their photos and their drawings here. It uses your own iCloud. You can change it later in Settings.")
                                .font(.subheadline)
                                .foregroundStyle(OokoTheme.ink.opacity(0.68))
                        }
                    }
                    .tint(OokoTheme.ocean)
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
            finishAfterMicrophone()
            return
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            finishAfterMicrophone()

        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { allowed in
                Task { @MainActor in
                    if allowed {
                        finishAfterMicrophone()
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

    /// Ask for the microphone while a parent is here. Setup finishes either
    /// way: without it Talk shows its calm "ask a grown-up" state and a parent
    /// can allow it later in Settings.
    private func finishAfterMicrophone() {
        Task { @MainActor in
            await TalkPermissions.request(for: TalkModelSettings.selected.engine)
            onComplete()
        }
    }
}
