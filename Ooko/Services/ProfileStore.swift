import Foundation
import UIKit

/// Where one kid's things live on disk.
struct ProfileFolders: Equatable {
    let photos: URL
    let drawings: URL
    let conversations: URL
    /// The Draw page in progress.
    let drawDraft: URL

    init(base: URL) {
        photos = base.appendingPathComponent("Photos", isDirectory: true)
        drawings = base.appendingPathComponent("Drawings", isDirectory: true)
        conversations = base.appendingPathComponent("Conversations", isDirectory: true)
        drawDraft = base.appendingPathComponent("Draw", isDirectory: true)
    }

    private init(photos: URL, drawings: URL, conversations: URL, drawDraft: URL) {
        self.photos = photos
        self.drawings = drawings
        self.conversations = conversations
        self.drawDraft = drawDraft
    }

    /// Before profiles, everything sat straight in Application Support. The
    /// first kid's profile takes these folders over.
    static func legacy(in support: URL) -> ProfileFolders {
        ProfileFolders(
            photos: support.appendingPathComponent("OokoPhotos", isDirectory: true),
            drawings: support.appendingPathComponent("OokoDrawings", isDirectory: true),
            conversations: support.appendingPathComponent("OokoConversations", isDirectory: true),
            drawDraft: support.appendingPathComponent("OokoDraw", isDirectory: true)
        )
    }

    static var legacy: ProfileFolders {
        legacy(in: applicationSupport)
    }

    static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
    }
}

/// Each kid's settings (Talk model, voice and prompt, saving conversations,
/// Letters options) live in their own `UserDefaults` suite, under the same keys
/// the app always used. Code that reads a setting asks `current`.
enum ProfileSettings {
    static let currentProfileIDKey = "currentProfileID"
    static let suitePrefix = "com.gsv.ooko.profile."

    /// Settings that belong to one kid. Moved from the shared defaults into the
    /// first kid's suite when profiles arrive.
    static let perKidKeys = [
        TalkModelSettings.selectedModelKey,
        TalkVoiceSettings.selectedVoiceIDKey,
        TalkPromptSettings.customPromptKey,
        ConversationStore.historyEnabledKey,
        "lettersVoiceEnabled",
        "lettersCaseMode",
        "lettersGuideLines",
        "drawDraftEditingDrawingID",
    ]

    /// A new kid starts with the same Talk model and voice as the kid who
    /// added them, so Talk works for them straight away.
    static let inheritedKeys = [
        TalkModelSettings.selectedModelKey,
        TalkVoiceSettings.selectedVoiceIDKey,
    ]

    /// The current kid's settings; the shared defaults before there is a kid.
    static var current: UserDefaults {
        guard let raw = UserDefaults.standard.string(forKey: currentProfileIDKey),
              let id = UUID(uuidString: raw)
        else { return .standard }
        return defaults(for: id)
    }

    static func defaults(for id: UUID, prefix: String = suitePrefix) -> UserDefaults {
        let name = prefix + id.uuidString
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[name] { return cached }
        let suite = UserDefaults(suiteName: name) ?? .standard
        cache[name] = suite
        return suite
    }

    private static let lock = NSLock()
    private static var cache: [String: UserDefaults] = [:]
}

/// The kids who use Ooko and which one is using it now. Owns `profiles.json`
/// and each kid's picture; each kid's photos, drawings and conversations sit
/// in their folder, owned by `PhotoStore`, `DrawingStore` and
/// `ConversationStore`, which the app re-opens on the right folder when the
/// kid changes.
@MainActor
final class ProfileStore: ObservableObject {
    /// Away from Ooko longer than this and, with two or more kids, it asks who
    /// is playing again.
    static let askAgainAfter: TimeInterval = 10 * 60
    static let pictureSide: CGFloat = 480

    @Published private(set) var profiles: [KidProfile] = []
    @Published private(set) var currentID: UUID?
    /// Avatar pictures, loaded once.
    @Published private(set) var pictures: [UUID: UIImage] = [:]
    /// Ask "Who's playing?" before Home: on launch, or after a long time away,
    /// when there is more than one kid.
    @Published private(set) var needsChoice = false

    private let root: URL
    private let legacyFolders: ProfileFolders
    private let defaults: UserDefaults
    private let suitePrefix: String
    private let fileManager: FileManager
    private var backgroundedAt: Date?

    static let legacyNameKey = "kidName"
    static let legacyAgeKey = "kidAge"
    /// Set once the first kid owns the folders and settings from before profiles.
    static let legacyAdoptedKey = "profilesAdoptedLegacyData"

