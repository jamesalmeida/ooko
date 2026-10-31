import Foundation

/// A saved Draw page. Files live under `OokoDrawings/` keyed by `id`.
struct OokoDrawing: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let savedAt: Date

    var drawingFilename: String { "\(id.uuidString).pkdrawing" }
    var imageFilename: String { "\(id.uuidString).jpg" }
    var thumbnailFilename: String { "\(id.uuidString)-thumb.jpg" }
}
