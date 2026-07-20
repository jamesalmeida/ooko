import Foundation
import PencilKit

/// Persists the in-progress Draw page so leaving the app doesn’t wipe the pad.
enum DrawingDraftStore {
    private static let fileName = "draw-draft.pkdrawing"
    private static let ioQueue = DispatchQueue(label: "com.gsv.ooko.draw-draft", qos: .utility)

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
        let data: Data?
        if drawing.strokes.isEmpty {
            data = nil
        } else {
            data = drawing.dataRepresentation()
        }
        let url = fileURL
        ioQueue.async {
            do {
                if let data {
                    try FileManager.default.createDirectory(
                        at: url.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    try data.write(to: url, options: .atomic)
                } else {
                    try? FileManager.default.removeItem(at: url)
                }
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
