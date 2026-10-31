import PencilKit
import UIKit
import XCTest
@testable import Ooko

final class DrawingStoreTests: XCTestCase {
    @MainActor
    func testSaveReloadReplaceAndDelete() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = DrawingStore(directory: directory)
        let first = try store.save(
            drawing: makeDrawing(strokes: 1),
            image: makeTestImage(),
            savedAt: Date(timeIntervalSince1970: 1_000)
        )
        let second = try store.save(
            drawing: makeDrawing(strokes: 2),
            image: makeTestImage(),
            savedAt: Date(timeIntervalSince1970: 2_000)
        )
        XCTAssertEqual(store.drawings.map(\.id), [second.id, first.id])
        XCTAssertNotNil(store.image(for: first))
        XCTAssertNotNil(store.thumbnail(for: first))
        XCTAssertEqual(store.pencilDrawing(for: first)?.strokes.count, 1)

        let reloaded = DrawingStore(directory: directory)
        XCTAssertEqual(reloaded.drawings.map(\.id), [second.id, first.id])

        // Re-opened page saved again: same drawing, newest first, no copy.
        let edited = try reloaded.save(
            drawing: makeDrawing(strokes: 3),
            image: makeTestImage(),
            replacing: first.id,
            savedAt: Date(timeIntervalSince1970: 3_000)
        )
        XCTAssertEqual(edited.id, first.id)
        XCTAssertEqual(reloaded.drawings.map(\.id), [first.id, second.id])
        XCTAssertEqual(reloaded.pencilDrawing(for: first)?.strokes.count, 3)

        // Replacing a drawing that no longer exists makes a new one.
        try reloaded.delete(second)
        XCTAssertNil(reloaded.pencilDrawing(for: second))
        let fresh = try reloaded.save(
            drawing: makeDrawing(strokes: 1),
            image: makeTestImage(),
            replacing: second.id
        )
        XCTAssertNotEqual(fresh.id, second.id)
        XCTAssertEqual(DrawingStore(directory: directory).drawings.map(\.id), [fresh.id, first.id])
    }

    private func makeDrawing(strokes: Int) -> PKDrawing {
        let ink = PKInk(.pen, color: .black)
        return PKDrawing(strokes: (0..<strokes).map { index in
            let y = CGFloat(index * 20 + 10)
            let points = [CGPoint(x: 10, y: y), CGPoint(x: 120, y: y)].enumerated().map { offset, location in
                PKStrokePoint(
                    location: location,
                    timeOffset: TimeInterval(offset) * 0.1,
                    size: CGSize(width: 4, height: 4),
                    opacity: 1,
                    force: 1,
                    azimuth: 0,
                    altitude: .pi / 2
                )
            }
            return PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: .now))
        })
    }

    private func makeTestImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300)).image { context in
            UIColor.white.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        }
    }
}
