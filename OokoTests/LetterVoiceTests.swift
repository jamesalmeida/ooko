import AVFoundation
import UIKit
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

        // 26 × (8 uppercase + 3 lowercase-only + 3 big-and-little) + 1 shared praise line,
        // plus 10 digits × 8 + 1 shared number praise line, plus the effort lines.
        XCTAssertEqual(lines.count, 26 * 14 + 1 + 10 * 8 + 1 + LetterCoachLines.milestoneLines.count)
        for line in lines {
            XCTAssertEqual(manifest[line.clip], line.text, "Clip text drifted: \(line.clip)")
            XCTAssertNotNil(LetterVoicePlayer.url(for: line.clip), "Missing clip: \(line.clip)")
        }
    }

    func testEffortLineEveryFewSuccessesWithoutRepeats() {
        let every = LetterCoachLines.milestoneEvery
        XCTAssertNil(LetterCoachLines.milestone(after: 0))
        XCTAssertNil(LetterCoachLines.milestone(after: every - 1))
        XCTAssertEqual(LetterCoachLines.milestone(after: every)?.clip, "milestone1")
        XCTAssertNil(LetterCoachLines.milestone(after: every + 1))
        var last: String?
        for n in 1...12 {
            let clip = LetterCoachLines.milestone(after: n * every)?.clip
            XCTAssertNotNil(clip)
            XCTAssertNotEqual(clip, last)
            last = clip
        }
    }

    func testArticleMatchesLetterName() {
        XCTAssertEqual(LetterCoachLines.article(for: "A"), "an")
        XCTAssertEqual(LetterCoachLines.article(for: "F"), "an")
        XCTAssertEqual(LetterCoachLines.article(for: "B"), "a")
        XCTAssertEqual(LetterCoachLines.article(for: "U"), "a")
        XCTAssertEqual(LetterCoachLines.article(for: "8"), "an")
        XCTAssertEqual(LetterCoachLines.article(for: "7"), "a")
    }
}

final class LetterRoundTests: XCTestCase {
    func testRoundsWalkTheAlphabet() {
        XCTAssertEqual(LetterRound.letter(after: "A"), "B")
        XCTAssertEqual(LetterRound.letter(after: "Z"), "A")
        XCTAssertEqual(LetterRound.letter(before: "A"), "Z")
        for _ in 0..<20 {
            XCTAssertNotEqual(LetterRound.randomLetter(excluding: "Q"), "Q")
        }
        XCTAssertEqual(LetterRound.letter(after: "9", in: .numbers), "0")
        XCTAssertEqual(LetterRound.letter(before: "0", in: .numbers), "9")
        XCTAssertTrue(LetterRound.digits.contains(LetterRound.randomLetter(excluding: "3", in: .numbers)))
        XCTAssertEqual(LetterRound.normalized("Q", for: .numbers), "0")
        XCTAssertEqual(LetterRound.normalized("7", for: .upper), "A")
        XCTAssertEqual(LetterRound.normalized("q", for: .lower), "Q")
    }

    func testModesDescribeWhatIsDrawn() {
        XCTAssertEqual(LetterCaseMode.upper.text(for: "G"), "G")
        XCTAssertEqual(LetterCaseMode.lower.text(for: "G"), "g")
        XCTAssertEqual(LetterCaseMode.both.text(for: "G"), "Gg")
    }

    @MainActor
    func testLinesPerMode() {
        XCTAssertEqual(LetterCoachLines.introduce("A", mode: .lower).clip, "introduce_lower_A")
        XCTAssertEqual(LetterCoachLines.introduce("A", mode: .both).clip, "introduce_both_A")
        XCTAssertFalse(LetterCoachLines.practiceLines("A", mode: .lower).contains { $0.text.contains("big") })
        XCTAssertFalse(LetterCoachLines.practiceLines("A", mode: .both).contains { $0.text.contains("big") })
        XCTAssertEqual(LetterCoachLines.practiceLines("A", mode: .upper).count, 3)
    }

    /// Lines sit in order, descenders hang below the baseline, and size doesn't
    /// change between letters (so the lines don't jump).
    func testGuideLayoutLinesAndStability() {
        let size = CGSize(width: 700, height: 450)
        for mode in LetterCaseMode.allCases {
            let a = LetterGuideLayout(letter: "A", mode: mode, size: size)
            let w = LetterGuideLayout(letter: "W", mode: mode, size: size)
            XCTAssertLessThan(a.topLineY, a.midLineY)
            XCTAssertLessThan(a.midLineY, a.baselineY)
            XCTAssertLessThan(a.baselineY, a.descenderY)
            XCTAssertEqual(a.baselineY, w.baselineY, accuracy: 0.001)
            XCTAssertEqual(a.font.pointSize, w.font.pointSize, accuracy: 0.001)
            XCTAssertGreaterThan(a.topLineY, 0)
            XCTAssertLessThan(a.descenderY, size.height)
            for glyph in w.glyphs {
                XCTAssertGreaterThanOrEqual(glyph.x, 0)
                XCTAssertLessThanOrEqual(glyph.x + glyph.width, size.width)
            }
        }
        XCTAssertEqual(LetterGuideLayout(letter: "A", mode: .both, size: size).glyphs.map(\.text), ["A", "a"])
    }

    /// In big + little mode, drawing only one of the pair isn't enough.
    func testBothModeNeedsBothLetters() {
        let size = CGSize(width: 700, height: 450)
        let layout = LetterGuideLayout(letter: "A", mode: .both, size: size)
        func ink(_ indices: Set<Int>) -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                layout.drawGlyphs(in: ctx.cgContext, color: .red, only: indices)
            }
        }
        XCTAssertEqual(LetterJudge.evaluate(inkImage: ink([0, 1]), letter: "A", mode: .both), .lookingGood)
        XCTAssertEqual(LetterJudge.evaluate(inkImage: ink([0]), letter: "A", mode: .both), .needsPractice)
        XCTAssertEqual(LetterJudge.evaluate(inkImage: ink([]), letter: "A", mode: .both), .blank)
    }
}

@MainActor
final class LetterVoicePlaybackTests: XCTestCase {
    func testClipActuallyPlays() async throws {
        let player = LetterVoicePlayer()
        var finished = false
        player.speak(LetterCoachLines.introduce("A", mode: .upper)) { finished = true }
        XCTAssertTrue(player.isPlayingClip, "Clip did not start playing")
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertTrue(player.isPlayingClip, "Clip stopped early")
        XCTAssertGreaterThan(player.clipTime, 0.3, "Playback clock not advancing")
        XCTAssertFalse(finished)
        try await Task.sleep(for: .seconds(2.5))
        XCTAssertTrue(finished, "onFinished never fired")
        // Media playback normally; Talk's session when media volume is muted.
        let category = AVAudioSession.sharedInstance().category
        XCTAssertTrue(category == .playback || category == .playAndRecord, "Unexpected category \(category)")
    }
}
