import XCTest
import UIKit
@testable import Ooko

final class PhotoStoreTests: XCTestCase {
    @MainActor
    func testSaveReloadAndDeletePhoto() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let image = UIGraphicsImageRenderer(
            size: CGSize(width: 640, height: 480)
        ).image { context in
            UIColor.systemBlue.setFill()
            context.cgContext.fill(
                CGRect(x: 0, y: 0, width: 640, height: 480)
            )
        }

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

        let emptyReload = PhotoStore(directory: directory)
        XCTAssertTrue(emptyReload.photos.isEmpty)
    }
}
