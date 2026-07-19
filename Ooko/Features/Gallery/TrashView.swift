import SwiftUI

struct TrashView: View {
    @EnvironmentObject private var photoStore: PhotoStore
    @State private var selectedTrash: TrashedPhoto?

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        ZStack {
            OokoTheme.sand.ignoresSafeArea()

            if photoStore.trashedPhotos.isEmpty {
                VStack(spacing: 18) {
                    Image(systemName: "trash")
                        .font(.system(size: 48, weight: .semibold))
                        .foregroundStyle(OokoTheme.ocean)
                    Text("Trash is empty")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(OokoTheme.ink)
                    Text("Deleted photos stay here for \(PhotoStore.trashRetentionDays) days.")
                        .font(.headline)
                        .foregroundStyle(OokoTheme.ink.opacity(0.62))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Clears automatically after \(PhotoStore.trashRetentionDays) days.")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(OokoTheme.ink.opacity(0.62))
                            .padding(.horizontal, 4)

                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(photoStore.trashedPhotos) { item in
                                Button {
                                    selectedTrash = item
                                } label: {
                                    PhotoThumbnail(photo: item.asPhoto)
                                }
                                .buttonStyle(PressableGalleryButtonStyle())
                                .accessibilityLabel(
                                    "Deleted photo from \(item.capturedAt.formatted(date: .abbreviated, time: .shortened))"
                                )
                            }
                        }
                    }
                    .padding(12)
                }
            }
        }
        .navigationTitle("Trash")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            try? photoStore.purgeExpiredTrash()
        }
        .fullScreenCover(item: $selectedTrash) { item in
            PhotoDetailView(
                photo: item.asPhoto,
                mode: .trash,
                trashedPhoto: item
            ) {
                selectedTrash = nil
            }
        }
    }
}
