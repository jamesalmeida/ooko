import Foundation

struct TrashedPhoto: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let filename: String
    let thumbnailFilename: String
    let capturedAt: Date
    let deletedAt: Date

    init(
        id: UUID,
        filename: String,
        thumbnailFilename: String,
        capturedAt: Date,
        deletedAt: Date
    ) {
        self.id = id
        self.filename = filename
        self.thumbnailFilename = thumbnailFilename
        self.capturedAt = capturedAt
        self.deletedAt = deletedAt
    }

    init(photo: OokoPhoto, deletedAt: Date = .now) {
        self.init(
            id: photo.id,
            filename: photo.filename,
            thumbnailFilename: photo.thumbnailFilename,
            capturedAt: photo.capturedAt,
            deletedAt: deletedAt
        )
    }

    var asPhoto: OokoPhoto {
        OokoPhoto(
            id: id,
            filename: filename,
            thumbnailFilename: thumbnailFilename,
            capturedAt: capturedAt
        )
    }
}
