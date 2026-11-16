import Foundation
import UIKit

@MainActor
final class PhotoStore: ObservableObject {
    static let trashRetentionDays = 30

    @Published private(set) var photos: [OokoPhoto] = []
    @Published private(set) var trashedPhotos: [TrashedPhoto] = []

    private var directory: URL
    private var metadataURL: URL
    private var trashMetadataURL: URL
    private let fileManager: FileManager

    init(
        directory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager

        let base = directory ?? fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!.appendingPathComponent("OokoPhotos", isDirectory: true)

        self.directory = base
        self.metadataURL = base.appendingPathComponent("photos.json")
        self.trashMetadataURL = base.appendingPathComponent("trash.json")

        do {
            try prepareDirectory()
            try reload()
        } catch {
            assertionFailure("Unable to prepare private photo store: \(error)")
            photos = []
            trashedPhotos = []
        }
    }

    /// Switches to another kid's photos.
    func open(directory: URL) {
        guard directory != self.directory else { return }
        self.directory = directory
        metadataURL = directory.appendingPathComponent("photos.json")
        trashMetadataURL = directory.appendingPathComponent("trash.json")
        do {
            try prepareDirectory()
            try reload()
        } catch {
            photos = []
            trashedPhotos = []
        }
    }

    @discardableResult
    func save(image: UIImage, capturedAt: Date = .now) throws -> OokoPhoto {
        try prepareDirectory()

        let id = UUID()
        let filename = "\(id.uuidString).jpg"
        let thumbnailFilename = "\(id.uuidString)-thumb.jpg"
        let imageURL = directory.appendingPathComponent(filename)
        let thumbnailURL = directory.appendingPathComponent(thumbnailFilename)

        guard let imageData = image.jpegData(compressionQuality: 0.9) else {
            throw PhotoStoreError.imageEncodingFailed
        }
        guard let thumbnailData = Self.thumbnail(for: image)
            .jpegData(compressionQuality: 0.78) else {
            throw PhotoStoreError.thumbnailEncodingFailed
        }

        do {
            try imageData.write(to: imageURL, options: .atomic)
            try thumbnailData.write(to: thumbnailURL, options: .atomic)
            try Self.applyProtection(to: imageURL)
            try Self.applyProtection(to: thumbnailURL)

            let photo = OokoPhoto(
                id: id,
                filename: filename,
                thumbnailFilename: thumbnailFilename,
                capturedAt: capturedAt
            )
            photos.insert(photo, at: 0)
            try persistMetadata()
            return photo
        } catch {
            try? fileManager.removeItem(at: imageURL)
            try? fileManager.removeItem(at: thumbnailURL)
            photos.removeAll { $0.id == id }
            throw error
        }
    }

    /// Moves a library photo into Trash (kept for `trashRetentionDays`).
    func delete(_ photo: OokoPhoto, deletedAt: Date = .now) throws {
        let previousPhotos = photos
        let previousTrash = trashedPhotos

        guard photos.contains(where: { $0.id == photo.id }) else { return }

        photos.removeAll { $0.id == photo.id }
        trashedPhotos.insert(TrashedPhoto(photo: photo, deletedAt: deletedAt), at: 0)
        trashedPhotos.sort { $0.deletedAt > $1.deletedAt }

        do {
            try persistMetadata()
        } catch {
            photos = previousPhotos
            trashedPhotos = previousTrash
            throw error
        }
    }

    func restore(_ trashed: TrashedPhoto) throws {
        let previousPhotos = photos
        let previousTrash = trashedPhotos

        guard trashedPhotos.contains(where: { $0.id == trashed.id }) else { return }

        trashedPhotos.removeAll { $0.id == trashed.id }
        photos.insert(trashed.asPhoto, at: 0)
        photos.sort { $0.capturedAt > $1.capturedAt }

        do {
            try persistMetadata()
        } catch {
            photos = previousPhotos
            trashedPhotos = previousTrash
            throw error
        }
    }