    init(
        root: URL? = nil,
        legacyFolders: ProfileFolders = .legacy,
        defaults: UserDefaults = .standard,
        suitePrefix: String = ProfileSettings.suitePrefix,
        fileManager: FileManager = .default
    ) {
        self.root = root ?? ProfileFolders.applicationSupport
            .appendingPathComponent("OokoProfiles", isDirectory: true)
        self.legacyFolders = legacyFolders
        self.defaults = defaults
        self.suitePrefix = suitePrefix
        self.fileManager = fileManager

        profiles = loadProfiles()
        if profiles.isEmpty {
            migrateLegacyKid()
        } else if !defaults.bool(forKey: Self.legacyAdoptedKey), let first = profiles.first {
            // A move that failed last time gets another go.
            adoptLegacyData(into: first.id)
        }

        let saved = defaults.string(forKey: ProfileSettings.currentProfileIDKey).flatMap(UUID.init(uuidString:))
        let start = profiles.first { $0.id == saved }?.id ?? profiles.first?.id
        setCurrent(start)
        needsChoice = profiles.count > 1

        for profile in profiles where profile.hasPicture {
            pictures[profile.id] = UIImage(contentsOfFile: pictureURL(for: profile.id).path)
        }
    }

    var current: KidProfile? {
        profiles.first { $0.id == currentID }
    }

    /// The current kid's folders, or the folders from before profiles when no
    /// kid exists yet (the first kid takes those over).
    var currentFolders: ProfileFolders {
        currentID.map(folders(for:)) ?? legacyFolders
    }

    func folders(for id: UUID) -> ProfileFolders {
        ProfileFolders(base: folder(for: id))
    }

    func settings(for id: UUID) -> UserDefaults {
        ProfileSettings.defaults(for: id, prefix: suitePrefix)
    }

    var currentSettings: UserDefaults {
        currentID.map(settings(for:)) ?? defaults
    }

    // MARK: - Kids

    /// Adds a kid and makes them the one playing. The very first kid gets the
    /// photos, drawings, conversations and settings from before profiles.
    @discardableResult
    func add(name: String, age: Int, colorIndex: Int? = nil, picture: UIImage? = nil) -> KidProfile {
        let profile = KidProfile(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            age: age,
            colorIndex: colorIndex ?? nextColorIndex
        )
        let isFirst = profiles.isEmpty
        let inheritFrom = currentID

        profiles.append(profile)
        persist()
        prepareFolder(for: profile.id)

        if isFirst {
            adoptLegacyData(into: profile.id)
        } else if let inheritFrom {
            let from = settings(for: inheritFrom)
            let to = settings(for: profile.id)
            for key in ProfileSettings.inheritedKeys {
                if let value = from.object(forKey: key) { to.set(value, forKey: key) }
            }
        }

        if let picture { setPicture(picture, for: profile.id) }
        setCurrent(profile.id)
        needsChoice = false
        return profiles.first { $0.id == profile.id } ?? profile
    }

    func select(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        setCurrent(id)
        needsChoice = false
    }

    func update(_ profile: KidProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
        persist()
    }

    func rename(_ id: UUID, to name: String) {
        guard var profile = profiles.first(where: { $0.id == id }) else { return }
        profile.name = name
        update(profile)
    }

    func setAge(_ id: UUID, to age: Int) {
        guard var profile = profiles.first(where: { $0.id == id }) else { return }
        profile.age = age
        update(profile)
    }

    /// Saves (or, with `nil`, removes) a kid's picture. It is cropped to a
    /// square and kept small: it only ever shows as a circle.
    func setPicture(_ image: UIImage?, for id: UUID) {
        guard var profile = profiles.first(where: { $0.id == id }) else { return }
        let url = pictureURL(for: id)

        if let image {
            let square = Self.squarePicture(from: image, side: Self.pictureSide)
            guard let data = square.jpegData(compressionQuality: 0.85) else { return }
            do {
                prepareFolder(for: id)
                try data.write(to: url, options: .atomic)
                try PhotoStore.applyProtection(to: url)
            } catch {
                return
            }
            pictures[id] = square
            profile.hasPicture = true
        } else {
            try? fileManager.removeItem(at: url)
            pictures[id] = nil
            profile.hasPicture = false
        }
        update(profile)
    }

