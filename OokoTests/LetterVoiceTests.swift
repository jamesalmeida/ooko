import AVFoundation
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

        // 26 × (8 uppercase + 3 lowercase-only) + 1 shared praise line.
        XCTAssertEqual(lines.count, 26 * 11 + 1)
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

final class LetterRoundTests: XCTestCase {
    func testRoundsKeepTheirCase() {
        XCTAssertEqual(LetterRound.letter(after: "A"), "B")
        XCTAssertEqual(LetterRound.letter(after: "a"), "b")
        XCTAssertEqual(LetterRound.letter(after: "z"), "a")
        XCTAssertEqual(LetterRound.letter(before: "a"), "z")
        for _ in 0..<20 {
            let pick = LetterRound.randomLetter(excluding: "q", lowercase: true)
            XCTAssertTrue(pick.isLowercase)
            XCTAssertNotEqual(pick, "q")
        }
    }

    @MainActor
    func testLowercaseLinesSkipBigLetterWording() {
        XCTAssertFalse(LetterCoachLines.practiceLines("a").contains { $0.text.contains("big") })
        XCTAssertEqual(LetterCoachLines.introduce("a").clip, "introduce_lower_A")
        XCTAssertEqual(LetterCoachLines.lookingGood("a").clip.hasSuffix("_A") || LetterCoachLines.lookingGood("a").clip == "great3", true)
    }
}

@MainActor
final class LetterVoicePlaybackTests: XCTestCase {
    func testClipActuallyPlays() async throws {
        let player = LetterVoicePlayer()
        var finished = false
        player.speak(LetterCoachLines.introduce("A")) { finished = true }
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
