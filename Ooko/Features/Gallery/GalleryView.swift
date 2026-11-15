import SwiftUI

struct GalleryView: View {
    @EnvironmentObject private var photoStore: PhotoStore
    @EnvironmentObject private var parentGate: ParentGate
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPhoto: OokoPhoto?
    @State private var showingTrash = false
    /// Trash is a parent screen: the ⋯ menu asks the parent gate first.
    @State private var askingParentGate = false
    @State private var showingMore = false
    @State private var gridWidth: CGFloat = 0
    @Environment(\.kidControls) private var kid

    var body: some View {
        ZStack {
            OokoTheme.pool.ignoresSafeArea()

            VStack(spacing: 0) {
                photosChrome

                Text("My Photos")
                    .ookoFont(34, weight: .bold, relativeTo: .largeTitle)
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
                        LazyVGrid(columns: PhotoGridColumns.columns(forWidth: gridWidth), spacing: 10) {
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
                    .onGeometryChange(for: CGFloat.self) { $0.size.width - 24 } action: { gridWidth = $0 }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("More", isPresented: $showingMore, titleVisibility: .hidden) {
            Button("Trash") {
                askingParentGate = true
            }
            Button("Cancel", role: .cancel) {}
        }
        .parentGate(isPresented: $askingParentGate) {
            showingTrash = true
        }
        .navigationDestination(isPresented: $showingTrash) {
            TrashView()
        }
        .onChange(of: showingTrash) { _, showing in
            if !showing { parentGate.lock() }
        }
        .onChange(of: parentGate.isUnlocked) { _, unlocked in
            if !unlocked { showingTrash = false }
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
                diameter: kid.back,
                font: .system(size: KidControlSize.backIcon(for: kid.back), weight: .bold),
                accessibilityLabel: "Back"
            ) {
                dismiss()
            }

            Spacer(minLength: 0)

            SoftReefChromeIconButton(
                systemImage: "ellipsis",
                diameter: kid.standard,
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
                .ookoFont(28, weight: .bold, relativeTo: .title)
                .foregroundStyle(OokoTheme.reefInk)
            Text("Go take a picture for Ooko!")
                .ookoFont(17, weight: .semibold, relativeTo: .headline)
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

/// Photo grids: 3 columns on phones; more on wide screens (iPad, iPhone Duo inner display)
/// so thumbnails stay roughly kid-thumb sized instead of ballooning.
enum PhotoGridColumns {
    static let spacing: CGFloat = 10
    private static let targetCell: CGFloat = 160
    private static let minimumCount = 3

    static func count(forWidth width: CGFloat) -> Int {
        guard width > 0 else { return minimumCount }
        return max(minimumCount, Int((width + spacing) / (targetCell + spacing)))
    }

    static func columns(forWidth width: CGFloat) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing), count: count(forWidth: width))
    }
}
