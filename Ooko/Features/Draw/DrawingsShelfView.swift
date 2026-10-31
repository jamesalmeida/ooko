import SwiftUI

/// "My Drawings" — saved Draw pages. Tapping one puts it back on the pad.
/// Shown over the pad (not a new screen) so Draw keeps its tool picker and draft.
struct DrawingsShelfView: View {
    @EnvironmentObject private var drawingStore: DrawingStore
    /// Drawing currently on the pad, if it was re-opened from here.
    var editingDrawingID: UUID?
    let onPick: (OokoDrawing) -> Void
    let onClose: () -> Void

    @State private var gridWidth: CGFloat = 0
    @State private var pendingDelete: OokoDrawing?

    private let chromeSize: CGFloat = 54

    var body: some View {
        ZStack {
            OokoTheme.pool.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    SoftReefChromeIconButton(
                        systemImage: "chevron.left",
                        diameter: chromeSize,
                        font: .body.weight(.bold),
                        accessibilityLabel: "Back to drawing",
                        action: onClose
                    )
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, OokoTheme.screenMargin)
                .padding(.top, 8)
                .padding(.bottom, 4)

                Text("My Drawings")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(OokoTheme.reefInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, OokoTheme.screenMargin)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                    .accessibilityAddTraits(.isHeader)

                if drawingStore.drawings.isEmpty {
                    Spacer(minLength: 0)
                    emptyState
                    Spacer(minLength: 0)
                } else {
                    ScrollView {
                        LazyVGrid(columns: PhotoGridColumns.columns(forWidth: gridWidth), spacing: PhotoGridColumns.spacing) {
                            ForEach(drawingStore.drawings) { drawing in
                                Button {
                                    onPick(drawing)
                                } label: {
                                    DrawingThumbnail(
                                        drawing: drawing,
                                        isOnPad: drawing.id == editingDrawingID
                                    )
                                }
                                .buttonStyle(SoftReefPressStyle())
                                .contextMenu {
                                    Button("Delete Drawing", systemImage: "trash", role: .destructive) {
                                        pendingDelete = drawing
                                    }
                                }
                                .accessibilityLabel(
                                    "Drawing from \(drawing.savedAt.formatted(date: .abbreviated, time: .shortened))"
                                )
                                .accessibilityHint("Opens it on the drawing pad")
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 20)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width - 24 } action: { gridWidth = $0 }
                }
            }
        }
        .confirmationDialog(
            "Delete this drawing?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let pendingDelete {
                    try? drawingStore.delete(pendingDelete)
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            OokoFace(size: 92)
            Text("No drawings yet")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(OokoTheme.reefInk)
            Text("Tap the green check to save one!")
                .font(.headline)
                .foregroundStyle(OokoTheme.reefInk.opacity(0.62))
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, OokoTheme.screenMargin)
    }
}

private struct DrawingThumbnail: View {
    @EnvironmentObject private var drawingStore: DrawingStore
    let drawing: OokoDrawing
    var isOnPad = false

    var body: some View {
        Group {
            if let image = drawingStore.thumbnail(for: drawing) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "scribble")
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
                .stroke(isOnPad ? OokoTheme.kelp : OokoTheme.foam.opacity(0.9), lineWidth: isOnPad ? 4 : 2)
        }
        .shadow(color: .black.opacity(0.08), radius: 6, y: 3)
    }
}

/// Draw chrome circle that shows the newest saved drawing — tap to open My Drawings.
struct DrawingsShelfButton: View {
    @EnvironmentObject private var drawingStore: DrawingStore
    let diameter: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                SoftReefToyCircle(
                    fill: OokoTheme.foam,
                    depth: OokoTheme.foamDeep,
                    diameter: diameter
                )

                if
                    let latest = drawingStore.drawings.first,
                    let thumbnail = drawingStore.thumbnail(for: latest)
                {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                        .frame(width: diameter - 10, height: diameter - 10)
                        .clipShape(Circle())
                        .offset(y: -1)
                } else {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(OokoTheme.aqua)
                        .offset(y: -1)
                }
            }
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel("My Drawings")
    }
}
