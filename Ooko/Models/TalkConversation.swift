import Foundation

/// One visit to Talk: what the child said and what Ooko answered, as text.
/// Audio is never stored.
struct TalkConversation: Codable, Identifiable, Equatable {
    let id: UUID
    let startedAt: Date
    var endedAt: Date
    /// Which voice model answered (`TalkModelSettings.Model.title`).
    var modelTitle: String
    var turns: [TalkTurn]

    var duration: TimeInterval {
        max(0, endedAt.timeIntervalSince(startedAt))
    }

    /// First thing the child said — the list preview.
    var preview: String {
        turns.first { $0.speaker == .child }?.text
            ?? turns.first?.text
            ?? ""
    }

    func matches(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        return turns.contains { $0.text.localizedCaseInsensitiveContains(needle) }
    }
}

struct TalkTurn: Codable, Identifiable, Equatable {
    enum Speaker: String, Codable {
        case child
        case ooko
        /// Something a parent should know that nobody said: Ooko couldn't
        /// answer, or a reply was stopped.
        case note
    }

    let id: UUID
    let speaker: Speaker
    let text: String
    let at: Date

    init(id: UUID = UUID(), speaker: Speaker, text: String, at: Date = .now) {
        self.id = id
        self.speaker = speaker
        self.text = text
        self.at = at
    }
}
