import SwiftUI
import UIKit

/// The sums behind the crop screen: how big the picture is drawn, how far it
/// may be dragged, and the square that comes out.
enum AvatarCrop {
    static let largestZoom: CGFloat = 6

    /// The picture's size when it just covers a `side`-wide square.
    static func baseSize(for imageSize: CGSize, side: CGFloat) -> CGSize {
        let fill = max(side / max(imageSize.width, 1), side / max(imageSize.height, 1))
        return CGSize(width: imageSize.width * fill, height: imageSize.height * fill)
    }

    /// `offset` pulled back so the picture still covers the whole circle.
    static func clamped(_ offset: CGSize, zoom: CGFloat, imageSize: CGSize, side: CGFloat) -> CGSize {
        let base = baseSize(for: imageSize, side: side)
        let roomX = max(0, (base.width * zoom - side) / 2)
        let roomY = max(0, (base.height * zoom - side) / 2)
        return CGSize(
            width: min(roomX, max(-roomX, offset.width)),
            height: min(roomY, max(-roomY, offset.height))
        )
    }

    /// The square inside the circle, `outputSide` points wide. `offset` and
    /// `side` are in the crop screen's points.
    static func render(
        _ image: UIImage,
        zoom: CGFloat,
        offset: CGSize,
        side: CGFloat,
        outputSide: CGFloat = ProfileStore.pictureSide
    ) -> UIImage {
        let base = baseSize(for: image.size, side: side)
        let factor = outputSide / side
        let width = base.width * zoom * factor
        let height = base.height * zoom * factor
        let origin = CGPoint(
            x: (outputSide - width) / 2 + offset.width * factor,
            y: (outputSide - height) / 2 + offset.height * factor
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: outputSide, height: outputSide), format: format).image { _ in
            image.draw(in: CGRect(origin: origin, size: CGSize(width: width, height: height)))
        }
    }

    /// A copy no bigger than `longest` on its long side, upright. A 48 MP
    /// photo is far more than a 480-point circle needs.
    static func working(_ image: UIImage, longest: CGFloat = 2048) -> UIImage {
        let long = max(image.size.width, image.size.height)
        guard long > longest || image.imageOrientation != .up else { return image }
        let ratio = min(1, longest / max(long, 1))
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

/// Move and zoom a picture inside the avatar circle before it becomes a kid's
/// profile picture. For parents (Settings), so it looks like iOS, not Soft Reef.
struct AvatarCropView: View {
    /// The cropped square, or `nil` when they cancelled.
    let onDone: (UIImage?) -> Void

    private let image: UIImage
    @State private var zoom: CGFloat = 1
    @State private var zoomAtStart: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var offsetAtStart: CGSize = .zero

    private static var windowInsets: UIEdgeInsets {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }?
            .safeAreaInsets ?? .zero
    }

    init(image: UIImage, onDone: @escaping (UIImage?) -> Void) {
        self.image = AvatarCrop.working(image)
        self.onDone = onDone
    }

    var body: some View {
        GeometryReader { geo in
            // Presented from a Settings row, this screen is laid out edge to
            // edge, so keep the title and buttons clear of the camera cutout
            // and the home indicator by hand.
            let window = Self.windowInsets
            let global = geo.frame(in: .global)
            let topInset = global.minY < 1 ? max(geo.safeAreaInsets.top, window.top) : 0
            let bottomInset = global.maxY > UIScreen.main.bounds.height - 1
                ? max(geo.safeAreaInsets.bottom, window.bottom) : 0
            let side = max(120, min(geo.size.width, geo.size.height - 190 - topInset - bottomInset, 560) - 40)
            let base = AvatarCrop.baseSize(for: image.size, side: side)

            ZStack {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: base.width * zoom, height: base.height * zoom)
                    .offset(offset)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()

                // Everything outside the circle is dimmed.
                Color.black.opacity(0.6)
                    .mask {
                        Rectangle()
                            .overlay {
                                Circle()
                                    .frame(width: side, height: side)
                                    .blendMode(.destinationOut)
                            }
                            .compositingGroup()
                    }
                    .allowsHitTesting(false)

                Circle()
                    .stroke(Color.white.opacity(0.8), lineWidth: 1.5)
                    .frame(width: side, height: side)
                    .allowsHitTesting(false)

                VStack {
                    Text("Move and zoom")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.top, 18 + topInset)
                    Spacer()
                    HStack {
                        Button("Cancel") { onDone(nil) }
                        Spacer()
                        Button("Choose") {
                            onDone(AvatarCrop.render(image, zoom: zoom, offset: offset, side: side))
                        }
                        .fontWeight(.semibold)
                    }
                    .font(.title3)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 22 + bottomInset)
                }
            }
            // Only the background runs under the status bar and home
            // indicator; the title and buttons stay clear of them.
            .background(Color.black.ignoresSafeArea())
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { value in
                        offset = AvatarCrop.clamped(
                            CGSize(
                                width: offsetAtStart.width + value.translation.width,
                                height: offsetAtStart.height + value.translation.height
                            ),
                            zoom: zoom, imageSize: image.size, side: side
                        )
                    }
                    .onEnded { _ in offsetAtStart = offset }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        zoom = min(AvatarCrop.largestZoom, max(1, zoomAtStart * value.magnification))
                        offset = AvatarCrop.clamped(offset, zoom: zoom, imageSize: image.size, side: side)
                    }
                    .onEnded { _ in
                        zoomAtStart = zoom
                        offsetAtStart = offset
                    }
            )
        }
        .preferredColorScheme(.dark)
    }
}
