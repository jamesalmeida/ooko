import Foundation
import PencilKit

/// Persists the in-progress Draw page so leaving the app doesn’t wipe the pad.
enum DrawingDraftStore {
    private static let fileName = "draw-draft.pkdrawing"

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

    static func save(_ drawing: PKDrawing) {
        let url = fileURL
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if drawing.strokes.isEmpty {
                clear()
                return
            }
            try drawing.dataRepresentation().write(to: url, options: .atomic)
        } catch {
            assertionFailure("Unable to save draw draft: \(error)")
        }
    }

    static func clear() {
        let url = fileURL
        try? FileManager.default.removeItem(at: url)
    }
}
