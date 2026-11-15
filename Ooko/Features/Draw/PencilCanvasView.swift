import PencilKit
import SwiftUI
import UIKit

@MainActor
final class PencilCanvasController: NSObject, ObservableObject {
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var hasContent = false
    /// How far the tray's top edge is above the bottom of the safe area. A fixed
    /// figure per device and orientation (no live PKToolPicker frame polling —
    /// that thrashed SwiftUI on device).
    @Published private(set) var trayInset: CGFloat = 86
    /// The widest the floating tray gets here. It floats centered on the screen
    /// in every orientation (it no longer docks on a phone's side in landscape).
    @Published private(set) var trayWidth: CGFloat = 400

    /// Draw persists drafts; Letters keeps an ephemeral pad.
    var persistsDrawDraft = true
    /// Letters uses thicker starting widths (kid letter-tracing).
    var inkWidthProfile: KidInkWidthProfile = .draw
    /// Crayon width notch (1…5) that replaces the profile's default. Letters sets
    /// 3 for one glyph and 2 for the smaller Aa pair; see `setCrayonWidthNotch`.
    private var crayonNotchOverride: Int?

    let canvasView = PKCanvasView()
    private var toolPicker: PKToolPicker?
    private var wantsToolPickerVisible = true
    private var didInstallToolPicker = false
    private var didRestoreDraft = false
    private var draftSaveWorkItem: DispatchWorkItem?
    private var lastLaidOutSize: CGSize = .zero
    private var historyRefreshQueued = false
    private var didInstallTwoFingerUndo = false

    override init() {
        super.init()
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.drawingPolicy = .anyInput
        canvasView.delegate = self
        applyMaximumContentVersion(to: canvasView)
        installTwoFingerUndoIfNeeded()
    }

