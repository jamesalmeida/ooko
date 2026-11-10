import CoreText
import UIKit
import XCTest
@testable import Ooko

final class OokoTypographyTests: XCTestCase {
    func testInternLoadsWithWeightAndOpticalSize() {
        let font = OokoTypography.uiFont(size: 32, weight: .bold, opticalSize: 32)
        XCTAssertTrue(
            OokoTypography.isIntern(font),
            "Expected Intern, got \(font.fontName) / \(font.familyName)"
        )
        if let variation = OokoTypography.variation(of: font) {
            XCTAssertEqual(variation.weight, 700, accuracy: 1.5)
            XCTAssertEqual(variation.opticalSize, 32, accuracy: 0.75)
        } else {
            // Named-instance fallback (opsz stays at the text default of 14).
            XCTAssertEqual(font.fontName, "Intern-Bold")
        }
    }

    func testGuideDrawsSingleStoryA() {
        let guide = LetterGuideFont.uiFont(size: 80)
        XCTAssertTrue(OokoTypography.isIntern(guide), "Guide fell back to \(guide.fontName)")
        let singleStory = GuideDrawing.singleStoryAGlyph(in: guide)
        let doubleStory = OokoTypography.glyphIdentifier("a", font: guide)
        XCTAssertNotEqual(singleStory, 0, "Intern is missing glyph a.1")
        XCTAssertNotEqual(singleStory, doubleStory, "a.1 should not be the default double-story a")
        // What the pad paints, not CTFontGetGlyphsForCharacters (that API skips cv11).
        XCTAssertEqual(GuideDrawing.drawnGlyph("a", font: guide), singleStory)
        let reference = LetterGuideFont.referenceFont(matching: guide)
        XCTAssertEqual(GuideDrawing.drawnGlyph("a", font: reference), GuideDrawing.singleStoryAGlyph(in: reference))
    }

    func testNonLatinFallsBackOffIntern() {
        let font = OokoTypography.uiFont(size: 20, weight: .bold)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: "A你", attributes: [.font: font])
        )
        let runs = CTLineGetGlyphRuns(line) as NSArray
        var sawIntern = false
        var sawFallback = false
        for index in 0..<runs.count {
            let run = runs[index] as! CTRun
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = attributes[kCTFontAttributeName] as! UIFont
            if OokoTypography.isIntern(runFont) {
                sawIntern = true
            } else {
                sawFallback = true
            }
        }
        XCTAssertTrue(sawIntern, "Latin run should stay on Intern")
        XCTAssertTrue(sawFallback, "CJK should fall back off Intern, not draw .notdef")
    }

    func testDynamicTypeScalesNonGlyphText() {
        let traits = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: 18, compatibleWith: traits)
        XCTAssertGreaterThan(scaled, 18)
        let font = OokoTypography.scaledFont(size: 18, weight: .bold, relativeTo: .body, compatibleWith: traits)
        XCTAssertEqual(font.pointSize, scaled, accuracy: 0.5)
    }

    func testGuideLayoutMetricsStayFiniteForEveryCharacter() {
        let size = CGSize(width: 640, height: 450)
        for mode in LetterCaseMode.allCases {
            for letter in LetterRound.characters(for: mode) {
                let layout = LetterGuideLayout(letter: letter, mode: mode, size: size)
                XCTAssertTrue(OokoTypography.isIntern(layout.font), mode.text(for: letter))
                XCTAssertGreaterThan(layout.font.pointSize, 10, mode.text(for: letter))
                XCTAssertLessThan(layout.topLineY, layout.baselineY, mode.text(for: letter))
                XCTAssertLessThan(layout.midLineY, layout.baselineY, mode.text(for: letter))
                XCTAssertGreaterThanOrEqual(layout.baselineRuleY, layout.baselineY, mode.text(for: letter))
                XCTAssertGreaterThan(layout.descenderY, layout.baselineY, mode.text(for: letter))
                XCTAssertEqual(layout.glyphs.count, mode.glyphs(for: letter).count)
                for glyph in layout.glyphs {
                    XCTAssertGreaterThan(glyph.width, 0, mode.text(for: letter))
                    XCTAssertTrue(glyph.x.isFinite)
                }
            }
        }
    }
}
