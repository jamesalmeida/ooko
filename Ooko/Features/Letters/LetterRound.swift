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

enum LetterCoachLines {
    static func introduce(_ letter: Character) -> String {
        "Let’s draw the letter \(letter)!"
    }

    static func showGuide(_ letter: Character) -> String {
        "Here’s \(letter). Trace it with your crayon."
    }

    static func blank(_ letter: Character) -> String {
        "Draw a \(letter) on the page, then tap the check."
    }

    static func needsPractice(_ letter: Character) -> String {
        [
            "Nice try! Look at the \(letter) and draw it again.",
            "Almost! Trace the big \(letter) with your crayon.",
            "Keep going — make your \(letter) match the guide.",
        ].randomElement()!
    }

    static func lookingGood(_ letter: Character) -> String {
        [
            "Great \(letter)! Let’s try another letter.",
            "Yes! That looks like a \(letter). Next one!",
            "Awesome writing! Ready for the next letter?",
        ].randomElement()!
    }

    // Short on-screen chips — voice still uses the full lines above.
    static func chipIntroduce(_ letter: Character) -> String { "Draw \(letter)" }
    static func chipTrace(_ letter: Character) -> String { "Trace \(letter)" }
    static let chipDrawFirst = "Draw first"
    static let chipTryAgain = "Try again"
    static let chipGreat = "Great!"
}
