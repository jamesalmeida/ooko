import Foundation

/// Last line of defence on what Ooko says out loud.
///
/// The fixed safety rules (`TalkPromptSettings.safetyRules`) do the real work.
/// This catches the rare reply that ignores them: if the transcript contains a
/// word no reply to a young child should, the audio stops and Ooko says
/// `fallbackLine` instead.
///
/// The list is short on purpose and holds only words with no innocent use at
/// this age. Words that turn up in real answers about animals and nature
/// ("kill", "blood", "naked" mole rat) are left to the model.
enum TalkReplyFilter {
    static let fallbackLine = "Let’s talk about something else."

    private static let blockedWords: Set<String> = [
        // Swearing
        "fuck", "fucking", "fucked", "fucker", "motherfucker", "shit", "shitty", "bullshit",
        "bitch", "bitches", "asshole", "bastard", "dickhead", "cunt", "piss",
        "pissed", "slut", "whore", "damn", "goddamn", "crap",
        // Sexual
        "sex", "sexy", "sexual", "porn", "porno", "pornography", "orgasm", "erotic",
        "masturbate", "masturbation", "condom", "horny",
        // Violence with no nature-fact reading
        "murder", "murdered", "murderer", "suicide", "rape", "raped", "rapist", "gore",
        "torture", "stabbed", "strangle", "behead",
        // Drugs
        "cocaine", "heroin", "meth", "methamphetamine", "marijuana", "vodka", "whiskey",
    ]

    static func shouldBlock(_ text: String) -> Bool {
        text.lowercased()
            .components(separatedBy: CharacterSet.letters.inverted)
            .contains { blockedWords.contains($0) }
    }
}
