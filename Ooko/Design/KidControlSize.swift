import SwiftUI

/// Sizes for the round kid controls, worked out from the screen: big where
/// there is room (iPad, iPhone Duo's inner display), smaller on a small phone,
/// and never under the 60pt kid minimum.
///
/// Screens read it from the environment (`@Environment(\.kidControls)`); the
/// app root measures the window with `measuresKidControls()`.
struct KidControlSize: Equatable {
    /// Eraser, My Drawings, flashlight, More…
    let standard: CGFloat
    /// The one main action on a screen, such as Check.
    let primary: CGFloat

    init(container: CGSize) {
        let short = min(container.width, container.height)
        // Past an 11-inch iPad the buttons keep growing, slowly, so they do not
        // look lost on a 13-inch screen.
        let extra = max(0, short - 800)
        standard = Self.scaled(short, share: 0.16, smallest: OokoTheme.minTarget, largest: 88)
            + (extra * 0.05).rounded()
        primary = Self.scaled(short, share: 0.2, smallest: 72, largest: 116)
            + (extra * 0.07).rounded()
    }

    /// A typical phone, used until the window has been measured.
    static let phone = KidControlSize(container: CGSize(width: 390, height: 844))

    /// Back / Close circle: 64pt on phones, bigger on big screens.
    var back: CGFloat { max(OokoTheme.backButtonSize, standard) }

    /// Chevron / X glyph for a Back circle of `diameter`.
    static func backIcon(for diameter: CGFloat) -> CGFloat {
        OokoTheme.backIconSize * diameter / OokoTheme.backButtonSize
    }

    private static func scaled(
        _ short: CGFloat,
        share: CGFloat,
        smallest: CGFloat,
        largest: CGFloat
    ) -> CGFloat {
        min(largest, max(smallest, (short * share).rounded()))
    }
}

extension EnvironmentValues {
    @Entry var kidControls = KidControlSize.phone
}

extension View {
    /// Measures this view (the app's window) and hands every screen inside it
    /// the matching `kidControls`. Follows rotation and the Duo's two displays.
    func measuresKidControls() -> some View {
        modifier(KidControlMeasurer())
    }

    /// Makes a round control easier to hit: touches up to `slop` points outside
    /// the circle still count, without moving anything.
    func kidHitSlop(_ slop: CGFloat = 10) -> some View {
        contentShape(Circle().inset(by: -slop))
    }
}

private struct KidControlMeasurer: ViewModifier {
    @State private var size = KidControlSize.phone

    func body(content: Content) -> some View {
        content
            .environment(\.kidControls, size)
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                guard newSize.width > 1, newSize.height > 1 else { return }
                size = KidControlSize(container: newSize)
            }
    }
}
