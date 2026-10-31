import Foundation
import PencilKit

/// Persists the in-progress Draw page so leaving the app doesn’t wipe the pad.
enum DrawingDraftStore {
    private static let fileName = "draw-draft.pkdrawing"
    private static let ioQueue = DispatchQueue(label: "com.gsv.ooko.draw-draft", qos: .utility)
    private static let editingKey = "drawDraftEditingDrawingID"

    /// Saved drawing the pad was re-opened from, so the green check updates it
    /// instead of making a copy. Survives leaving Draw alongside the draft.
    static var editingDrawingID: UUID? {
        get { UserDefaults.standard.string(forKey: editingKey).flatMap(UUID.init(uuidString:)) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: editingKey) }
    }

    private static var fileURL: URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!.appendingPathComponent("OokoDraw", isDirectory: true)
        return base.appendingPathComponent(fileName)
    }

    static func load() -> PKDrawing? {
        let url = fileURL
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            guard !data.isEmpty else { return PKDrawing() }
            return try PKDrawing(data: data)
        } catch {
            return nil
        }
    }

    /// Serialize + write off the main thread so inking stays responsive.
    static func saveAsync(_ drawing: PKDrawing) {
        let url = fileURL
        let empty = drawing.strokes.isEmpty
        // Copy drawing value, then serialize on the I/O queue (not main).
        let drawingCopy = drawing
        ioQueue.async {
            do {
                if empty {
                    try? FileManager.default.removeItem(at: url)
                    return
                }
                let data = drawingCopy.dataRepresentation()
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try data.write(to: url, options: .atomic)
            } catch {
                assertionFailure("Unable to save draw draft: \(error)")
            }
        }
    }

    static func clear() {
        let url = fileURL
        ioQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
