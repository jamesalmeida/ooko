import SwiftUI

struct PhotoDetailView: View {
    @EnvironmentObject private var photoStore: PhotoStore
    let photo: OokoPhoto
    let onClose: () -> Void

    @State private var confirmingDelete = false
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

                Button {
                    confirmingDelete = true
                } label: {
                    Image(systemName: "trash")
                        .font(.title2.bold())
                        .frame(width: 54, height: 54)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Delete photo")
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
        }
        .alert("Delete this photo?", isPresented: $confirmingDelete) {
            Button("Keep It", role: .cancel) {}
            Button("Delete", role: .destructive) {
                do {
                    try photoStore.delete(photo)
                    onClose()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        } message: {
            Text("This removes the photo from Ooko. It cannot be undone.")
        }
        .alert(
            "Couldn’t delete photo",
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
}