    /// Permanently removes a trashed photo and its files.
    func purge(_ trashed: TrashedPhoto) throws {
        let previousTrash = trashedPhotos
        trashedPhotos.removeAll { $0.id == trashed.id }

        do {
            try persistMetadata()
            removeFiles(for: trashed.asPhoto)
        } catch {
            trashedPhotos = previousTrash
            throw error
        }
    }

    func purgeExpiredTrash(now: Date = .now) throws {
        let cutoff = now.addingTimeInterval(
            -TimeInterval(Self.trashRetentionDays * 24 * 60 * 60)
        )
        let expired = trashedPhotos.filter { $0.deletedAt < cutoff }
        guard !expired.isEmpty else { return }

        let previousTrash = trashedPhotos
        trashedPhotos.removeAll { $0.deletedAt < cutoff }

        do {
            try persistMetadata()
            for item in expired {
                removeFiles(for: item.asPhoto)
            }
        } catch {
            trashedPhotos = previousTrash
            throw error
        }
    }

    func image(for photo: OokoPhoto) -> UIImage? {
        UIImage(contentsOfFile: imageURL(for: photo).path)
    }

    func thumbnail(for photo: OokoPhoto) -> UIImage? {
        UIImage(contentsOfFile: thumbnailURL(for: photo).path)
    }

    /// Full-size JPEG on disk — used by Save to Photos to copy the original bytes.
    func fileURL(for photo: OokoPhoto) -> URL {
        imageURL(for: photo)
    }

    func reload() throws {
        if fileManager.fileExists(atPath: metadataURL.path) {
            let data = try Data(contentsOf: metadataURL)
            let decoded = try JSONDecoder().decode([OokoPhoto].self, from: data)
            photos = decoded
                .filter { fileManager.fileExists(atPath: imageURL(for: $0).path) }
                .sorted { $0.capturedAt > $1.capturedAt }
        } else {
            photos = []
        }

        if fileManager.fileExists(atPath: trashMetadataURL.path) {
            let data = try Data(contentsOf: trashMetadataURL)
            let decoded = try JSONDecoder().decode([TrashedPhoto].self, from: data)
            trashedPhotos = decoded
                .filter { fileManager.fileExists(atPath: imageURL(for: $0.asPhoto).path) }
                .sorted { $0.deletedAt > $1.deletedAt }
        } else {
            trashedPhotos = []
        }

        try purgeExpiredTrash()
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

        let photosData = try encoder.encode(photos)
        try photosData.write(to: metadataURL, options: .atomic)
        try Self.applyProtection(to: metadataURL)

        let trashData = try encoder.encode(trashedPhotos)
        try trashData.write(to: trashMetadataURL, options: .atomic)
        try Self.applyProtection(to: trashMetadataURL)
    }

    private func removeFiles(for photo: OokoPhoto) {
        try? fileManager.removeItem(at: imageURL(for: photo))
        try? fileManager.removeItem(at: thumbnailURL(for: photo))
    }

    private func imageURL(for photo: OokoPhoto) -> URL {
        directory.appendingPathComponent(photo.filename)
    }

    private func thumbnailURL(for photo: OokoPhoto) -> URL {
        directory.appendingPathComponent(photo.thumbnailFilename)
    }

    static func thumbnail(for image: UIImage) -> UIImage {
        let target = CGSize(width: 360, height: 360)
        let scale = max(
            target.width / max(image.size.width, 1),
            target.height / max(image.size.height, 1)
        )
        let size = CGSize(
            width: image.size.width * scale,
            height: image.size.height * scale
        )
        let origin = CGPoint(
            x: (target.width - size.width) / 2,
            y: (target.height - size.height) / 2
        )

        return UIGraphicsImageRenderer(size: target).image { _ in
            image.draw(in: CGRect(origin: origin, size: size))
        }
    }

    static func applyProtection(to url: URL) throws {
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: url.path
        )
    }
}

enum PhotoStoreError: LocalizedError {
    case imageEncodingFailed
    case thumbnailEncodingFailed

    var errorDescription: String? {
        switch self {
        case .imageEncodingFailed:
            "Ooko couldn’t save that photo."
        case .thumbnailEncodingFailed:
            "Ooko couldn’t make a gallery thumbnail."
        }
    }
}
