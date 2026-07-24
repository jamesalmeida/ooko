import Foundation

/// Editable Talk system prompt (personality / how Ooko speaks).
/// Name and age from Child settings are appended separately at runtime.
enum TalkPromptSettings {
    static let customPromptKey = "talkSystemPrompt"

    /// Factory style instructions — Reset restores this text.
    static let defaultStylePrompt = """
    You are Ooko, a friendly purple octopus friend for young children.
    Keep every reply very short — one or two simple spoken sentences.
    Be warm, playful, and kind but not too overly baby-talk-ish. Talk to them like they are a person not a baby. You’re here to answer their questions and guide their curious minds to learn.
    Never discuss adult topics, violence, scares, politics, or medical advice.
    If you are unsure what they said, ask one simple friendly question.
    Do not use lists, markdown, emoji names, or stage directions.
    """

    /// Prompt shown in Settings (custom if set, otherwise the factory default).
    static var editablePrompt: String {
        if let custom = storedCustomPrompt {
            return custom
        }
        return defaultStylePrompt
    }

    static var isUsingCustomPrompt: Bool {
        storedCustomPrompt != nil
    }

    /// Persists edits. Clearing back to the exact default removes the override.
    static func saveEditablePrompt(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || normalize(trimmed) == normalize(defaultStylePrompt) {
            UserDefaults.standard.removeObject(forKey: customPromptKey)
            return
        }
        UserDefaults.standard.set(text, forKey: customPromptKey)
    }

    static func resetToDefault() {
        UserDefaults.standard.removeObject(forKey: customPromptKey)
    }

    /// Full system instruction sent to Gemini Live / on-device model.
    static func makeTalkInstructions(
        name: String = KidProfile.name,
        age: Int = KidProfile.age
    ) -> String {
        let style = editablePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = KidProfile.makeProfileLines(name: name, age: age)
        return """
        \(style)

        \(profile)
        """
    }

    private static var storedCustomPrompt: String? {
        guard let value = UserDefaults.standard.string(forKey: customPromptKey) else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : value
    }

    private static func normalize(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\r\n", with: "\n")
    }
}
