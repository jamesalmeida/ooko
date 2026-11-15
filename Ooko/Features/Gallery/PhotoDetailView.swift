import SwiftUI

struct PhotoDetailView: View {
    enum Mode {
        case library
        case trash
    }

    @EnvironmentObject private var photoStore: PhotoStore
    @Environment(\.kidControls) private var kid
    let photo: OokoPhoto
    var mode: Mode = .library
    var trashedPhoto: TrashedPhoto?
    let onClose: () -> Void

    @State private var errorTitle = "Couldn’t update photo"
    @State private var errorMessage: String?
    @State private var exportState: ExportState = .idle

    private enum ExportState {
        case idle
        case saving
        case saved
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let image = photoStore.image(for: photo) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("Photo taken with Ooko")
            } else {
                ContentUnavailableView(
                    "Photo unavailable",
                    systemImage: "photo.badge.exclamationmark"
                )
                .foregroundStyle(.white)
            }
        }
        .safeAreaInset(edge: .top) {
            HStack(spacing: 12) {
                SoftReefChromeIconButton(
                    systemImage: "xmark",
                    diameter: kid.back,
                    font: .system(size: KidControlSize.backIcon(for: kid.back), weight: .bold),
                    accessibilityLabel: "Close photo",
                    action: onClose
                )

                Spacer(minLength: 0)

                if mode == .library {
                    SoftReefChromeIconButton(
                        systemImage: exportState == .saved ? "checkmark" : "square.and.arrow.down",
                        iconColor: exportState == .saved ? OokoTheme.kelp : OokoTheme.reefInk,
                        accessibilityLabel: exportState == .saved ? "Saved to Photos" : "Save to Photos",
                        action: saveToPhotosLibrary
                    )
                    .disabled(exportState != .idle)
                }

                if mode == .trash {
                    SoftReefChromeIconButton(
                        systemImage: "arrow.uturn.backward",
                        accessibilityLabel: "Put back in My Photos",
                        action: restoreFromTrash
                    )
                }

                SoftReefChromeIconButton(
                    systemImage: mode == .trash ? "trash.fill" : "trash",
                    iconColor: OokoTheme.danger,
                    accessibilityLabel: mode == .trash ? "Delete forever" : "Move to Trash",
                    action: primaryTrashAction
                )
            }
            .padding(.horizontal, OokoTheme.screenMargin)
            .padding(.vertical, 8)
        }
        .alert(
            errorTitle,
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

    private func saveToPhotosLibrary() {
        guard exportState == .idle else { return }
        exportState = .saving
        let url = photoStore.fileURL(for: photo)

        Task {
            let outcome = await PhotoLibraryExport.save(fileURL: url)
            switch outcome {
            case .saved:
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                exportState = .saved
                try? await Task.sleep(for: .seconds(2))
                exportState = .idle
            case .denied:
                exportState = .idle
                errorTitle = "Ooko can’t save to Photos"
                errorMessage = "A grown-up can allow it in Settings › Ooko › Photos."
            case .failed:
                exportState = .idle
                errorTitle = "Couldn’t save to Photos"
                errorMessage = "Please try again."
            }
        }
    }

    private func primaryTrashAction() {
        errorTitle = "Couldn’t update photo"
        switch mode {
        case .library:
            do {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                try photoStore.delete(photo)
                onClose()
            } catch {
                errorMessage = error.localizedDescription
            }

        case .trash:
            guard let trashedPhoto else { return }
            do {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                try photoStore.purge(trashedPhoto)
                onClose()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func restoreFromTrash() {
        guard let trashedPhoto else { return }
        errorTitle = "Couldn’t update photo"
        do {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            try photoStore.restore(trashedPhoto)
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
