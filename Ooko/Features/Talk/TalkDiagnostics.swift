import Foundation

/// The last reason Talk couldn't work, kept for parents. Kids only ever see
/// one calm "Ooko can't talk right now" state; the real reason shows in Settings.
enum TalkDiagnostics {
    static let detailKey = "talkLastProblemDetail"
    static let dateKey = "talkLastProblemDate"

    /// What the child sees and hears, whatever went wrong.
    static let kidMessage = "Ooko can’t talk right now"
    static let kidHint = "Ask a grown-up"
    static let kidSpokenLine = "I can’t talk right now. Ask a grown-up."

    struct Problem: Equatable {
        let detail: String
        let date: Date
    }

    static func record(_ detail: String, at date: Date = .now, defaults: UserDefaults = .standard) {
        defaults.set(detail, forKey: detailKey)
        defaults.set(date.timeIntervalSince1970, forKey: dateKey)
    }

    static func last(defaults: UserDefaults = .standard) -> Problem? {
        guard let detail = defaults.string(forKey: detailKey), !detail.isEmpty else { return nil }
        return Problem(
            detail: detail,
            date: Date(timeIntervalSince1970: defaults.double(forKey: dateKey))
        )
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: detailKey)
        defaults.removeObject(forKey: dateKey)
    }
}
