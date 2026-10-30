import XCTest
@testable import Ooko

@MainActor
final class LetterVoiceTests: XCTestCase {
    /// Every spoken Letters line ships a pre-rendered clip whose recorded text matches.
    /// If this fails after editing LetterCoachLines, re-run scripts/generate-letter-voice.py.
    func testEveryCoachLineHasMatchingClip() throws {
        let url = try XCTUnwrap(
            Bundle.main.url(forResource: "manifest", withExtension: "json", subdirectory: "LetterVoice")
        )
        let manifest = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        let lines = LetterCoachLines.allLines

        XCTAssertEqual(lines.count, 26 * 8 + 1)
        for line in lines {
            XCTAssertEqual(manifest[line.clip], line.text, "Clip text drifted: \(line.clip)")
            XCTAssertNotNil(LetterVoicePlayer.url(for: line.clip), "Missing clip: \(line.clip)")
        }
    }

    func testArticleMatchesLetterName() {
        XCTAssertEqual(LetterCoachLines.article(for: "A"), "an")
        XCTAssertEqual(LetterCoachLines.article(for: "F"), "an")
        XCTAssertEqual(LetterCoachLines.article(for: "B"), "a")
        XCTAssertEqual(LetterCoachLines.article(for: "U"), "a")
    }
}
