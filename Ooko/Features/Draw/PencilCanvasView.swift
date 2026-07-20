import PencilKit
import SwiftUI
import UIKit

@MainActor
final class PencilCanvasController: NSObject, ObservableObject {
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var hasContent = false
    /// Content insets so the paper stays clear of PKToolPicker (short-edge docking).
    @Published private(set) var toolPickerInsets = EdgeInsets(top: 0, leading: 0, bottom: 78, trailing: 0)

    let canvasView = PKCanvasView()
    private var toolPicker: PKToolPicker?
    private var wantsToolPickerVisible = true
    private var didInstallToolPicker = false
    private var didRestoreDraft = false
    private var draftSaveWorkItem: DispatchWorkItem?
    private var insetRefreshWorkItems: [DispatchWorkItem] = []
    private var lastLaidOutSize: CGSize = .zero
    private var pendingInsets: EdgeInsets?
    private var historyRefreshQueued = false
    private var insetsPublishQueued = false

    override init() {
        super.init()
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.drawingPolicy = .anyInput
        canvasView.delegate = self
        // Finger drawing under Guided Access; system tool picker for tool chrome.
        applyMaximumContentVersion(to: canvasView)
        Self.clearStaleToolPickerDefaults()
    }

    /// Restores the last in-progress page (once per controller lifetime).
    func restoreDraftIfNeeded() {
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

    /// Flush draft immediately (call on leave).
    func flushDraft() {
        draftSaveWorkItem?.cancel()
        draftSaveWorkItem = nil
        DrawingDraftStore.saveAsync(canvasView.drawing)
    }

    private func persistDraftDebounced() {
        draftSaveWorkItem?.cancel()
        let drawing = canvasView.drawing
        let work = DispatchWorkItem {
            DrawingDraftStore.saveAsync(drawing)
        }
        draftSaveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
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

    /// Install once when the canvas is in a window. Safe to call repeatedly.
    func installToolPickerIfNeeded() {
        guard canvasView.window != nil else { return }

        if toolPicker == nil {
            let picker = makeToolPicker()
            picker.showsDrawingPolicyControls = false
            // nil = no autosave. A prior custom paper-roll item left a blank
            // leading slot in the tray when state was restored.
            picker.stateAutosaveName = nil
            applyMaximumContentVersion(to: picker)
            picker.colorUserInterfaceStyle = .light
            picker.overrideUserInterfaceStyle = .light
            picker.addObserver(canvasView)
            picker.addObserver(self)
            toolPicker = picker
        }

        guard let toolPicker else { return }

        if !didInstallToolPicker {
            didInstallToolPicker = true
            applyShortEdgeFallbackInsets()
            toolPicker.setVisible(wantsToolPickerVisible, forFirstResponder: canvasView)
            if wantsToolPickerVisible {
                _ = canvasView.becomeFirstResponder()
            }
            scheduleInsetRefreshPasses()
        } else if wantsToolPickerVisible, !toolPicker.isVisible {
            toolPicker.setVisible(true, forFirstResponder: canvasView)
            _ = canvasView.becomeFirstResponder()
        }
    }

    /// Recompute short-edge insets after rotation only (not every SwiftUI update).
    func updateLayoutForCanvasSize(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        let sizeChanged =
            abs(size.width - lastLaidOutSize.width) > 1
            || abs(size.height - lastLaidOutSize.height) > 1
        guard sizeChanged else { return }
        lastLaidOutSize = size

        // Defer so we never publish during the GeometryReader size pass.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.applyShortEdgeFallbackInsets(for: size)
            self.scheduleInsetRefreshPasses()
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

    /// Clears the page and registers undo so trash / peel can be reversed.
    func clearUndoably() {
        setDrawing(PKDrawing(), actionName: "Clear")
        DrawingDraftStore.clear()
    }

    private func setDrawing(_ newDrawing: PKDrawing, actionName: String) {
        let previous = canvasView.drawing
        guard previous.dataRepresentation() != newDrawing.dataRepresentation() else {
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

    /// Ink on transparent background at the live canvas bounds.
    func exportImage(scale: CGFloat = 2) -> UIImage? {
        let bounds = canvasView.bounds
        guard bounds.width > 1, bounds.height > 1 else { return nil }
        return canvasView.drawing.image(from: bounds, scale: scale)
    }

    /// White-backed image sized to `size` for Photos / tear-away.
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

    /// White-backed image at canvas bounds for Photos.
    func exportImageForPhotos(scale: CGFloat = 2) -> UIImage? {
        let size = canvasView.bounds.size
        return exportImage(size: size, scale: scale)
    }

    /// Never publish during a view update — that trips SwiftUI’s runtime warning and tanks FPS.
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

    /// Prefer the short edge: bottom in portrait, trailing (right) in landscape.
    private func applyShortEdgeFallbackInsets(for size: CGSize? = nil) {
        let bounds = size ?? canvasView.window?.bounds.size ?? canvasView.bounds.size
        guard bounds.width > 1, bounds.height > 1 else { return }
        let landscape = bounds.width > bounds.height
        let next: EdgeInsets
        if landscape {
            next = EdgeInsets(top: 0, leading: 0, bottom: 20, trailing: 108)
        } else {
            next = EdgeInsets(top: 0, leading: 0, bottom: 86, trailing: 0)
        }
        queuePublishInsets(next)
    }

    private func refreshToolPickerInset() {
        guard let toolPicker, let window = canvasView.window else { return }
        let obscured = toolPicker.frameObscured(in: window)
        guard !obscured.isNull,
              obscured.width.isFinite, obscured.height.isFinite,
              obscured.width > 1, obscured.height > 1
        else { return }

        let bounds = window.bounds
        var measured = EdgeInsets()

        let overlapsBottom = obscured.maxY >= bounds.maxY - 8
        let overlapsTrailing = obscured.maxX >= bounds.maxX - 8
        let overlapsLeading = obscured.minX <= bounds.minX + 8
        let overlapsTop = obscured.minY <= bounds.minY + 8

        if overlapsBottom {
            measured.bottom = max(64, bounds.maxY - obscured.minY - 10)
        }
        if overlapsTrailing {
            measured.trailing = max(72, bounds.maxX - obscured.minX - 10)
        }
        if overlapsLeading {
            measured.leading = max(72, obscured.maxX - bounds.minX - 10)
        }
        if overlapsTop {
            measured.top = max(48, obscured.maxY - bounds.minY - 10)
        }

        if measured == EdgeInsets() {
            let landscape = bounds.width > bounds.height
            if landscape {
                measured.trailing = max(72, min(140, obscured.width + 24))
            } else {
                measured.bottom = max(64, min(160, obscured.height + 16))
            }
        }

        // Grow toward measured coverage; avoid thrashing back down to fallback.
        var merged = toolPickerInsets
        if let pending = pendingInsets {
            merged = pending
        }
        if bounds.width > bounds.height {
            merged.trailing = max(merged.trailing, measured.trailing)
            merged.bottom = max(merged.bottom, measured.bottom)
            if measured.leading > 0 { merged.leading = measured.leading }
            if measured.top > 0 { merged.top = measured.top }
        } else {
            merged.bottom = max(merged.bottom, measured.bottom)
            if measured.trailing > 0 { merged.trailing = measured.trailing }
            if measured.leading > 0 { merged.leading = measured.leading }
            if measured.top > 0 { merged.top = measured.top }
        }
        queuePublishInsets(merged)
    }

    private func queuePublishInsets(_ next: EdgeInsets) {
        let baseline = pendingInsets ?? toolPickerInsets
        let changed =
            abs(next.top - baseline.top) > 0.5
            || abs(next.leading - baseline.leading) > 0.5
            || abs(next.bottom - baseline.bottom) > 0.5
            || abs(next.trailing - baseline.trailing) > 0.5
        guard changed else { return }
        pendingInsets = next
        guard !insetsPublishQueued else { return }
        insetsPublishQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.insetsPublishQueued = false
            guard let pending = self.pendingInsets else { return }
            self.pendingInsets = nil
            let stillChanged =
                abs(pending.top - self.toolPickerInsets.top) > 0.5
                || abs(pending.leading - self.toolPickerInsets.leading) > 0.5
                || abs(pending.bottom - self.toolPickerInsets.bottom) > 0.5
                || abs(pending.trailing - self.toolPickerInsets.trailing) > 0.5
            if stillChanged {
                self.toolPickerInsets = pending
            }
        }
    }

    private func scheduleInsetRefreshPasses() {
        insetRefreshWorkItems.forEach { $0.cancel() }
        insetRefreshWorkItems.removeAll()
        for delay in [0.25, 0.7] as [TimeInterval] {
            let work = DispatchWorkItem { [weak self] in
                self?.refreshToolPickerInset()
            }
            insetRefreshWorkItems.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    /// Reed ink needs content version 4 (iOS 26+); otherwise stay on version 2 inks.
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

    private func makeToolPicker() -> PKToolPicker {
        if #available(iOS 18.0, *) {
            return PKToolPicker(toolItems: makeKidToolItems())
        }
        return PKToolPicker()
    }

    @available(iOS 18.0, *)
    private func makeKidToolItems() -> [PKToolPickerItem] {
        var items: [PKToolPickerItem] = [
            PKToolPickerInkingItem(type: .pencil),
            PKToolPickerInkingItem(type: .pen),
            PKToolPickerEraserItem(type: .bitmap),
            PKToolPickerInkingItem(type: .marker),
            PKToolPickerInkingItem(type: .crayon),
            PKToolPickerInkingItem(type: .watercolor),
            PKToolPickerInkingItem(type: .fountainPen)
        ]
        if #available(iOS 26.0, *) {
            items.append(PKToolPickerInkingItem(type: .reed))
        }
        return items
    }

    /// Drop prior autosave keys that could resurrect a blank custom-tool slot.
    private static func clearStaleToolPickerDefaults() {
        let defaults = UserDefaults.standard
        let stalePrefixes = [
            "com.gsv.ooko.draw.tools",
            "PKToolPicker"
        ]
        for key in defaults.dictionaryRepresentation().keys {
            if stalePrefixes.contains(where: { key.hasPrefix($0) || key.contains($0) }) {
                defaults.removeObject(forKey: key)
            }
        }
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

extension PencilCanvasController: PKToolPickerObserver {
    nonisolated func toolPickerFramesObscuredDidChange(_ toolPicker: PKToolPicker) {
        Task { @MainActor in
            self.refreshToolPickerInset()
        }
    }

    nonisolated func toolPickerVisibilityDidChange(_ toolPicker: PKToolPicker) {
        Task { @MainActor in
            self.refreshToolPickerInset()
        }
    }
}

struct PencilCanvasView: UIViewRepresentable {
    /// Intentionally NOT `@ObservedObject` — observing inset/history publishes
    /// re-entered `updateUIView` and made Draw crawl on device.
    let controller: PencilCanvasController
    var isInteractionEnabled: Bool = true

    func makeUIView(context: Context) -> PKCanvasView {
        controller.canvasView
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.isUserInteractionEnabled = isInteractionEnabled
        if context.coordinator.lastInteractionEnabled != isInteractionEnabled {
            context.coordinator.lastInteractionEnabled = isInteractionEnabled
            // Defer visibility toggles out of the SwiftUI update pass.
            DispatchQueue.main.async {
                self.controller.setToolPickerVisible(isInteractionEnabled)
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
