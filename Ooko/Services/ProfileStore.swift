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
        profileLockedKey,
    ]

    /// A parent locked this kid's profile: the kid can't change their name,
    /// picture or color from "Who's playing?".
    static let profileLockedKey = "profileLocked"

    /// Settings that follow a kid to their other devices with iCloud sync.
    /// (Which drawing is on the pad stays on the device.)
    static let syncedKeys = perKidKeys.filter { $0 != "drawDraftEditingDrawingID" }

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
    nonisolated static let pictureSide: CGFloat = 480

    @Published private(set) var profiles: [KidProfile] = []
    @Published private(set) var currentID: UUID?
    /// Avatar pictures, loaded once.
    @Published private(set) var pictures: [UUID: UIImage] = [:]
    /// Ask "Who's playing?" before Home: on launch, or after a long time away,
    /// when there is more than one kid.
    @Published private(set) var needsChoice = false

    enum Change: Equatable {
        /// Name, age, color, picture or settings changed, or the kid is new.
        case saved(UUID)
        /// About to be removed, with everything that is theirs.
        case willDelete(UUID)
        /// The first kid was folded into the second.
        case merged(UUID, into: UUID)
    }

    /// Tells iCloud sync (and the app's other stores) what changed here.
    /// Changes that came from another device are not reported.
    var onChange: ((Change) -> Void)?

    /// Kids that were folded into another kid, and into whom. Kept for good:
    /// a photo another device still files under the old kid lands with the new one.
    private(set) var redirects: [UUID: UUID] = [:]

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
        redirects = loadRedirects()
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
        includeEverythingInBackup()
    }

    /// Folders made before Ooko was part of device backups were marked to be
    /// skipped; clear that on every kid's folders, not just the one playing.
    private func includeEverythingInBackup() {
        guard fileManager.fileExists(atPath: root.path) else { return }
        try? PhotoStore.includeInBackup(root)
        for profile in profiles {
            let kidFolders = folders(for: profile.id)
            for url in [folder(for: profile.id), kidFolders.photos, kidFolders.drawings,
                        kidFolders.conversations, kidFolders.drawDraft]
            where fileManager.fileExists(atPath: url.path) {
                try? PhotoStore.includeInBackup(url)
            }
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
    func add(
        name: String,
        age: Int,
        colorIndex: Int? = nil,
        picture: UIImage? = nil,
        answersWhoIsPlaying: Bool = true
    ) -> KidProfile {
        let profile = KidProfile(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            age: age,
            colorIndex: colorIndex ?? nextColorIndex,
            modifiedAt: .now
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
        if answersWhoIsPlaying { needsChoice = false }
        onChange?(.saved(profile.id))
        return profiles.first { $0.id == profile.id } ?? profile
    }

    /// Makes `id` the kid playing. A parent switching kids in Settings is not
    /// an answer to "Who's playing?": pass `answersWhoIsPlaying: false`.
    func select(_ id: UUID, answersWhoIsPlaying: Bool = true) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        setCurrent(id)
        if answersWhoIsPlaying { needsChoice = false }
    }

    func update(_ profile: KidProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        var changed = profile
        changed.modifiedAt = .now
        profiles[index] = changed
        persist()
        onChange?(.saved(profile.id))
    }

    func profile(_ id: UUID) -> KidProfile? {
        profiles.first { $0.id == id }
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

    func setColor(_ id: UUID, to colorIndex: Int) {
        guard var profile = profiles.first(where: { $0.id == id }), profile.colorIndex != colorIndex else { return }
        profile.colorIndex = colorIndex
        update(profile)
    }

    /// What a kid changes about themselves from "Who's playing?": name, color
    /// and, when they took a new one, picture. An empty name is ignored.
    func edit(_ id: UUID, name: String, colorIndex: Int, newPicture: UIImage? = nil) {
        guard var profile = profiles.first(where: { $0.id == id }) else { return }
        let before = profile
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { profile.name = trimmed }
        profile.colorIndex = colorIndex
        if profile != before { update(profile) }
        if let newPicture { setPicture(newPicture, for: id) }
    }

    /// A parent can lock a kid's profile so the kid can't change it.
    func isLocked(_ id: UUID) -> Bool {
        settings(for: id).bool(forKey: ProfileSettings.profileLockedKey)
    }

    /// The lock is one of the kid's settings, so it syncs with them.
    func setLocked(_ id: UUID, _ locked: Bool) {
        guard profiles.contains(where: { $0.id == id }), isLocked(id) != locked else { return }
        objectWillChange.send()
        settings(for: id).set(locked, forKey: ProfileSettings.profileLockedKey)
    }

    /// Sets (or, with `nil`, removes) a kid's birthday. Their age then comes
    /// from it; the stored number follows so it is right if the birthday goes.
    func setBirthday(_ id: UUID, to date: Date?) {
        guard var profile = profiles.first(where: { $0.id == id }) else { return }
        profile.birthday = date.map { KidProfile.birthdayString(from: $0) }
        if let years = profile.exactAge()?.years {
            profile.age = min(max(years, KidProfile.ageRange.lowerBound), KidProfile.ageRange.upperBound)
        }
        update(profile)
    }

    /// Where the uncropped picture comes from when a kid's picture is saved.
    enum PictureSource {
        /// `image` is the whole picture (a selfie): keep it as the uncropped one.
        case whole
        /// `image` was cropped from this bigger picture: keep that.
        case croppedFrom(UIImage)
        /// `image` is a new crop of the uncropped picture already kept.
        case sameAsBefore
    }

    /// Saves (or, with `nil`, removes) a kid's picture. It is cropped to a
    /// square and kept small: it only ever shows as a circle. The uncropped
    /// picture is kept beside it, on this device only, so a parent can move
    /// and zoom it again later.
    func setPicture(_ image: UIImage?, for id: UUID, source: PictureSource = .whole) {
        guard var profile = profiles.first(where: { $0.id == id }) else { return }
        let url = pictureURL(for: id)
        let originalURL = originalPictureURL(for: id)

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

            let original: UIImage? = switch source {
            case .whole: image
            case .croppedFrom(let bigger): bigger
            case .sameAsBefore: nil
            }
            if let original {
                try? fileManager.removeItem(at: originalURL)
                if let originalData = AvatarCrop.working(original).jpegData(compressionQuality: 0.85),
                   (try? originalData.write(to: originalURL, options: .atomic)) != nil {
                    try? PhotoStore.applyProtection(to: originalURL)
                }
            }

            pictures[id] = square
            profile.hasPicture = true
            profile.pictureModifiedAt = .now
        } else {
            try? fileManager.removeItem(at: url)
            try? fileManager.removeItem(at: originalURL)
            pictures[id] = nil
            profile.hasPicture = false
            profile.pictureModifiedAt = .now
        }
        update(profile)
    }

    /// The picture to move and zoom again: the uncropped one when this device
    /// has it, else the cropped circle (a picture set on another device).
    func pictureToCropAgain(for id: UUID) -> UIImage? {
        guard profile(id)?.hasPicture == true else { return nil }
        return UIImage(contentsOfFile: originalPictureURL(for: id).path) ?? pictures[id]
    }

    /// True when `pictureToCropAgain` is the uncropped picture.
    func hasUncroppedPicture(for id: UUID) -> Bool {
        fileManager.fileExists(atPath: originalPictureURL(for: id).path)
    }

    /// Removes a kid and everything that is theirs: photos, drawings,
    /// conversations, picture and settings. The last kid can't be removed.
    func delete(_ id: UUID) {
        guard profiles.count > 1, profiles.contains(where: { $0.id == id }) else { return }
        onChange?(.willDelete(id))
        removeLocally(id)
    }

    /// Removes a kid from this device without the last-kid check and without
    /// reporting it: the kid was removed on another device.
    func removeLocally(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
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

    /// Kids just arrived from another device: let someone pick.
    func askWhoIsPlaying() {
        needsChoice = profiles.count > 1
    }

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

    private var redirectsURL: URL {
        root.appendingPathComponent("merged.json")
    }

    func pictureFile(for id: UUID) -> URL {
        pictureURL(for: id)
    }

    // MARK: - Merging and other devices

    /// The kid `id` stands for now: itself, or the kid it was folded into.
    func resolve(_ id: UUID) -> UUID {
        var current = id
        var seen: Set<UUID> = [id]
        while let next = redirects[current], !seen.contains(next) {
            seen.insert(next)
            current = next
        }
        return current
    }

    /// Folds `loser` into `winner`: the winner keeps their name, picture and
    /// settings and gains the loser's photos, drawings and conversations.
    /// Works on folders, so it also works when either kid has no profile here
    /// yet (their record from another device has not arrived).
    func merge(_ loser: UUID, into winner: UUID, report: Bool = true) {
        let winner = resolve(winner)
        guard loser != winner, redirects[loser] != winner else { return }

        let from = folders(for: loser)
        let to = folders(for: winner)
        PhotoStore.mergeFolder(from: from.photos, into: to.photos)
        DrawingStore.mergeFolder(from: from.drawings, into: to.drawings)
        ConversationStore.mergeFolder(from: from.conversations, into: to.conversations)

        if let old = profile(loser) {
            if profile(winner) == nil {
                // Stand in for the winner until their own record arrives.
                profiles.append(KidProfile(
                    id: winner,
                    name: old.name,
                    age: old.age,
                    colorIndex: old.colorIndex,
                    createdAt: old.createdAt,
                    modifiedAt: .distantPast
                ))
                let stored = settings(for: winner)
                let oldSettings = settings(for: loser)
                for key in ProfileSettings.perKidKeys {
                    if let value = oldSettings.object(forKey: key) { stored.set(value, forKey: key) }
                }
            }
            profiles.removeAll { $0.id == loser }
            profiles.sort { $0.createdAt < $1.createdAt }
        }
        pictures[loser] = nil
        try? fileManager.removeItem(at: folder(for: loser))
        settings(for: loser).removePersistentDomain(forName: suitePrefix + loser.uuidString)

        redirects[loser] = winner
        persist()
        persistRedirects()
        if currentID == loser {
            setCurrent(profile(winner) != nil ? winner : profiles.first?.id)
        }
        if report {
            onChange?(.merged(loser, into: winner))
        } else {
            onMergedFromElsewhere?(loser, winner)
        }
    }

    /// The app reloads its open stores after a merge another device asked for.
    var onMergedFromElsewhere: ((UUID, UUID) -> Void)?

    /// Two kids with the same name: maybe one kid, made on two devices. Never
    /// combined without a parent saying so (Settings asks).
    struct SameNameKids: Identifiable, Equatable {
        /// Made first; keeps their name, age, picture and settings.
        let keeps: KidProfile
        /// Folded into `keeps` if a parent says they are the same kid.
        let joins: KidProfile

        var id: String { "\(keeps.id.uuidString)+\(joins.id.uuidString)" }
    }

    /// Kids who share a name and that a parent has not yet said are different.
    /// The one made first is the one that stays, so every device asks the same
    /// question and gets the same answer.
    var sameNameKids: [SameNameKids] {
        let keptSeparate = Set(defaults.stringArray(forKey: Self.keptSeparateKey) ?? [])
        var pairs: [SameNameKids] = []
        let groups = Dictionary(grouping: profiles.filter { !$0.mergeKey.isEmpty }, by: \.mergeKey)
        for group in groups.values where group.count > 1 {
            let ordered = group.sorted {
                ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString)
            }
            guard let first = ordered.first else { continue }
            for other in ordered.dropFirst() {
                let pair = SameNameKids(keeps: first, joins: other)
                if !keptSeparate.contains(pair.id) { pairs.append(pair) }
            }
        }
        return pairs.sorted { $0.keeps.createdAt < $1.keeps.createdAt }
    }

    /// A parent said these two are the same kid.
    func combine(_ pair: SameNameKids) {
        merge(pair.joins.id, into: pair.keeps.id)
    }

    /// A parent said these two are different kids: stop asking on this device.
    func keepSeparate(_ pair: SameNameKids) {
        var keptSeparate = defaults.stringArray(forKey: Self.keptSeparateKey) ?? []
        guard !keptSeparate.contains(pair.id) else { return }
        keptSeparate.append(pair.id)
        defaults.set(keptSeparate, forKey: Self.keptSeparateKey)
        objectWillChange.send()
    }

    static let keptSeparateKey = "kidsKeptSeparate"

    /// A kid as another device last saved them.
    struct RemoteKid {
        let id: UUID
        var name: String
        var age: Int
        var colorIndex: Int
        var createdAt: Date
        var modifiedAt: Date
        var hasPicture: Bool
        var pictureModifiedAt: Date?
        /// The picture file, when it came with the record.
        var pictureFile: URL?
        var settings: [String: Any]
        var birthday: String?
    }

    /// Takes a kid from another device. The newest change wins: returns false
    /// (and changes nothing) when this device's copy is newer.
    @discardableResult
    func applyRemote(_ remote: RemoteKid) -> Bool {
        guard redirects[remote.id] == nil else { return true }
        let existing = profile(remote.id)
        if let existing, Self.seconds(existing.modifiedAt) > Self.seconds(remote.modifiedAt) {
            return false
        }

        var kid = KidProfile(
            id: remote.id,
            name: remote.name,
            age: remote.age,
            colorIndex: remote.colorIndex,
            hasPicture: existing?.hasPicture ?? false,
            createdAt: remote.createdAt,
            modifiedAt: remote.modifiedAt,
            pictureModifiedAt: existing?.pictureModifiedAt,
            birthday: remote.birthday
        )

        prepareFolder(for: kid.id)
        kid.pictureModifiedAt = remote.pictureModifiedAt
        let sameOneAsHere = existing?.hasPicture == true
            && Self.seconds(existing?.pictureModifiedAt) == Self.seconds(remote.pictureModifiedAt)
        if remote.hasPicture, sameOneAsHere {
            kid.hasPicture = true
        } else if remote.hasPicture,
                  let file = remote.pictureFile,
                  let image = UIImage(contentsOfFile: file.path) {
            let url = pictureURL(for: kid.id)
            try? fileManager.removeItem(at: url)
            // The uncropped picture kept here was for the old one.
            try? fileManager.removeItem(at: originalPictureURL(for: kid.id))
            if (try? fileManager.copyItem(at: file, to: url)) != nil {
                try? PhotoStore.applyProtection(to: url)
                pictures[kid.id] = image
                kid.hasPicture = true
            }
        } else {
            try? fileManager.removeItem(at: pictureURL(for: kid.id))
            try? fileManager.removeItem(at: originalPictureURL(for: kid.id))
            pictures[kid.id] = nil
            kid.hasPicture = false
        }

        let stored = settings(for: kid.id)
        for key in ProfileSettings.syncedKeys {
            if let value = remote.settings[key] {
                stored.set(value, forKey: key)
            } else {
                stored.removeObject(forKey: key)
            }
        }
        rememberSettings(for: kid.id)

        if let index = profiles.firstIndex(where: { $0.id == kid.id }) {
            profiles[index] = kid
        } else {
            profiles.append(kid)
            profiles.sort { $0.createdAt < $1.createdAt }
        }
        persist()
        if currentID == nil { setCurrent(kid.id) }
        return true
    }

    /// The settings that sync, as plain values.
    func syncedSettings(for id: UUID) -> [String: Any] {
        let stored = settings(for: id)
        var values: [String: Any] = [:]
        for key in ProfileSettings.syncedKeys {
            if let value = stored.object(forKey: key) { values[key] = value }
        }
        return values
    }

    /// Marks every kid whose settings changed since they were last looked at
    /// as changed, so the new settings sync.
    func noteSettingsChanges() {
        for kid in profiles {
            let now = Self.settingsData(syncedSettings(for: kid.id))
            let before = settings(for: kid.id).data(forKey: Self.settingsSnapshotKey)
            guard now != before else { continue }
            settings(for: kid.id).set(now, forKey: Self.settingsSnapshotKey)
            // The very first look only takes the picture; nothing changed yet.
            if before != nil { update(kid) }
        }
    }

    private func rememberSettings(for id: UUID) {
        settings(for: id).set(Self.settingsData(syncedSettings(for: id)), forKey: Self.settingsSnapshotKey)
    }

    static let settingsSnapshotKey = "syncedSettingsSnapshot"

    static func settingsData(_ values: [String: Any]) -> Data {
        (try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)) ?? Data()
    }

    static func settings(from data: Data?) -> [String: Any] {
        guard let data,
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return [:] }
        return values
    }

    /// Dates are compared to the second: that is all the saved files keep.
    nonisolated static func seconds(_ date: Date?) -> Int {
        Int((date ?? .distantPast).timeIntervalSince1970)
    }

    private func loadRedirects() -> [UUID: UUID] {
        guard let data = try? Data(contentsOf: redirectsURL),
              let raw = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        var result: [UUID: UUID] = [:]
        for (key, value) in raw {
            if let from = UUID(uuidString: key), let to = UUID(uuidString: value) { result[from] = to }
        }
        return result
    }

    private func persistRedirects() {
        let raw = Dictionary(uniqueKeysWithValues: redirects.map { ($0.key.uuidString, $0.value.uuidString) })
        guard let data = try? JSONEncoder().encode(raw) else { return }
        try? prepareRoot()
        try? data.write(to: redirectsURL, options: .atomic)
    }

    private func folder(for id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func pictureURL(for id: UUID) -> URL {
        folder(for: id).appendingPathComponent("picture.jpg")
    }

    /// The picture before it was cropped. Stays on this device.
    private func originalPictureURL(for id: UUID) -> URL {
        folder(for: id).appendingPathComponent("picture-original.jpg")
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
        try PhotoStore.includeInBackup(root)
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
