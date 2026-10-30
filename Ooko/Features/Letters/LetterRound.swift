import Foundation
import UIKit

/// A–Z practice rounds for Letters, in uppercase or lowercase. The round keeps
/// whichever case the current letter is in.
enum LetterRound {
    static let alphabet: [Character] = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")

    static func index(of letter: Character) -> Int {
        alphabet.firstIndex(of: upper(letter)) ?? 0
    }

    static func letter(after letter: Character) -> Character {
        let i = index(of: letter)
        return matchingCase(alphabet[(i + 1) % alphabet.count], of: letter)
    }

    static func letter(before letter: Character) -> Character {
        let i = index(of: letter)
        return matchingCase(alphabet[(i - 1 + alphabet.count) % alphabet.count], of: letter)
    }

    static func randomLetter(excluding current: Character? = nil, lowercase: Bool = false) -> Character {
        var pick = alphabet.randomElement() ?? "A"
        if let current, alphabet.count > 1 {
            while pick == upper(current) {
                pick = alphabet.randomElement() ?? "A"
            }
        }
        return lowercase ? lower(pick) : pick
    }

    static func upper(_ letter: Character) -> Character { Character(letter.uppercased()) }
    static func lower(_ letter: Character) -> Character { Character(letter.lowercased()) }

    static func matchingCase(_ letter: Character, of reference: Character) -> Character {
        reference.isLowercase ? lower(letter) : upper(letter)
    }
}

/// Guide-letter font shared by the pad, the picker, and `LetterJudge`:
/// SF Rounded Bold with the one-storey "a" kids learn to write.
enum LetterGuideFont {
    static func uiFont(size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: .bold)
        let rounded = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        // Stylistic alternatives (type 35) selector 14 = "One storey a".
        let descriptor = rounded.addingAttributes([
            .featureSettings: [[
                UIFontDescriptor.FeatureKey.type: 35,
                UIFontDescriptor.FeatureKey.selector: 14,
            ]],
        ])
        return UIFont(descriptor: descriptor, size: size)
    }
}

/// One spoken coach line. `clip` names a pre-rendered Ooko-voice file in
/// `Resources/LetterVoice` (see `scripts/generate-letter-voice.py`).
struct CoachLine: Equatable {
    let text: String
    let clip: String
}

enum LetterCoachLines {
    // Lowercase rounds get their own intro/guide/blank lines. Practice and praise
    // lines say the letter name the same either way, so they reuse uppercase clips.

    static func introduce(_ letter: Character) -> CoachLine {
        let l = LetterRound.upper(letter)
        if letter.isLowercase {
            return CoachLine(text: "Let’s draw lowercase \(letter)!", clip: "introduce_lower_\(l)")
        }
        return CoachLine(text: "Let’s draw the letter \(l)!", clip: "introduce_\(l)")
    }

    static func showGuide(_ letter: Character) -> CoachLine {
        let l = LetterRound.upper(letter)
        if letter.isLowercase {
            return CoachLine(text: "Here’s lowercase \(letter). Trace it with your crayon.", clip: "guide_lower_\(l)")
        }
        return CoachLine(text: "Here’s \(l). Trace it with your crayon.", clip: "guide_\(l)")
    }

    static func blank(_ letter: Character) -> CoachLine {
        let l = LetterRound.upper(letter)
        if letter.isLowercase {
            return CoachLine(
                text: "Draw lowercase \(letter) on the page, then tap the check.",
                clip: "blank_lower_\(l)"
            )
        }
        return CoachLine(
            text: "Draw \(article(for: l)) \(l) on the page, then tap the check.",
            clip: "blank_\(l)"
        )
    }

    static func needsPractice(_ letter: Character) -> CoachLine {
        practiceLines(letter).randomElement()!
    }

    static func lookingGood(_ letter: Character) -> CoachLine {
        greatLines(letter).randomElement()!
    }

    static func practiceLines(_ letter: Character) -> [CoachLine] {
        let l = LetterRound.upper(letter)
        let lines = [
            CoachLine(text: "Nice try! Look at the \(l) and draw it again.", clip: "practice1_\(l)"),
            CoachLine(text: "Almost! Trace the big \(l) with your crayon.", clip: "practice2_\(l)"),
            CoachLine(text: "Keep going — make your \(l) match the guide.", clip: "practice3_\(l)"),
        ]
        // "the big A" would muddle big vs little letters during a lowercase round.
        return letter.isLowercase ? lines.filter { !$0.clip.hasPrefix("practice2_") } : lines
    }

    static func greatLines(_ letter: Character) -> [CoachLine] {
        let letter = LetterRound.upper(letter)
        return [
            CoachLine(text: "Great \(letter)! Let’s try another letter.", clip: "great1_\(letter)"),
            CoachLine(text: "Yes! That looks like \(article(for: letter)) \(letter). Next one!", clip: "great2_\(letter)"),
            CoachLine(text: "Awesome writing! Ready for the next letter?", clip: "great3"),
        ]
    }

    /// Every line Letters can speak — the voice generator and tests walk this.
    static var allLines: [CoachLine] {
        var lines: [CoachLine] = []
        for letter in LetterRound.alphabet {
            for form in [letter, LetterRound.lower(letter)] {
                lines.append(introduce(form))
                lines.append(showGuide(form))
                lines.append(blank(form))
                lines += practiceLines(form)
                lines += greatLines(form)
            }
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
