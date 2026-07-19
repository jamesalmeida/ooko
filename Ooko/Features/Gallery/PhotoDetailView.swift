import SwiftUI

struct PhotoDetailView: View {
    enum Mode {
        case library
        case trash
    }

    @EnvironmentObject private var photoStore: PhotoStore
    let photo: OokoPhoto
    var mode: Mode = .library
    var trashedPhoto: TrashedPhoto?
    let onClose: () -> Void

    @State private var errorMessage: String?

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
            HStack {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.title2.bold())
                        .frame(width: 54, height: 54)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Close photo")

                Spacer()

                if mode == .trash {
                    Button(action: restoreFromTrash) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.title2.bold())
                            .frame(width: 54, height: 54)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel("Put back in My Photos")
                }

                Button(action: primaryTrashAction) {
                    Image(systemName: mode == .trash ? "trash.fill" : "trash")
                        .font(.title2.bold())
                        .frame(width: 54, height: 54)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel(
                    mode == .trash ? "Delete forever" : "Move to Trash"
                )
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
        }
        .alert(
            "Couldn’t update photo",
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

    private func primaryTrashAction() {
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
        do {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            try photoStore.restore(trashedPhoto)
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
