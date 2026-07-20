import PencilKit
import SwiftUI
import UIKit

@MainActor
final class PencilCanvasController: NSObject, ObservableObject {
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var hasContent = false
    /// Fixed short-edge insets (no live PKToolPicker frame polling — that thrashed SwiftUI on device).
    @Published private(set) var toolPickerInsets = EdgeInsets(top: 0, leading: 0, bottom: 86, trailing: 0)

    /// Corner-aware canvas so the page-peel control can receive taps/drags.
    let canvasView = OokoPKCanvasView()
    private var toolPicker: PKToolPicker?
    private var wantsToolPickerVisible = true
    private var didInstallToolPicker = false
    private var didRestoreDraft = false
    private var draftSaveWorkItem: DispatchWorkItem?
    private var lastLaidOutSize: CGSize = .zero
    private var historyRefreshQueued = false

    /// Matches `PagePeelCorner` hit target — PKCanvasView otherwise steals those touches.
    static let peelExclusionSize: CGFloat = 84

    override init() {
        super.init()
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.drawingPolicy = .anyInput
        canvasView.delegate = self
        canvasView.peelExclusionSize = Self.peelExclusionSize
        applyMaximumContentVersion(to: canvasView)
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
            picker.showsDrawingPolicyControls = false
            picker.stateAutosaveName = nil
            applyMaximumContentVersion(to: picker)
            picker.colorUserInterfaceStyle = .light
            picker.overrideUserInterfaceStyle = .light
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

    /// Short-edge insets only when orientation actually changes.
    func updateLayoutForCanvasSize(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        let sizeChanged =
            abs(size.width - lastLaidOutSize.width) > 2
            || abs(size.height - lastLaidOutSize.height) > 2
        guard sizeChanged else { return }
        lastLaidOutSize = size

        let landscape = size.width > size.height
        let next = landscape
            ? EdgeInsets(top: 0, leading: 0, bottom: 20, trailing: 108)
            : EdgeInsets(top: 0, leading: 0, bottom: 86, trailing: 0)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.toolPickerInsets != next {
                self.toolPickerInsets = next
            }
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
        DrawingDraftStore.clear()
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

    func exportImageForPhotos(scale: CGFloat = 2) -> UIImage? {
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

    func makeUIView(context: Context) -> OokoPKCanvasView {
        controller.canvasView
    }

    func updateUIView(_ uiView: OokoPKCanvasView, context: Context) {
        uiView.isUserInteractionEnabled = isInteractionEnabled
        uiView.peelExclusionSize = isInteractionEnabled
            ? PencilCanvasController.peelExclusionSize
            : 0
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

/// Lets SwiftUI own the bottom-trailing peel target by refusing hits there.
final class OokoPKCanvasView: PKCanvasView {
    var peelExclusionSize: CGFloat = 0

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard peelExclusionSize > 0 else {
            return super.point(inside: point, with: event)
        }
        let exclusion = CGRect(
            x: bounds.maxX - peelExclusionSize,
            y: bounds.maxY - peelExclusionSize,
            width: peelExclusionSize,
            height: peelExclusionSize
        )
        if exclusion.contains(point) {
            return false
        }
        return super.point(inside: point, with: event)
    }
}