    /// Older-kid gesture: two-finger tap undoes the last stroke (no undo button).
    private func installTwoFingerUndoIfNeeded() {
        guard !didInstallTwoFingerUndo else { return }
        didInstallTwoFingerUndo = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerUndoTap(_:)))
        tap.numberOfTouchesRequired = 2
        tap.numberOfTapsRequired = 1
        tap.cancelsTouchesInView = true
        canvasView.addGestureRecognizer(tap)
        canvasView.isAccessibilityElement = true
        canvasView.accessibilityLabel = "Drawing pad"
        canvasView.accessibilityHint = "Two-finger tap to undo"
    }

    @objc private func handleTwoFingerUndoTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended else { return }
        guard canvasView.undoManager?.canUndo == true else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        undo()
    }

    /// Restores the last in-progress page (once per controller lifetime).
    func restoreDraftIfNeeded() {
        guard persistsDrawDraft else {
            queueHistoryRefresh()
            return
        }
        guard !didRestoreDraft else { return }
        didRestoreDraft = true
        guard let draft = DrawingDraftStore.load() else {
            queueHistoryRefresh()
            return
        }
        canvasView.drawing = draft
        canvasView.undoManager?.removeAllActions()
        queueHistoryRefresh()
    }

    var drawing: PKDrawing { canvasView.drawing }

    /// Puts a saved page back on the pad. Not undoable — the caller saves any
    /// ink that was there first.
    func load(_ drawing: PKDrawing) {
        canvasView.drawing = drawing
        canvasView.undoManager?.removeAllActions()
        queueHistoryRefresh()
        flushDraft()
    }

    func flushDraft() {
        guard persistsDrawDraft else { return }
        draftSaveWorkItem?.cancel()
        draftSaveWorkItem = nil
        DrawingDraftStore.saveAsync(canvasView.drawing)
    }

    private func persistDraftDebounced() {
        guard persistsDrawDraft else { return }
        draftSaveWorkItem?.cancel()
        let drawing = canvasView.drawing
        let work = DispatchWorkItem {
            DrawingDraftStore.saveAsync(drawing)
        }
        draftSaveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: work)
    }

    func setToolPickerVisible(_ visible: Bool) {
        guard wantsToolPickerVisible != visible else { return }
        wantsToolPickerVisible = visible
        guard let toolPicker else { return }
        toolPicker.setVisible(visible, forFirstResponder: canvasView)
        if visible {
            _ = canvasView.becomeFirstResponder()
        } else {
            _ = canvasView.resignFirstResponder()
        }
    }

    func installToolPickerIfNeeded() {
        guard canvasView.window != nil else { return }

        if toolPicker == nil {
            let picker = makeToolPicker()
            picker.addObserver(canvasView)
            // Do NOT add self as PKToolPickerObserver — frame callbacks republished
            // insets every tick and killed device performance (SIGKILL / crawl).
            toolPicker = picker
        }

        guard let toolPicker else { return }

        if !didInstallToolPicker {
            didInstallToolPicker = true
            toolPicker.setVisible(wantsToolPickerVisible, forFirstResponder: canvasView)
            if wantsToolPickerVisible {
                _ = canvasView.becomeFirstResponder()
            }
        } else if wantsToolPickerVisible, !toolPicker.isVisible {
            toolPicker.setVisible(true, forFirstResponder: canvasView)
            _ = canvasView.becomeFirstResponder()
        }
    }

    /// Moves the crayon to a width notch (1 = thinnest … 5 = thickest). Kids can
    /// still pick another width afterward; the next call moves it again. The
    /// tray's items are read-only, so an installed picker is rebuilt with the
    /// current tools (colors, widths, selection) and only the crayon changed.
    func setCrayonWidthNotch(_ notch: Int) {
        crayonNotchOverride = notch
        guard let old = toolPicker else { return }

        let crayonWidth = KidInkDefaults.width(notch: notch, for: .crayon)
        var changed = false
        let items: [PKToolPickerItem] = old.toolItems.map { item in
            guard
                let ink = item as? PKToolPickerInkingItem,
                ink.inkingTool.inkType == .crayon
            else { return item.copy() as? PKToolPickerItem ?? item }
            if abs(ink.inkingTool.width - crayonWidth) > 0.01 { changed = true }
            return PKToolPickerInkingItem(
                type: .crayon,
                color: ink.inkingTool.color,
                width: crayonWidth,
                identifier: ink.identifier
            )
        }
        guard changed, !items.isEmpty else { return }

        let selectedID = old.selectedToolItemIdentifier
        let picker = configuredToolPicker(items: items)
        picker.selectedToolItemIdentifier = selectedID

        old.setVisible(false, forFirstResponder: canvasView)
        old.removeObserver(canvasView)
        // Adding the canvas as an observer also hands it the selected tool.
        picker.addObserver(canvasView)
        toolPicker = picker
        picker.setVisible(wantsToolPickerVisible, forFirstResponder: canvasView)
        if wantsToolPickerVisible {
            _ = canvasView.becomeFirstResponder()
        }
    }

    /// Short-edge insets only when orientation actually changes.
    func updateLayoutForCanvasSize(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        let sizeChanged =
            abs(size.width - lastLaidOutSize.width) > 2
            || abs(size.height - lastLaidOutSize.height) > 2
        guard sizeChanged else { return }
        lastLaidOutSize = size

        let landscape = size.width > size.height
        let traits = canvasView.window?.windowScene?.traitCollection ?? canvasView.traitCollection
        let isRegular = traits.horizontalSizeClass == .regular && traits.verticalSizeClass == .regular
        let isPad = traits.userInterfaceIdiom == .pad
        // Measured in the simulators (iOS 26.5 and 27): the tray's top is about
        // 120pt above the screen's bottom edge on phones and the iPhone Duo
        // (86pt above the safe area in portrait, 100pt in phone landscape, where
        // the safe area is thinner) and up to 140pt on iPad.
        let inset: CGFloat = isPad ? 128 : (landscape && !isRegular ? 102 : 86)
        // About 390pt on a phone, 610pt on the Duo's inner display, and up to
        // 740pt on iPad.
        let width: CGFloat = isPad ? 760 : (isRegular ? 630 : 400)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.trayInset != inset { self.trayInset = inset }
            if self.trayWidth != width { self.trayWidth = width }
        }
    }

    func undo() {
        canvasView.undoManager?.undo()
        queueHistoryRefresh()
    }

    func redo() {
        canvasView.undoManager?.redo()
        queueHistoryRefresh()
    }

    func clearUndoably() {
        setDrawing(PKDrawing(), actionName: "Clear")
        if persistsDrawDraft {
            DrawingDraftStore.clear()
        }
    }

    private func setDrawing(_ newDrawing: PKDrawing, actionName: String) {
        let previous = canvasView.drawing
        // Cheap empty check — avoid double dataRepresentation() on every clear.
        let previousEmpty = previous.strokes.isEmpty
        let nextEmpty = newDrawing.strokes.isEmpty
        if previousEmpty, nextEmpty {
            queueHistoryRefresh()
            return
        }
        canvasView.drawing = newDrawing
        canvasView.undoManager?.registerUndo(withTarget: self) { controller in
            controller.setDrawing(previous, actionName: actionName)
        }
        canvasView.undoManager?.setActionName(actionName)
        queueHistoryRefresh()
    }

    func exportImage(scale: CGFloat = 2) -> UIImage? {
        let bounds = canvasView.bounds
        guard bounds.width > 1, bounds.height > 1 else { return nil }
        return canvasView.drawing.image(from: bounds, scale: scale)
    }

    func exportImage(size: CGSize, scale: CGFloat = 2) -> UIImage? {
        guard size.width > 1, size.height > 1 else { return nil }
        let inkBounds = canvasView.bounds
        guard inkBounds.width > 1, inkBounds.height > 1 else { return nil }

        let ink = canvasView.drawing.image(from: inkBounds, scale: scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true

        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 1, green: 0.99, blue: 0.97, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            ink.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    func exportPageImage(scale: CGFloat = 2) -> UIImage? {
        exportImage(size: canvasView.bounds.size, scale: scale)
    }

    private func queueHistoryRefresh() {
        guard !historyRefreshQueued else { return }
        historyRefreshQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.historyRefreshQueued = false
            let nextUndo = self.canvasView.undoManager?.canUndo ?? false
            let nextRedo = self.canvasView.undoManager?.canRedo ?? false
            let nextContent = !self.canvasView.drawing.strokes.isEmpty
            if self.canUndo != nextUndo { self.canUndo = nextUndo }
            if self.canRedo != nextRedo { self.canRedo = nextRedo }
            if self.hasContent != nextContent { self.hasContent = nextContent }
        }
    }

    private func applyMaximumContentVersion(to canvasView: PKCanvasView) {
        if #available(iOS 26.0, *) {
            canvasView.maximumSupportedContentVersion = .version4
        } else {
            canvasView.maximumSupportedContentVersion = .version2
        }
    }

    private func applyMaximumContentVersion(to toolPicker: PKToolPicker) {
        if #available(iOS 26.0, *) {
            toolPicker.maximumSupportedContentVersion = .version4
        } else {
            toolPicker.maximumSupportedContentVersion = .version2
        }
    }

    private func configuredToolPicker(items: [PKToolPickerItem]) -> PKToolPicker {
        let picker = PKToolPicker(toolItems: items)
        // Avoid restoring a smaller eraser (or other tools) from a prior session.
        picker.stateAutosaveName = nil
        picker.showsDrawingPolicyControls = false
        applyMaximumContentVersion(to: picker)
        picker.colorUserInterfaceStyle = .light
        picker.overrideUserInterfaceStyle = .light
        return picker
    }

    private func makeToolPicker() -> PKToolPicker {
        let items = KidInkDefaults.toolItems(for: inkWidthProfile, crayonNotch: crayonNotchOverride)
        let picker = configuredToolPicker(items: items)
        // Default selection: red crayon (first item).
        if let crayon = items.first {
            picker.selectedToolItem = crayon
            if let ink = crayon as? PKToolPickerInkingItem {
                canvasView.tool = ink.inkingTool
            }
        }
        return picker
    }
}

