import SwiftUI

struct GalleryView: View {
    @EnvironmentObject private var photoStore: PhotoStore
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPhoto: OokoPhoto?
    @State private var showingTrash = false
    @State private var showingMore = false

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    private let chromeSize: CGFloat = 54

    var body: some View {
        ZStack {
            OokoTheme.pool.ignoresSafeArea()

            VStack(spacing: 0) {
                photosChrome

                Text("My Photos")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(OokoTheme.reefInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, OokoTheme.screenMargin)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                    .accessibilityAddTraits(.isHeader)

                if photoStore.photos.isEmpty {
                    Spacer(minLength: 0)
                    emptyState
                    Spacer(minLength: 0)
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(photoStore.photos) { photo in
                                Button {
                                    selectedPhoto = photo
                                } label: {
                                    PhotoThumbnail(photo: photo)
                                }
                                .buttonStyle(SoftReefPressStyle())
                                .accessibilityLabel(
                                    "Photo from \(photo.capturedAt.formatted(date: .abbreviated, time: .shortened))"
                                )
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 20)
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("More", isPresented: $showingMore, titleVisibility: .hidden) {
            Button("Trash") {
                showingTrash = true
            }
            Button("Cancel", role: .cancel) {}
        }
        .navigationDestination(isPresented: $showingTrash) {
            TrashView()
        }
        .fullScreenCover(item: $selectedPhoto) { photo in
            PhotoDetailView(photo: photo, mode: .library) {
                selectedPhoto = nil
            }
        }
    }

    private var photosChrome: some View {
        HStack(spacing: 12) {
            SoftReefChromeIconButton(
                systemImage: "chevron.left",
                diameter: chromeSize,
                font: .body.weight(.bold),
                accessibilityLabel: "Back"
            ) {
                dismiss()
            }

            Spacer(minLength: 0)

            SoftReefChromeIconButton(
                systemImage: "ellipsis",
                diameter: chromeSize,
                font: .body.weight(.bold),
                accessibilityLabel: "More"
            ) {
                showingMore = true
            }
        }
        .padding(.horizontal, OokoTheme.screenMargin)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            OokoFace(size: 92)
            Text("No photos yet")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(OokoTheme.reefInk)
            Text("Go take a picture for Ooko!")
                .font(.headline)
                .foregroundStyle(OokoTheme.reefInk.opacity(0.62))
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, OokoTheme.screenMargin)
    }
}

struct PhotoThumbnail: View {
    @EnvironmentObject private var photoStore: PhotoStore
    let photo: OokoPhoto

    var body: some View {
        Group {
            if let image = photoStore.thumbnail(for: photo) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .font(.largeTitle)
                    .foregroundStyle(OokoTheme.aqua)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(OokoTheme.foam)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .stroke(OokoTheme.foam.opacity(0.9), lineWidth: 2)
        }
        .shadow(color: .black.opacity(0.08), radius: 6, y: 3)
    }
}
