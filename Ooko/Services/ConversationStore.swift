import Foundation

/// Owns Talk transcripts: one JSON file per conversation in the kid's
/// folder, on this device only. Parents read them in Settings → Conversations
/// (behind the parent gate). Nothing here touches the network.
@MainActor
final class ConversationStore: ObservableObject {
    static let retentionDays = 30
    nonisolated static let historyEnabledKey = "talkHistoryEnabled"

    /// Newest first.
    @Published private(set) var conversations: [TalkConversation] = []
    /// Off means nothing is written.
    @Published private(set) var isHistoryEnabled: Bool

    /// What this store saved or removed, for iCloud sync. Anything that
    /// happened before someone was listening (expired things are cleared as
    /// the store opens) is passed on as soon as they are.
    var onChange: ((StoreChange) -> Void)? {
        didSet {
            guard let onChange else { return }
            let waiting = unreported
            unreported = []
            waiting.forEach(onChange)
        }
    }
    private var unreported: [StoreChange] = []

    private func report(_ change: StoreChange) {
        if let onChange {
            onChange(change)
        } else {
            unreported.append(change)
        }
    }

    private var directory: URL
    private let fileManager: FileManager
    private var defaults: UserDefaults

    init(
        directory: URL? = nil,
        fileManager: FileManager = .default,
        defaults: UserDefaults = .standard
    ) {
        self.fileManager = fileManager
        self.defaults = defaults
        self.directory = directory ?? fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!.appendingPathComponent("OokoConversations", isDirectory: true)
        // Saved unless a parent turned it off.
        self.isHistoryEnabled = defaults.object(forKey: Self.historyEnabledKey) as? Bool ?? true

        do {
            try prepareDirectory()
            try reload()
        } catch {
            assertionFailure("Unable to prepare conversation store: \(error)")
            conversations = []
        }
    }

    /// Switches to another kid's conversations and their saving setting.
    func open(directory: URL, defaults: UserDefaults) {
        guard directory != self.directory || defaults !== self.defaults else { return }
        self.directory = directory
        self.defaults = defaults
        isHistoryEnabled = defaults.object(forKey: Self.historyEnabledKey) as? Bool ?? true
        do {
            try prepareDirectory()
            try reload()
        } catch {
            conversations = []
        }
    }

    func setHistoryEnabled(_ enabled: Bool) {
        isHistoryEnabled = enabled
        defaults.set(enabled, forKey: Self.historyEnabledKey)
    }

    /// Adds turns to a conversation, creating it on the first turn. Does
    /// nothing while history is off. A failed write is dropped: saving a
    /// transcript must never get in the way of the child talking.
    func record(
        _ turns: [TalkTurn],
        in conversationID: UUID,
        modelTitle: String,
        at date: Date = .now
    ) {
        guard isHistoryEnabled, !turns.isEmpty else { return }

        var conversation = conversations.first { $0.id == conversationID }
            ?? TalkConversation(
                id: conversationID,
                startedAt: turns.first?.at ?? date,
                endedAt: date,
                modelTitle: modelTitle,
                turns: []
            )
        conversation.turns.append(contentsOf: turns)
        conversation.endedAt = date
        conversation.modelTitle = modelTitle

        do {
            try prepareDirectory()
            try write(conversation)
        } catch {
            return
        }

        conversations.removeAll { $0.id == conversationID }
        conversations.append(conversation)
        conversations.sort { $0.startedAt > $1.startedAt }
        report(.saved(conversationID))
    }

    func delete(_ conversation: TalkConversation) {
        try? fileManager.removeItem(at: fileURL(for: conversation.id))
        conversations.removeAll { $0.id == conversation.id }
        report(.deleted(conversation.id))
    }

    func deleteAll() {
        for conversation in conversations {
            try? fileManager.removeItem(at: fileURL(for: conversation.id))
            report(.deleted(conversation.id))
        }
        conversations = []
    }

    /// Conversations older than `retentionDays` are removed for good.
    func purgeExpired(now: Date = .now) {
        let cutoff = now.addingTimeInterval(-TimeInterval(Self.retentionDays * 24 * 60 * 60))
        for conversation in conversations where conversation.endedAt < cutoff {
            try? fileManager.removeItem(at: fileURL(for: conversation.id))
            report(.deleted(conversation.id))
        }
        conversations.removeAll { $0.endedAt < cutoff }
    }

    // MARK: - iCloud sync and merging

    /// Older than `retentionDays`: not worth keeping or syncing.
    static func isExpired(_ conversation: TalkConversation, now: Date = .now) -> Bool {
        conversation.endedAt < now.addingTimeInterval(-TimeInterval(retentionDays * 24 * 60 * 60))
    }

    static func encode(_ conversation: TalkConversation) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(conversation)
    }

    static func decode(_ data: Data) -> TalkConversation? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(TalkConversation.self, from: data)
    }

    /// Takes a conversation from another device. The one that ended later
    /// wins: returns false (and changes nothing) when the copy here is newer.
    @discardableResult
    func applyRemote(_ conversation: TalkConversation) -> Bool {
        guard !Self.isExpired(conversation) else { return true }
        if let existing = conversations.first(where: { $0.id == conversation.id }),
           ProfileStore.seconds(existing.endedAt) >= ProfileStore.seconds(conversation.endedAt) {
            return ProfileStore.seconds(existing.endedAt) == ProfileStore.seconds(conversation.endedAt)
        }
        do {
            try prepareDirectory()
            try write(conversation)
        } catch {
            return true
        }
        conversations.removeAll { $0.id == conversation.id }
        conversations.append(conversation)
        conversations.sort { $0.startedAt > $1.startedAt }
        return true
    }

    /// The conversation was deleted on another device.
    func removeRemote(id: UUID) {
        try? fileManager.removeItem(at: fileURL(for: id))
        conversations.removeAll { $0.id == id }
    }

    /// Moves every conversation in `source` into `target` (two copies of one
    /// kid becoming one). Where both have the same one, the longer one stays.
    static func mergeFolder(from source: URL, into target: URL, fileManager: FileManager = .default) {
        guard source != target, fileManager.fileExists(atPath: source.path) else { return }
        let from = ConversationStore(directory: source, fileManager: fileManager)
        let to = ConversationStore(directory: target, fileManager: fileManager)
        for conversation in from.conversations {
            to.applyRemote(conversation)
        }
        try? fileManager.removeItem(at: source)
    }

    func reload() throws {
        let files = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "json" }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        conversations = files
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(TalkConversation.self, from: data)
            }
            .sorted { $0.startedAt > $1.startedAt }

        purgeExpired()
    }

    private func write(_ conversation: TalkConversation) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let url = fileURL(for: conversation.id)
        try encoder.encode(conversation).write(to: url, options: .atomic)
        try PhotoStore.applyProtection(to: url)
    }

    private func prepareDirectory() throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try PhotoStore.includeInBackup(directory)
    }

    private func fileURL(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }
}
