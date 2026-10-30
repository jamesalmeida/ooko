import Foundation

/// Uppercase A–Z practice rounds for Letters.
enum LetterRound {
    static let alphabet: [Character] = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")

    static func index(of letter: Character) -> Int {
        alphabet.firstIndex(of: letter) ?? 0
    }

    static func letter(after letter: Character) -> Character {
        let i = index(of: letter)
        return alphabet[(i + 1) % alphabet.count]
    }

    static func letter(before letter: Character) -> Character {
        let i = index(of: letter)
        return alphabet[(i - 1 + alphabet.count) % alphabet.count]
    }

    static func randomLetter(excluding current: Character? = nil) -> Character {
        var pick = alphabet.randomElement() ?? "A"
        if let current, alphabet.count > 1 {
            while pick == current {
                pick = alphabet.randomElement() ?? "A"
            }
        }
        return pick
    }
}

/// One spoken coach line. `clip` names a pre-rendered Ooko-voice file in
/// `Resources/LetterVoice` (see `scripts/generate-letter-voice.py`).
struct CoachLine: Equatable {
    let text: String
    let clip: String
}

enum LetterCoachLines {
    static func introduce(_ letter: Character) -> CoachLine {
        CoachLine(text: "Let’s draw the letter \(letter)!", clip: "introduce_\(letter)")
    }

    static func showGuide(_ letter: Character) -> CoachLine {
        CoachLine(text: "Here’s \(letter). Trace it with your crayon.", clip: "guide_\(letter)")
    }

    static func blank(_ letter: Character) -> CoachLine {
        CoachLine(
            text: "Draw \(article(for: letter)) \(letter) on the page, then tap the check.",
            clip: "blank_\(letter)"
        )
    }

    static func needsPractice(_ letter: Character) -> CoachLine {
        practiceLines(letter).randomElement()!
    }

    static func lookingGood(_ letter: Character) -> CoachLine {
        greatLines(letter).randomElement()!
    }

    static func practiceLines(_ letter: Character) -> [CoachLine] {
        [
            CoachLine(text: "Nice try! Look at the \(letter) and draw it again.", clip: "practice1_\(letter)"),
            CoachLine(text: "Almost! Trace the big \(letter) with your crayon.", clip: "practice2_\(letter)"),
            CoachLine(text: "Keep going — make your \(letter) match the guide.", clip: "practice3_\(letter)"),
        ]
    }

    static func greatLines(_ letter: Character) -> [CoachLine] {
        [
            CoachLine(text: "Great \(letter)! Let’s try another letter.", clip: "great1_\(letter)"),
            CoachLine(text: "Yes! That looks like \(article(for: letter)) \(letter). Next one!", clip: "great2_\(letter)"),
            CoachLine(text: "Awesome writing! Ready for the next letter?", clip: "great3"),
        ]
    }

    /// Every line Letters can speak — the voice generator and tests walk this.
    static var allLines: [CoachLine] {
        var lines: [CoachLine] = []
        for letter in LetterRound.alphabet {
            lines.append(introduce(letter))
            lines.append(showGuide(letter))
            lines.append(blank(letter))
            lines += practiceLines(letter)
            lines += greatLines(letter)
        }
        var seen = Set<String>()
        return lines.filter { seen.insert($0.clip).inserted }
    }

    /// "an A", "an F", "a B" — letter names that start with a vowel sound take "an".
    static func article(for letter: Character) -> String {
        "AEFHILMNORSX".contains(letter) ? "an" : "a"
    }

    // Short on-screen chips — voice still uses the full lines above.
    static func chipIntroduce(_ letter: Character) -> String { "Draw \(letter)" }
    static func chipTrace(_ letter: Character) -> String { "Trace \(letter)" }
    static let chipDrawFirst = "Draw first"
    static let chipTryAgain = "Try again"
    static let chipGreat = "Great!"
}
