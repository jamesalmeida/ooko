import UIKit
import XCTest
@testable import Ooko

@MainActor
final class LetterSecondOpinionTests: XCTestCase {
    func testMatchesKeepsCaseExceptSameShapeLetters() {
        XCTAssertTrue(LetterSecondOpinion.matches("q", target: "q"))
        XCTAssertTrue(LetterSecondOpinion.matches(" q.", target: "q"))
        XCTAssertFalse(LetterSecondOpinion.matches("Q", target: "q"))
        XCTAssertFalse(LetterSecondOpinion.matches("g", target: "q"))
        XCTAssertFalse(LetterSecondOpinion.matches("none", target: "q"))
        XCTAssertFalse(LetterSecondOpinion.matches("", target: "q"))
        // Same shape, only size differs: either case is fine.
        XCTAssertTrue(LetterSecondOpinion.matches("O", target: "o"))
        XCTAssertTrue(LetterSecondOpinion.matches("s", target: "S"))
        // Digits.
        XCTAssertTrue(LetterSecondOpinion.matches("7", target: "7"))
        XCTAssertTrue(LetterSecondOpinion.matches("O", target: "0"))
        XCTAssertTrue(LetterSecondOpinion.matches("l", target: "1"))
        XCTAssertFalse(LetterSecondOpinion.matches("8", target: "3"))
    }

    func testNearMissNeedsInkOnEveryLetterAndMostOfTheShape() {
        let pass = LetterJudge.Score(precision: 0.9, recall: 0.9, fill: 0, aspect: 1, size: 1, counterFill: 0, counterCount: 0)
        let extraStroke = LetterJudge.Score(precision: 0.6, recall: 0.85, fill: 0.3, aspect: 1.2, size: 1, counterFill: 0, counterCount: 0)
        let fragment = LetterJudge.Score(precision: 0.95, recall: 0.3, fill: 0, aspect: 1, size: 0.5, counterFill: 0, counterCount: 0)
        let scribbleInTheWedge = LetterJudge.Score(
            precision: 0.82, recall: 0.81, fill: 0.15, aspect: 1.06, size: 1.18,
            counterFill: 0.41, counterCount: 349
        )

        XCTAssertTrue(LetterSecondOpinion.isNearMiss([extraStroke]))
        XCTAssertTrue(LetterSecondOpinion.isNearMiss([pass, extraStroke]))
        XCTAssertFalse(LetterSecondOpinion.isNearMiss([fragment]))
        XCTAssertFalse(LetterSecondOpinion.isNearMiss([pass, nil]))
        XCTAssertFalse(LetterSecondOpinion.isNearMiss([scribbleInTheWedge]))
    }

    func testOneCropPerLetter() {
        let size = LetterJudgeTests.padSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let layout = LetterGuideLayout(letter: "Q", mode: .both, size: size)
        let ink = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            layout.drawGlyphs(in: ctx.cgContext, color: .systemYellow)
        }

        let crops = LetterSecondOpinion.letterCrops(of: ink, letter: "Q", mode: .both)
        XCTAssertEqual(crops.count, 2)
        for crop in crops {
            let crop = try? XCTUnwrap(crop)
            XCTAssertNotNil(crop)
            XCTAssertLessThanOrEqual(max(crop?.width ?? 0, crop?.height ?? 0), 384)
        }
    }
}
