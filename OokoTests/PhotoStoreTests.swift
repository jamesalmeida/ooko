import XCTest
import UIKit
@testable import Ooko

final class PhotoStoreTests: XCTestCase {
    @MainActor
    func testSaveReloadSoftDeleteRestoreAndPurge() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let image = makeTestImage()
        let store = PhotoStore(directory: directory)
        let photo = try store.save(
            image: image,
            capturedAt: Date(timeIntervalSince1970: 1_000)
        )

        XCTAssertEqual(store.photos, [photo])
        XCTAssertNotNil(store.image(for: photo))
        XCTAssertNotNil(store.thumbnail(for: photo))

        let reloaded = PhotoStore(directory: directory)
        XCTAssertEqual(reloaded.photos, [photo])

        try reloaded.delete(photo)
        XCTAssertTrue(reloaded.photos.isEmpty)
        XCTAssertEqual(reloaded.trashedPhotos.map(\.id), [photo.id])
        XCTAssertNotNil(reloaded.image(for: photo))

        let afterDelete = PhotoStore(directory: directory)
        XCTAssertTrue(afterDelete.photos.isEmpty)
        XCTAssertEqual(afterDelete.trashedPhotos.map(\.id), [photo.id])

        let trashed = try XCTUnwrap(afterDelete.trashedPhotos.first)
        try afterDelete.restore(trashed)
        XCTAssertEqual(afterDelete.photos.map(\.id), [photo.id])
        XCTAssertTrue(afterDelete.trashedPhotos.isEmpty)

        try afterDelete.delete(photo)
        let trashedAgain = try XCTUnwrap(afterDelete.trashedPhotos.first)
        try afterDelete.purge(trashedAgain)
        XCTAssertTrue(afterDelete.trashedPhotos.isEmpty)
        XCTAssertNil(afterDelete.image(for: photo))
    }

    @MainActor
    func testTrashExpiresAfterThirtyDays() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = PhotoStore(directory: directory)
        let photo = try store.save(image: makeTestImage())

        let oldDeletion = Date().addingTimeInterval(-31 * 24 * 60 * 60)
        try store.delete(photo, deletedAt: oldDeletion)
        XCTAssertEqual(store.trashedPhotos.count, 1)

        try store.purgeExpiredTrash()
        XCTAssertTrue(store.trashedPhotos.isEmpty)
        XCTAssertNil(store.image(for: photo))
    }

    private func makeTestImage() -> UIImage {
        UIGraphicsImageRenderer(
            size: CGSize(width: 640, height: 480)
        ).image { context in
            UIColor.systemBlue.setFill()
            context.cgContext.fill(
                CGRect(x: 0, y: 0, width: 640, height: 480)
            )
        }
    }
}
