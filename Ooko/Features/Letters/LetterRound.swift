import Foundation

/// A–Z (and 0–9) practice rounds for Letters. Letter rounds track the uppercase
/// base letter; `LetterCaseMode` decides what the kid actually draws. Number
/// rounds track the digit.
enum LetterRound {
    static let alphabet: [Character] = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    static let digits: [Character] = Array("0123456789")

    /// What a round walks through: digits for numbers, otherwise the alphabet.
    static func characters(for mode: LetterCaseMode) -> [Character] {
        mode == .numbers ? digits : alphabet
    }

    /// `letter` if this mode has it, else the mode's first (switching ABC ↔ 123).
    static func normalized(_ letter: Character, for mode: LetterCaseMode) -> Character {
        let set = characters(for: mode)
        return set.contains(upper(letter)) ? upper(letter) : set[0]
    }

    static func index(of letter: Character, in mode: LetterCaseMode = .upper) -> Int {
        characters(for: mode).firstIndex(of: upper(letter)) ?? 0
    }

    static func letter(after letter: Character, in mode: LetterCaseMode = .upper) -> Character {
        let set = characters(for: mode)
        return set[(index(of: letter, in: mode) + 1) % set.count]
    }

    static func letter(before letter: Character, in mode: LetterCaseMode = .upper) -> Character {
        let set = characters(for: mode)
        return set[(index(of: letter, in: mode) - 1 + set.count) % set.count]
    }

    static func randomLetter(excluding current: Character? = nil, in mode: LetterCaseMode = .upper) -> Character {
        let set = characters(for: mode)
        var pick = set.randomElement() ?? set[0]
        if let current, set.count > 1 {
            while pick == upper(current) {
                pick = set.randomElement() ?? set[0]
            }
        }
        return pick
    }

    static func upper(_ letter: Character) -> Character { Character(letter.uppercased()) }
    static func lower(_ letter: Character) -> Character { Character(letter.lowercased()) }
}

/// Big letters, little letters, both side by side ("Aa"), or numbers 0–9.
enum LetterCaseMode: String, CaseIterable, Identifiable {
    case upper
    case lower
    case both
    case numbers

    var id: String { rawValue }

    /// What the kid draws for a base letter, one entry per glyph on the pad.
    func glyphs(for letter: Character) -> [String] {
        let base = LetterRound.upper(letter)
        switch self {
        case .upper, .numbers: return [String(base)]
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
        case .numbers: "123"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .upper: "Big letters"
        case .lower: "Little letters"
        case .both: "Big and little letters"
        case .numbers: "Numbers"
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
        if letter.isNumber {
            return CoachLine(text: "Let’s draw the number \(letter)!", clip: "introduce_num_\(letter)")
        }
        let l = LetterRound.upper(letter)
        let lo = LetterRound.lower(l)
        switch mode {
        case .upper, .numbers:
            return CoachLine(text: "Let’s draw the letter \(l)!", clip: "introduce_\(l)")
        case .lower:
            return CoachLine(text: "Let’s draw lowercase \(lo)!", clip: "introduce_lower_\(l)")
        case .both:
            return CoachLine(text: "Let’s draw big \(l) and little \(lo)!", clip: "introduce_both_\(l)")
        }
    }

    static func showGuide(_ letter: Character, mode: LetterCaseMode) -> CoachLine {
        if letter.isNumber {
            return CoachLine(text: "Here’s \(letter). Trace it with your crayon.", clip: "guide_num_\(letter)")
        }
        let l = LetterRound.upper(letter)
        let lo = LetterRound.lower(l)
        switch mode {
        case .upper, .numbers:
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
        if letter.isNumber {
            return CoachLine(
                text: "Draw \(article(for: letter)) \(letter) on the page, then tap the check.",
                clip: "blank_num_\(letter)"
            )
        }
        let l = LetterRound.upper(letter)
        let lo = LetterRound.lower(l)
        switch mode {
        case .upper, .numbers:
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
        if letter.isNumber {
            return [
                CoachLine(text: "Nice try! Look at the \(letter) and draw it again.", clip: "practice1_num_\(letter)"),
                CoachLine(text: "Almost! Trace the \(letter) with your crayon.", clip: "practice2_num_\(letter)"),
                CoachLine(text: "Keep going — make your \(letter) match the guide.", clip: "practice3_num_\(letter)"),
            ]
        }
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
        if letter.isNumber {
            return [
                CoachLine(text: "You made \(article(for: letter)) \(letter)! You took your time with that one.", clip: "great1_num_\(letter)"),
                CoachLine(text: "Yes! That looks like \(article(for: letter)) \(letter). Next one!", clip: "great2_num_\(letter)"),
                CoachLine(text: "You worked hard on that. Ready for the next number?", clip: "great3_num"),
            ]
        }
        let letter = LetterRound.upper(letter)
        return [
            CoachLine(text: "You made \(article(for: letter)) \(letter)! You took your time with that one.", clip: "great1_\(letter)"),
            CoachLine(text: "Yes! That looks like \(article(for: letter)) \(letter). Next one!", clip: "great2_\(letter)"),
            CoachLine(text: "You worked hard on that. Ready for the next letter?", clip: "great3"),
        ]
    }

    /// Every few letters or numbers they get right, Ooko notices the effort
    /// instead of the usual praise.
    static let milestoneEvery = 20

    static let milestoneLines: [CoachLine] = [
        CoachLine(text: "Wow, you really like learning!", clip: "milestone1"),
        CoachLine(text: "You’ve practiced a whole bunch today. You’re really putting in the effort.", clip: "milestone2"),
        CoachLine(text: "You keep going and going. I love how hard you’re working.", clip: "milestone3"),
        CoachLine(text: "Look at all that practice! You’re getting better every time.", clip: "milestone4"),
    ]

    /// The effort line for this many successes this visit, or nil between
    /// milestones. Walks the lines in order so none repeats back to back.
    static func milestone(after successes: Int) -> CoachLine? {
        guard successes > 0, successes % milestoneEvery == 0 else { return nil }
        return milestoneLines[(successes / milestoneEvery - 1) % milestoneLines.count]
    }

    /// Every line Letters can speak — the voice generator and tests walk this.
    static var allLines: [CoachLine] {
        var lines: [CoachLine] = []
        for letter in LetterRound.alphabet {
            for mode in LetterCaseMode.allCases where mode != .numbers {
                lines.append(introduce(letter, mode: mode))
                lines.append(showGuide(letter, mode: mode))
                lines.append(blank(letter, mode: mode))
                lines += practiceLines(letter, mode: mode)
            }
            lines += greatLines(letter)
        }
        for digit in LetterRound.digits {
            lines.append(introduce(digit, mode: .numbers))
            lines.append(showGuide(digit, mode: .numbers))
            lines.append(blank(digit, mode: .numbers))
            lines += practiceLines(digit, mode: .numbers)
            lines += greatLines(digit)
        }
        lines += milestoneLines
        var seen = Set<String>()
        return lines.filter { seen.insert($0.clip).inserted }
    }

    /// "an A", "an F", "a B", "an 8" — names that start with a vowel sound take "an".
    static func article(for letter: Character) -> String {
        "AEFHILMNORSX8".contains(letter) ? "an" : "a"
    }

    // Short on-screen chips — voice still uses the full lines above.
    static func chipIntroduce(_ target: String) -> String { "Draw \(target)" }
    static func chipTrace(_ target: String) -> String { "Trace \(target)" }
    static let chipDrawFirst = "Draw first"
    static let chipTryAgain = "Try again"
    static let chipGreat = "You did it!"
    static let chipLookingCloser = "Ooko is looking…"
}