    /// Removes a kid and everything that is theirs: photos, drawings,
    /// conversations, picture and settings. The last kid can't be removed.
    func delete(_ id: UUID) {
        guard profiles.count > 1, profiles.contains(where: { $0.id == id }) else { return }
        profiles.removeAll { $0.id == id }
        persist()
        pictures[id] = nil
        try? fileManager.removeItem(at: folder(for: id))
        settings(for: id).removePersistentDomain(forName: suitePrefix + id.uuidString)
        if currentID == id {
            setCurrent(profiles.first?.id)
        }
    }

    // MARK: - Asking who is playing

    func appDidEnterBackground(at date: Date = .now) {
        backgroundedAt = date
    }

    func appDidBecomeActive(at date: Date = .now) {
        defer { backgroundedAt = nil }
        guard let backgroundedAt,
              profiles.count > 1,
              date.timeIntervalSince(backgroundedAt) > Self.askAgainAfter
        else { return }
        needsChoice = true
    }

    // MARK: - Private

    private var nextColorIndex: Int {
        let used = Set(profiles.map(\.colorIndex))
        return (0..<KidProfile.colorCount).first { !used.contains($0) }
            ?? profiles.count % KidProfile.colorCount
    }

    private func setCurrent(_ id: UUID?) {
        currentID = id
        if let id {
            defaults.set(id.uuidString, forKey: ProfileSettings.currentProfileIDKey)
        } else {
            defaults.removeObject(forKey: ProfileSettings.currentProfileIDKey)
        }
    }

    private var metadataURL: URL {
        root.appendingPathComponent("profiles.json")
    }

    private func folder(for id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func pictureURL(for id: UUID) -> URL {
        folder(for: id).appendingPathComponent("picture.jpg")
    }

    private func loadProfiles() -> [KidProfile] {
        guard let data = try? Data(contentsOf: metadataURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return ((try? decoder.decode([KidProfile].self, from: data)) ?? [])
            .sorted { $0.createdAt < $1.createdAt }
    }

    private func persist() {
        do {
            try prepareRoot()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(profiles).write(to: metadataURL, options: .atomic)
            try PhotoStore.applyProtection(to: metadataURL)
        } catch {
            assertionFailure("Unable to save profiles: \(error)")
        }
    }

    private func prepareRoot() throws {
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableRoot = root
        try mutableRoot.setResourceValues(values)
    }

    private func prepareFolder(for id: UUID) {
        try? prepareRoot()
        try? fileManager.createDirectory(at: folder(for: id), withIntermediateDirectories: true)
    }

    /// An install from before profiles that already has a child's name gets
    /// that child as its first profile, with nothing to set up again.
    private func migrateLegacyKid() {
        let name = defaults.string(forKey: Self.legacyNameKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { return }
        let storedAge = defaults.integer(forKey: Self.legacyAgeKey)
        add(name: name, age: storedAge == 0 ? KidProfile.defaultAge : storedAge)
    }

    /// Moves the folders and settings from before profiles into `id`'s. Safe to
    /// run again: anything already moved is skipped.
    private func adoptLegacyData(into id: UUID) {
        let target = folders(for: id)
        var allMoved = true
        for (from, to) in [
            (legacyFolders.photos, target.photos),
            (legacyFolders.drawings, target.drawings),
            (legacyFolders.conversations, target.conversations),
            (legacyFolders.drawDraft, target.drawDraft),
        ] where fileManager.fileExists(atPath: from.path) {
            guard !fileManager.fileExists(atPath: to.path) else { continue }
            do {
                try fileManager.createDirectory(
                    at: to.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try fileManager.moveItem(at: from, to: to)
            } catch {
                allMoved = false
            }
        }

        let suite = settings(for: id)
        for key in ProfileSettings.perKidKeys {
            guard let value = defaults.object(forKey: key) else { continue }
            if suite.object(forKey: key) == nil { suite.set(value, forKey: key) }
            defaults.removeObject(forKey: key)
        }
        defaults.removeObject(forKey: Self.legacyNameKey)
        defaults.removeObject(forKey: Self.legacyAgeKey)

        if allMoved {
            defaults.set(true, forKey: Self.legacyAdoptedKey)
        }
    }

    /// Center square, scaled to `side`, upright.
    static func squarePicture(from image: UIImage, side: CGFloat) -> UIImage {
        let size = image.size
        let scale = max(side / max(size.width, 1), side / max(size.height, 1))
        let drawn = CGSize(width: size.width * scale, height: size.height * scale)
        let origin = CGPoint(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(origin: origin, size: drawn))
        }
    }
}
