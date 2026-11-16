import Foundation

/// One child who uses Ooko. Each kid has their own name, age, picture,
/// settings, photos, drawings and Talk conversations (`ProfileStore`).
struct KidProfile: Codable, Identifiable, Equatable {
    static let ageRange = 2...12
    static let defaultAge = 5
    /// How many avatar colors there are (`KidAvatarView`).
    static let colorCount = 6

    let id: UUID
    var name: String
    var age: Int
    /// Avatar color when there is no picture, and the ring around a picture.
    var colorIndex: Int
    /// A selfie or a picture a parent chose, saved in the kid's folder.
    var hasPicture: Bool
    let createdAt: Date
    /// When the name, age, color, picture or settings last changed. With
    /// iCloud sync, the newest change wins.
    var modifiedAt: Date?
    /// When the picture last changed, so it is only uploaded when it did.
    var pictureModifiedAt: Date?

    init(
        id: UUID = UUID(),
        name: String,
        age: Int,
        colorIndex: Int = 0,
        hasPicture: Bool = false,
        createdAt: Date = .now,
        modifiedAt: Date? = nil,
        pictureModifiedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.age = Self.ageRange.contains(age) ? age : Self.defaultAge
        self.colorIndex = colorIndex
        self.hasPicture = hasPicture
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.pictureModifiedAt = pictureModifiedAt
    }

    /// Two profiles with the same name on two devices are the same kid.
    var mergeKey: String {
        trimmedName.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Name for the screen; "Friend" until one is typed.
    var displayName: String {
        trimmedName.isEmpty ? "Friend" : trimmedName
    }

    /// First letter for an avatar without a picture.
    var initial: String {
        trimmedName.first.map { String($0).uppercased() } ?? "?"
    }

    var resolvedAge: Int {
        Self.ageRange.contains(age) ? age : Self.defaultAge
    }

    // MARK: - Talk

    static func ageGuidance(for age: Int) -> String {
        switch age {
        case 2...4:
            "Use very simple words and short sentences for a preschooler. Be gentle and concrete."
        case 5...7:
            "Use simple clear sentences for early elementary age. Be playful and encouraging."
        default:
            "Use friendly age-appropriate language for an older kid. You can be a bit more curious and explanatory, still keep it short."
        }
    }

    /// Auto-injected name/age lines (not part of the editable style prompt).
    static func makeProfileLines(name: String, age: Int) -> String {
        let nameLine = name.isEmpty
            ? "The child's name is not set yet — call them friend only if you need a warm address."
            : """
            The child's name is \(name).
            Use their name only in your first reply of this conversation (a short hello).
            After that, do not start replies with their name — just answer naturally without naming them every time.
            """
        let resolvedAge = ageRange.contains(age) ? age : defaultAge
        let ageLine = "They are \(resolvedAge) years old. \(ageGuidance(for: resolvedAge))"
        return """
        \(nameLine)
        \(ageLine)
        """
    }
}
