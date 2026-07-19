import Foundation

struct OokoPhoto: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let filename: String
    let thumbnailFilename: String
    let capturedAt: Date
}
