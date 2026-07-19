import SwiftUI

struct GalleryView: View {
    @EnvironmentObject private var photoStore: PhotoStore
    @State private var selectedPhoto: OokoPhoto?

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        ZStack {
            OokoTheme.sand.ignoresSafeArea()

            if photoStore.photos.isEmpty {
                VStack(spacing: 18) {
                    OokoFace(size: 92)
                    Text("No photos yet")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(OokoTheme.ink)
                    Text("Go take a picture for Ooko!")
                        .font(.headline)
                        .foregroundStyle(OokoTheme.ink.opacity(0.62))
                }
                .multilineTextAlignment(.center)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(photoStore.photos) { photo in
                            Button {
                                selectedPhoto = photo
                            } label: {
                                PhotoThumbnail(photo: photo)
                            }
                            .buttonStyle(PressableGalleryButtonStyle())
                            .accessibilityLabel(
                                "Photo from \(photo.capturedAt.formatted(date: .abbreviated, time: .shortened))"
                            )
                        }
                    }
                    .padding(12)
                }
            }
        }
        .navigationTitle("My Photos")
        .navigationBarTitleDisplayMode(.large)
        .toolbar(.visible, for: .navigationBar)
        .fullScreenCover(item: $selectedPhoto) { photo in
            PhotoDetailView(photo: photo) {
                selectedPhoto = nil
            }
        }
    }
}

private struct PhotoThumbnail: View {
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
                    .foregroundStyle(OokoTheme.ocean)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(OokoTheme.foam)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .stroke(.white.opacity(0.72), lineWidth: 2)
        }
    }
}

private struct PressableGalleryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
