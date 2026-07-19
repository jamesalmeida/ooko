import Foundation
import UIKit

@MainActor
final class PhotoStore: ObservableObject {
    @Published private(set) var photos: [OokoPhoto] = []

    private let directory: URL
    private let metadataURL: URL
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

        do {
            try prepareDirectory()
            try reload()
        } catch {
            assertionFailure("Unable to prepare private photo store: \(error)")
            photos = []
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

    func delete(_ photo: OokoPhoto) throws {
        let previous = photos
        photos.removeAll { $0.id == photo.id }

        do {
            try persistMetadata()
            try? fileManager.removeItem(at: imageURL(for: photo))
            try? fileManager.removeItem(at: thumbnailURL(for: photo))
        } catch {
            photos = previous
            throw error
        }
    }

    func image(for photo: OokoPhoto) -> UIImage? {
        UIImage(contentsOfFile: imageURL(for: photo).path)
    }

    func thumbnail(for photo: OokoPhoto) -> UIImage? {
        UIImage(contentsOfFile: thumbnailURL(for: photo).path)
    }

    func reload() throws {
        guard fileManager.fileExists(atPath: metadataURL.path) else {
            photos = []
            return
        }

        let data = try Data(contentsOf: metadataURL)
        let decoded = try JSONDecoder().decode([OokoPhoto].self, from: data)
        photos = decoded
            .filter { fileManager.fileExists(atPath: imageURL(for: $0).path) }
            .sorted { $0.capturedAt > $1.capturedAt }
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
        let data = try encoder.encode(photos)
        try data.write(to: metadataURL, options: .atomic)
        try Self.applyProtection(to: metadataURL)
    }

    private func imageURL(for photo: OokoPhoto) -> URL {
        directory.appendingPathComponent(photo.filename)
    }

    private func thumbnailURL(for photo: OokoPhoto) -> URL {
        directory.appendingPathComponent(photo.thumbnailFilename)
    }

    private static func thumbnail(for image: UIImage) -> UIImage {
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

    private static func applyProtection(to url: URL) throws {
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
