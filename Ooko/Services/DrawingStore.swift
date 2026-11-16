import Foundation
import PencilKit
import UIKit

/// Owns saved Draw pages: the editable PencilKit strokes plus a flattened
/// image and thumbnail for the drawings shelf. Kept apart from `PhotoStore`
/// so drawings never mix into My Photos.
@MainActor
final class DrawingStore: ObservableObject {
    /// Newest first.
    @Published private(set) var drawings: [OokoDrawing] = []

    private var directory: URL
    private var metadataURL: URL
    private let fileManager: FileManager

    init(
        directory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager

        let base = directory ?? fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!.appendingPathComponent("OokoDrawings", isDirectory: true)

        self.directory = base
        self.metadataURL = base.appendingPathComponent("drawings.json")

        do {
            try prepareDirectory()
            try reload()
        } catch {
            assertionFailure("Unable to prepare drawing store: \(error)")
            drawings = []
        }
    }

    /// Switches to another kid's drawings.
    func open(directory: URL) {
        guard directory != self.directory else { return }
        self.directory = directory
        metadataURL = directory.appendingPathComponent("drawings.json")
        do {
            try prepareDirectory()
            try reload()
        } catch {
            drawings = []
        }
    }

    /// Saves a page. Passing `replacing` overwrites that drawing (a re-opened
    /// page being saved again) and moves it to the front.
    @discardableResult
    func save(
        drawing: PKDrawing,
        image: UIImage,
        replacing existingID: UUID? = nil,
        savedAt: Date = .now
    ) throws -> OokoDrawing {
        try prepareDirectory()

        let id = existingID.flatMap { id in drawings.contains { $0.id == id } ? id : nil } ?? UUID()
        let saved = OokoDrawing(id: id, savedAt: savedAt)

        guard let imageData = image.jpegData(compressionQuality: 0.9) else {
            throw PhotoStoreError.imageEncodingFailed
        }
        guard let thumbnailData = (Self.inkThumbnail(for: drawing) ?? PhotoStore.thumbnail(for: image))
            .jpegData(compressionQuality: 0.78) else {
            throw PhotoStoreError.thumbnailEncodingFailed
        }

        let previous = drawings
        do {
            for (data, filename) in [
                (drawing.dataRepresentation(), saved.drawingFilename),
                (imageData, saved.imageFilename),
                (thumbnailData, saved.thumbnailFilename),
            ] {
                let url = directory.appendingPathComponent(filename)
                try data.write(to: url, options: .atomic)
                try PhotoStore.applyProtection(to: url)
            }

            drawings.removeAll { $0.id == id }
            drawings.insert(saved, at: 0)
            try persistMetadata()
            return saved
        } catch {
            drawings = previous
            if !previous.contains(where: { $0.id == id }) {
                removeFiles(for: saved)
            }
            throw error
        }
    }

    func delete(_ drawing: OokoDrawing) throws {
        let previous = drawings
        guard drawings.contains(where: { $0.id == drawing.id }) else { return }

        drawings.removeAll { $0.id == drawing.id }
        do {
            try persistMetadata()
            removeFiles(for: drawing)
        } catch {
            drawings = previous
            throw error
        }
    }

    /// Editable strokes for putting a saved page back on the pad.
    func pencilDrawing(for drawing: OokoDrawing) -> PKDrawing? {
        let url = directory.appendingPathComponent(drawing.drawingFilename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? PKDrawing(data: data)
    }

    /// Full-size JPEG on disk — used by Save to Photos to copy the original bytes.
    func imageURL(for drawing: OokoDrawing) -> URL {
        directory.appendingPathComponent(drawing.imageFilename)
    }

    func image(for drawing: OokoDrawing) -> UIImage? {
        UIImage(contentsOfFile: directory.appendingPathComponent(drawing.imageFilename).path)
    }

    func thumbnail(for drawing: OokoDrawing) -> UIImage? {
        UIImage(contentsOfFile: directory.appendingPathComponent(drawing.thumbnailFilename).path)
    }

    func reload() throws {
        guard fileManager.fileExists(atPath: metadataURL.path) else {
            drawings = []
            return
        }
        let data = try Data(contentsOf: metadataURL)
        drawings = try JSONDecoder().decode([OokoDrawing].self, from: data)
            .filter {
                fileManager.fileExists(
                    atPath: directory.appendingPathComponent($0.drawingFilename).path
                )
            }
            .sorted { $0.savedAt > $1.savedAt }
    }

    /// Square thumbnail framed on the ink, not the whole page — a small
    /// doodle on a tall page would otherwise shrink to a speck in the shelf.
    static func inkThumbnail(for drawing: PKDrawing, side: CGFloat = 360) -> UIImage? {
        let ink = drawing.bounds
        guard !ink.isNull, !ink.isEmpty else { return nil }

        let edge = max(ink.width, ink.height) * 1.15 + 24
        let frame = CGRect(x: ink.midX - edge / 2, y: ink.midY - edge / 2, width: edge, height: edge)
        let strokes = drawing.image(from: frame, scale: side / edge * 2)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            UIColor(red: 1, green: 0.99, blue: 0.97, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            strokes.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
    }

    private func prepareDirectory() throws {
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableDirectory = directory
        try mutableDirectory.setResourceValues(values)
    }

    private func persistMetadata() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(drawings).write(to: metadataURL, options: .atomic)
        try PhotoStore.applyProtection(to: metadataURL)
    }

    private func removeFiles(for drawing: OokoDrawing) {
        for filename in [drawing.drawingFilename, drawing.imageFilename, drawing.thumbnailFilename] {
            try? fileManager.removeItem(at: directory.appendingPathComponent(filename))
        }
    }
}
