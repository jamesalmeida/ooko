import SwiftUI

struct TrashView: View {
    @EnvironmentObject private var photoStore: PhotoStore
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTrash: TrashedPhoto?
    @State private var gridWidth: CGFloat = 0

    var body: some View {
        ZStack {
            OokoTheme.pool.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    SoftReefChromeIconButton(
                        systemImage: "chevron.left",
                        diameter: OokoTheme.backButtonSize,
                        font: .system(size: OokoTheme.backIconSize, weight: .bold),
                        accessibilityLabel: "Back"
                    ) {
                        dismiss()
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, OokoTheme.screenMargin)
                .padding(.top, 8)
                .padding(.bottom, 4)

                Text("Trash")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(OokoTheme.reefInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, OokoTheme.screenMargin)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                    .accessibilityAddTraits(.isHeader)

                if photoStore.trashedPhotos.isEmpty {
                    Spacer(minLength: 0)
                    VStack(spacing: 18) {
                        Image(systemName: "trash")
                            .font(.system(size: 48, weight: .semibold))
                            .foregroundStyle(OokoTheme.aqua)
                        Text("Trash is empty")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(OokoTheme.reefInk)
                        Text("Deleted photos stay here for \(PhotoStore.trashRetentionDays) days.")
                            .font(.headline)
                            .foregroundStyle(OokoTheme.reefInk.opacity(0.62))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                    Spacer(minLength: 0)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Clears automatically after \(PhotoStore.trashRetentionDays) days.")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(OokoTheme.reefInk.opacity(0.62))
                                .padding(.horizontal, 4)

                            LazyVGrid(columns: PhotoGridColumns.columns(forWidth: gridWidth), spacing: 10) {
                                ForEach(photoStore.trashedPhotos) { item in
                                    Button {
                                        selectedTrash = item
                                    } label: {
                                        PhotoThumbnail(photo: item.asPhoto)
                                    }
                                    .buttonStyle(SoftReefPressStyle())
                                    .accessibilityLabel(
                                        "Deleted photo from \(item.capturedAt.formatted(date: .abbreviated, time: .shortened))"
                                    )
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 20)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width - 24 } action: { gridWidth = $0 }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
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
