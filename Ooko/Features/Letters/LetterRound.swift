import Foundation

/// A–Z practice rounds for Letters. Rounds always track the uppercase base
/// letter; `LetterCaseMode` decides what the kid actually draws.
enum LetterRound {
    static let alphabet: [Character] = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")

    static func index(of letter: Character) -> Int {
        alphabet.firstIndex(of: upper(letter)) ?? 0
    }

    static func letter(after letter: Character) -> Character {
        alphabet[(index(of: letter) + 1) % alphabet.count]
    }

    static func letter(before letter: Character) -> Character {
        alphabet[(index(of: letter) - 1 + alphabet.count) % alphabet.count]
    }

    static func randomLetter(excluding current: Character? = nil) -> Character {
        var pick = alphabet.randomElement() ?? "A"
        if let current, alphabet.count > 1 {
            while pick == upper(current) {
                pick = alphabet.randomElement() ?? "A"
            }
        }
        return pick
    }

    static func upper(_ letter: Character) -> Character { Character(letter.uppercased()) }
    static func lower(_ letter: Character) -> Character { Character(letter.lowercased()) }
}

/// Big letters, little letters, or both side by side ("Aa").
enum LetterCaseMode: String, CaseIterable, Identifiable {
    case upper
    case lower
    case both

    var id: String { rawValue }

    /// What the kid draws for a base letter, one entry per glyph on the pad.
    func glyphs(for letter: Character) -> [String] {
        let base = LetterRound.upper(letter)
        switch self {
        case .upper: return [String(base)]
        case .lower: return [String(LetterRound.lower(base))]
        case .both: return [String(base), String(LetterRound.lower(base))]
        }
    }

    func text(for letter: Character) -> String {
        glyphs(for: letter).joined()
    }

    var switchTitle: String {
        switch self {
        case .upper: "ABC"
        case .lower: "abc"
        case .both: "Aa"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .upper: "Big letters"
        case .lower: "Little letters"
        case .both: "Big and little letters"
        }
    }
}

/// One spoken coach line. `clip` names a pre-rendered Ooko-voice file in
/// `Resources/LetterVoice` (see `scripts/generate-letter-voice.py`).
struct CoachLine: Equatable {
    let text: String
    let clip: String
}

enum LetterCoachLines {
    // Each mode has its own intro/guide/blank lines. Practice and praise lines
    // say the letter name the same either way, so they reuse uppercase clips.

    static func introduce(_ letter: Character, mode: LetterCaseMode) -> CoachLine {
        let l = LetterRound.upper(letter)
        let lo = LetterRound.lower(l)
        switch mode {
        case .upper:
            return CoachLine(text: "Let’s draw the letter \(l)!", clip: "introduce_\(l)")
        case .lower:
            return CoachLine(text: "Let’s draw lowercase \(lo)!", clip: "introduce_lower_\(l)")
        case .both:
            return CoachLine(text: "Let’s draw big \(l) and little \(lo)!", clip: "introduce_both_\(l)")
        }
    }

    static func showGuide(_ letter: Character, mode: LetterCaseMode) -> CoachLine {
        let l = LetterRound.upper(letter)
        let lo = LetterRound.lower(l)
        switch mode {
        case .upper:
            return CoachLine(text: "Here’s \(l). Trace it with your crayon.", clip: "guide_\(l)")
        case .lower:
            return CoachLine(text: "Here’s lowercase \(lo). Trace it with your crayon.", clip: "guide_lower_\(l)")
        case .both:
            return CoachLine(
                text: "Here’s big \(l) and little \(lo). Trace them with your crayon.",
                clip: "guide_both_\(l)"
            )
        }
    }

    static func blank(_ letter: Character, mode: LetterCaseMode) -> CoachLine {
        let l = LetterRound.upper(letter)
        let lo = LetterRound.lower(l)
        switch mode {
        case .upper:
            return CoachLine(
                text: "Draw \(article(for: l)) \(l) on the page, then tap the check.",
                clip: "blank_\(l)"
            )
        case .lower:
            return CoachLine(
                text: "Draw lowercase \(lo) on the page, then tap the check.",
                clip: "blank_lower_\(l)"
            )
        case .both:
            return CoachLine(
                text: "Draw big \(l) and little \(lo), then tap the check.",
                clip: "blank_both_\(l)"
            )
        }
    }

    static func needsPractice(_ letter: Character, mode: LetterCaseMode) -> CoachLine {
        practiceLines(letter, mode: mode).randomElement()!
    }

    static func lookingGood(_ letter: Character) -> CoachLine {
        greatLines(letter).randomElement()!
    }

    static func practiceLines(_ letter: Character, mode: LetterCaseMode) -> [CoachLine] {
        let l = LetterRound.upper(letter)
        let lines = [
            CoachLine(text: "Nice try! Look at the \(l) and draw it again.", clip: "practice1_\(l)"),
            CoachLine(text: "Almost! Trace the big \(l) with your crayon.", clip: "practice2_\(l)"),
            CoachLine(text: "Keep going — make your \(l) match the guide.", clip: "practice3_\(l)"),
        ]
        // "the big A" would muddle big vs little letters outside uppercase rounds.
        return mode == .upper ? lines : lines.filter { !$0.clip.hasPrefix("practice2_") }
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
            for mode in LetterCaseMode.allCases {
                lines.append(introduce(letter, mode: mode))
                lines.append(showGuide(letter, mode: mode))
                lines.append(blank(letter, mode: mode))
                lines += practiceLines(letter, mode: mode)
            }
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
    static func chipIntroduce(_ target: String) -> String { "Draw \(target)" }
    static func chipTrace(_ target: String) -> String { "Trace \(target)" }
    static let chipDrawFirst = "Draw first"
    static let chipTryAgain = "Try again"
    static let chipGreat = "Great!"
    static let chipLookingCloser = "Ooko is looking…"
}
