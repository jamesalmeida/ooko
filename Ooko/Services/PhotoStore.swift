import Foundation
import UIKit

/// Something a store saved or removed, for iCloud sync. Changes that came
/// from another device are not reported.
enum StoreChange: Equatable {
    case saved(UUID)
    case deleted(UUID)
}

@MainActor
final class PhotoStore: ObservableObject {
    static let trashRetentionDays = 30

    /// What this store saved or removed, for iCloud sync. Anything that
    /// happened before someone was listening (expired things are cleared as
    /// the store opens) is passed on as soon as they are.
    var onChange: ((StoreChange) -> Void)? {
        didSet {
            guard let onChange else { return }
            let waiting = unreported
            unreported = []
            waiting.forEach(onChange)
        }
    }
    private var unreported: [StoreChange] = []

    private func report(_ change: StoreChange) {
        if let onChange {
            onChange(change)
        } else {
            unreported.append(change)
        }
    }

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
            report(.saved(id))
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
            report(.saved(photo.id))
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
            report(.saved(trashed.id))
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
            report(.deleted(trashed.id))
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
                report(.deleted(item.id))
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

    // MARK: - iCloud sync and merging

    /// Every photo here, in the library or in Trash.
    var syncIDs: [UUID] {
        photos.map(\.id) + trashedPhotos.map(\.id)
    }

    /// A photo and, when it is in Trash, when it went there.
    func syncEntry(for id: UUID) -> (photo: OokoPhoto, deletedAt: Date?)? {
        if let photo = photos.first(where: { $0.id == id }) { return (photo, nil) }
        if let trashed = trashedPhotos.first(where: { $0.id == id }) { return (trashed.asPhoto, trashed.deletedAt) }
        return nil
    }

    /// Takes a photo from another device: adds it (from `imageFile`), or moves
    /// one already here in or out of Trash to match. Returns false when the
    /// photo is new here and there is no file to add.
    @discardableResult
    func applyRemote(id: UUID, capturedAt: Date, deletedAt: Date?, imageFile: URL?) -> Bool {
        var photo: OokoPhoto
        if let entry = syncEntry(for: id) {
            photo = entry.photo
        } else {
            guard let imageFile, let image = UIImage(contentsOfFile: imageFile.path) else { return false }
            photo = OokoPhoto(
                id: id,
                filename: "\(id.uuidString).jpg",
                thumbnailFilename: "\(id.uuidString)-thumb.jpg",
                capturedAt: capturedAt
            )
            do {
                try prepareDirectory()
                let target = imageURL(for: photo)
                try? fileManager.removeItem(at: target)
                try fileManager.copyItem(at: imageFile, to: target)
                try Self.applyProtection(to: target)
                if let thumbnail = Self.thumbnail(for: image).jpegData(compressionQuality: 0.78) {
                    try thumbnail.write(to: thumbnailURL(for: photo), options: .atomic)
                    try Self.applyProtection(to: thumbnailURL(for: photo))
                }
            } catch {
                removeFiles(for: photo)
                return false
            }
        }

        photos.removeAll { $0.id == id }
        trashedPhotos.removeAll { $0.id == id }
        if let deletedAt {
            trashedPhotos.append(TrashedPhoto(photo: photo, deletedAt: deletedAt))
            trashedPhotos.sort { $0.deletedAt > $1.deletedAt }
        } else {
            photos.append(photo)
            photos.sort { $0.capturedAt > $1.capturedAt }
        }
        try? persistMetadata()
        return true
    }

    /// The photo was removed for good on another device.
    func removeRemote(id: UUID) {
        guard let entry = syncEntry(for: id) else { return }
        photos.removeAll { $0.id == id }
        trashedPhotos.removeAll { $0.id == id }
        try? persistMetadata()
        removeFiles(for: entry.photo)
    }

    /// Moves every photo in `source` into `target` (two copies of one kid
    /// becoming one). Photos already in `target` are left alone.
    static func mergeFolder(from source: URL, into target: URL, fileManager: FileManager = .default) {
        guard source != target, fileManager.fileExists(atPath: source.path) else { return }
        let from = PhotoStore(directory: source, fileManager: fileManager)
        let to = PhotoStore(directory: target, fileManager: fileManager)
        for id in from.syncIDs {
            guard to.syncEntry(for: id) == nil, let entry = from.syncEntry(for: id) else { continue }
            for name in [entry.photo.filename, entry.photo.thumbnailFilename] {
                try? fileManager.moveItem(
                    at: source.appendingPathComponent(name),
                    to: target.appendingPathComponent(name)
                )
            }
            if let deletedAt = entry.deletedAt {
                to.trashedPhotos.append(TrashedPhoto(photo: entry.photo, deletedAt: deletedAt))
            } else {
                to.photos.append(entry.photo)
            }
        }
        to.photos.sort { $0.capturedAt > $1.capturedAt }
        to.trashedPhotos.sort { $0.deletedAt > $1.deletedAt }
        try? to.persistMetadata()
        try? fileManager.removeItem(at: source)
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
        try PhotoStore.includeInBackup(directory)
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

    /// Ooko's folders are part of the device's iCloud or computer backup, so a
    /// lost or replaced device gets the kids' things back. They used to be
    /// left out; this also clears that flag on folders made before.
    static func includeInBackup(_ url: URL) throws {
        var values = URLResourceValues()
        values.isExcludedFromBackup = false
        var mutableURL = url
        try mutableURL.setResourceValues(values)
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