// MARK: - Kid ink defaults (order, color, size)

/// Starting width notch profile (1 = thinnest … 5 = thickest in the picker).
enum KidInkWidthProfile {
    case draw
    /// Thicker starts so letter strokes cover the guide comfortably.
    case letters
}

/// Hardcoded Soft Reef tool tray — order, color, and starting width.
/// Kids can still change color/size in the picker afterward.
private enum KidInkDefaults {
    /// Discrete notches across each tool’s valid width range (1 = smallest … 5 = largest).
    private static let widthNotches = 5
    /// Default pencil — close to #0061FE.
    private static let pencilBlue = UIColor(red: 0x00 / 255, green: 0x61 / 255, blue: 0xFE / 255, alpha: 1)
    private static let crayonRed = UIColor(red: 0xE2 / 255, green: 0x2B / 255, blue: 0x2B / 255, alpha: 1)
    private static let reedGreen = UIColor(OokoTheme.kelp).withAlphaComponent(0.6)
    private static let markerSun = UIColor(OokoTheme.sun).withAlphaComponent(0.75)

    @available(iOS 18.0, *)
    static func toolItems(for profile: KidInkWidthProfile, crayonNotch: Int? = nil) -> [PKToolPickerItem] {
        var w = widthNotches(for: profile)
        if let crayonNotch { w.crayon = crayonNotch }
        var items: [PKToolPickerItem] = [
            inkingItem(type: .crayon, color: crayonRed, notch: w.crayon),
            inkingItem(type: .pencil, color: pencilBlue, notch: w.pencil),
            // Pixel eraser — largest size (fixed-width so the picker keeps it)
            largestPixelEraser,
            inkingItem(type: .marker, color: markerSun, notch: w.marker),
            inkingItem(type: .watercolor, color: UIColor(OokoTheme.aqua), notch: w.watercolor),
            inkingItem(type: .fountainPen, color: UIColor(OokoTheme.ookoPurple), notch: w.fountainPen),
        ]
        if #available(iOS 26.0, *) {
            items.append(
                inkingItem(type: .reed, color: reedGreen, notch: w.reed)
            )
        }
        return items
    }

    /// Per-tool starting notch (matches the five picker width buttons).
    private struct WidthNotches {
        var crayon: Int
        var pencil: Int
        var marker: Int
        var watercolor: Int
        var fountainPen: Int
        var reed: Int
    }

    private static func widthNotches(for profile: KidInkWidthProfile) -> WidthNotches {
        switch profile {
        case .draw:
            return WidthNotches(
                crayon: 1,
                pencil: 3,
                marker: 2,
                watercolor: 4,
                fountainPen: 3,
                reed: 3
            )
        case .letters:
            // Matches the width presets chosen for letter tracing (3 / 4 / 5).
            return WidthNotches(
                crayon: 3,
                pencil: 3,
                marker: 4,
                watercolor: 3,
                fountainPen: 5,
                reed: 3
            )
        }
    }

    /// Pixel eraser locked to the top of its valid width range.
    @available(iOS 18.0, *)
    private static var largestPixelEraser: PKToolPickerEraserItem {
        // `fixedWidthBitmap` is the pixel eraser whose width sticks; plain
        // `.bitmap` often reverts to the system default size in the tray.
        let range = PKEraserTool.EraserType.fixedWidthBitmap.validWidthRange
        return PKToolPickerEraserItem(type: .fixedWidthBitmap, width: range.upperBound)
    }

    @available(iOS 18.0, *)
    static func inkingItem(
        type: PKInkingTool.InkType,
        color: UIColor,
        notch: Int
    ) -> PKToolPickerInkingItem {
        PKToolPickerInkingItem(
            type: type,
            color: color,
            width: width(notch: notch, in: type.validWidthRange)
        )
    }

    /// Width of a 1-based notch for an ink type (what the picker's width buttons pick).
    static func width(notch: Int, for type: PKInkingTool.InkType) -> CGFloat {
        width(notch: notch, in: type.validWidthRange)
    }

    /// `notch` is 1-based across `widthNotches` equal steps in the tool’s range.
    static func width(notch: Int, in range: ClosedRange<CGFloat>) -> CGFloat {
        let clamped = min(max(notch, 1), widthNotches)
        if widthNotches <= 1 { return range.lowerBound }
        let t = CGFloat(clamped - 1) / CGFloat(widthNotches - 1)
        return range.lowerBound + (range.upperBound - range.lowerBound) * t
    }
}

extension PencilCanvasController: PKCanvasViewDelegate {
    nonisolated func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        Task { @MainActor in
            self.queueHistoryRefresh()
            self.persistDraftDebounced()
        }
    }
}

struct PencilCanvasView: UIViewRepresentable {
    /// Not `@ObservedObject` — observing history/insets re-entered updateUIView every stroke.
    let controller: PencilCanvasController
    var isInteractionEnabled: Bool = true

    func makeUIView(context: Context) -> PKCanvasView {
        controller.canvasView
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.isUserInteractionEnabled = isInteractionEnabled
        if context.coordinator.lastInteractionEnabled != isInteractionEnabled {
            context.coordinator.lastInteractionEnabled = isInteractionEnabled
            let visible = isInteractionEnabled
            DispatchQueue.main.async {
                self.controller.setToolPickerVisible(visible)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var lastInteractionEnabled: Bool?
    }
}
