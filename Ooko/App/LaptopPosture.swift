import SwiftUI
import UIKit

/// Reports when iPhone Duo's inner display is half-folded like a laptop: hinge
/// partly open, regular/regular scene, interface in portrait. Flat open, the inner
/// display is wider than tall with the hinge running top to bottom; turning it
/// sideways to stand like a laptop makes the interface portrait and puts the hinge
/// across the middle, so the screen splits into a top half (standing up) and a
/// bottom half (lying flat). Half-folded in landscape is a book; keep the normal layout.
///
/// Always `false` on iOS before 27.1 and on devices without a hinge.
struct LaptopPostureReader: UIViewRepresentable {
    let onChange: (Bool) -> Void

    func makeUIView(context: Context) -> LaptopPostureView {
        let view = LaptopPostureView()
        view.isUserInteractionEnabled = false
        view.onChange = onChange
        return view
    }

    func updateUIView(_ uiView: LaptopPostureView, context: Context) {
        uiView.onChange = onChange
    }
}

final class LaptopPostureView: UIView {
    var onChange: ((Bool) -> Void)?

    private var isHingePartlyOpen = false
    private var lastReported: Bool?

    override init(frame: CGRect) {
        super.init(frame: frame)

        if #available(iOS 27.1, *) {
            addInteraction(UIHingeInteraction { [weak self] _, update in
                // nil hinge: left a hierarchy with hinge updates (or no hinge at all).
                self?.isHingePartlyOpen = update.hinge?.status == .partiallyOpen
                self?.evaluate()
            })
        }

        registerForTraitChanges(
            [UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]
        ) { (view: LaptopPostureView, _: UITraitCollection) in
            view.evaluate()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        evaluate()
    }

    // Rotation resizes this view, so layout is where orientation changes land.
    override func layoutSubviews() {
        super.layoutSubviews()
        evaluate()
    }

    private func evaluate() {
        let isLaptop = isHingePartlyOpen && isRegularScene && isPortrait
        guard isLaptop != lastReported else { return }
        lastReported = isLaptop

        // Layout can run inside a SwiftUI update; report on the next turn.
        DispatchQueue.main.async { [weak self] in
            self?.onChange?(isLaptop)
        }
    }

    private var isRegularScene: Bool {
        let traits = window?.windowScene?.traitCollection ?? traitCollection
        return traits.horizontalSizeClass == .regular && traits.verticalSizeClass == .regular
    }

    private var isPortrait: Bool {
        if let orientation = window?.windowScene?.effectiveGeometry.interfaceOrientation,
           orientation != .unknown {
            return orientation.isPortrait
        }
        return bounds.height > bounds.width
    }
}
