import CloudKit
import Foundation

/// Turns what is on this device into iCloud records and back. It knows the
/// stores but nothing about the network, so two of these can be tested against
/// each other without iCloud. `CloudSync` does the sending and receiving.
@MainActor
final class SyncLibrary {
    enum Outcome: Equatable {
        /// This device now matches the record (or already did).
        case matched
        /// This device's copy is newer: send it.
        case sendLocal
        /// The record is not worth keeping anywhere (an expired conversation).
        case deleteRemote
    }

    let profiles: ProfileStore
    /// Something was saved or removed in a store for `kid`, on this device.
    var onLocalChange: ((SyncKind, StoreChange, UUID?) -> Void)?
    private let livePhotos: PhotoStore
    private let liveDrawings: DrawingStore
    private let liveConversations: ConversationStore
    private let fileManager = FileManager.default

    /// CloudKit refuses records over 1 MB; a conversation is text and far smaller.
    static let largestConversation = 700_000

    init(
        profiles: ProfileStore,
        photos: PhotoStore,
        drawings: DrawingStore,
        conversations: ConversationStore
    ) {
        self.profiles = profiles
        livePhotos = photos
        liveDrawings = drawings
        liveConversations = conversations
    }

    /// Starts passing on what the app's stores (open on the kid who is
    /// playing) save and remove. Call once `onLocalChange` is set: anything
    /// they did before now is passed on straight away.
    func startListening() {
        livePhotos.onChange = { [weak self] in self?.onLocalChange?(.photo, $0, self?.profiles.currentID) }
        liveDrawings.onChange = { [weak self] in self?.onLocalChange?(.drawing, $0, self?.profiles.currentID) }
        liveConversations.onChange = { [weak self] in self?.onLocalChange?(.talk, $0, self?.profiles.currentID) }
    }

    // MARK: - Stores for any kid

    // The app's own stores are open on the kid who is playing, so the screen
    // follows what arrives. Another kid's things are read and written through
    // a store opened just for that.

    func photoStore(for kid: UUID) -> PhotoStore {
        if kid == profiles.currentID { return livePhotos }
        refreshCacheIfKidChanged()
        if let store = otherPhotos[kid] { return store }
        let store = PhotoStore(directory: profiles.folders(for: kid).photos)
        store.onChange = { [weak self] in self?.onLocalChange?(.photo, $0, kid) }
        otherPhotos[kid] = store
        return store
    }

    func drawingStore(for kid: UUID) -> DrawingStore {
        if kid == profiles.currentID { return liveDrawings }
        refreshCacheIfKidChanged()
        if let store = otherDrawings[kid] { return store }
        let store = DrawingStore(directory: profiles.folders(for: kid).drawings)
        store.onChange = { [weak self] in self?.onLocalChange?(.drawing, $0, kid) }
        otherDrawings[kid] = store
        return store
    }

    func conversationStore(for kid: UUID) -> ConversationStore {
        if kid == profiles.currentID { return liveConversations }
        refreshCacheIfKidChanged()
        if let store = otherConversations[kid] { return store }
        let store = ConversationStore(
            directory: profiles.folders(for: kid).conversations,
            defaults: profiles.settings(for: kid)
        )
        store.onChange = { [weak self] in self?.onLocalChange?(.talk, $0, kid) }
        otherConversations[kid] = store
        return store
    }

    // Stores for the kids who are not playing are kept while that stays true:
    // a big first download would otherwise re-read a kid's list for every photo.
    private var otherPhotos: [UUID: PhotoStore] = [:]
    private var otherDrawings: [UUID: DrawingStore] = [:]
    private var otherConversations: [UUID: ConversationStore] = [:]
    private var cachedFor: UUID?

    private func refreshCacheIfKidChanged() {
        guard cachedFor != profiles.currentID else { return }
        forgetOtherStores()
    }

    private func forgetOtherStores() {
        cachedFor = profiles.currentID
        otherPhotos = [:]
        otherDrawings = [:]
        otherConversations = [:]
    }

    /// After a merge moved files underneath them.
    func reloadLiveStores() {
        forgetOtherStores()
        try? livePhotos.reload()
        try? liveDrawings.reload()
        try? liveConversations.reload()
    }

    // MARK: - What is on this device

    /// Every record this device would send, with the version it has now.
    /// Also fills in which kid owns each photo, drawing and conversation.
    func localStamps() -> [String: String] {
        var stamps: [String: String] = [:]
        owners = [:]
        for (loser, winner) in profiles.redirects {
            stamps[SyncKind.kid.recordName(loser)] = "merged:\(winner.uuidString)"
        }
        for kid in profiles.profiles {
            stamps[SyncKind.kid.recordName(kid.id)] = Self.stamp(kid)

            let photos = photoStore(for: kid.id)
            for id in photos.syncIDs {
                let name = SyncKind.photo.recordName(id)
                stamps[name] = Self.stamp(photos.syncEntry(for: id)?.deletedAt)
                owners[name] = kid.id
            }
            for drawing in drawingStore(for: kid.id).drawings {
                let name = SyncKind.drawing.recordName(drawing.id)
                stamps[name] = Self.stamp(drawing.savedAt)
                owners[name] = kid.id
            }
            for conversation in conversationStore(for: kid.id).conversations {
                let name = SyncKind.talk.recordName(conversation.id)
                stamps[name] = Self.stamp(conversation.endedAt)
                owners[name] = kid.id
            }
        }
        ownersAreComplete = true
        return stamps
    }

    /// The records for everything that is `kid`'s, to delete them with the kid.
    func recordNames(ofKid kid: UUID) -> [String] {
        photoStore(for: kid).syncIDs.map(SyncKind.photo.recordName)
            + drawingStore(for: kid).drawings.map { SyncKind.drawing.recordName($0.id) }
            + conversationStore(for: kid).conversations.map { SyncKind.talk.recordName($0.id) }
    }

    /// Notes that `recordName` belongs to `kid` (it was just saved there).
    func noteOwner(_ kid: UUID, of recordName: String) {
        owners[recordName] = kid
    }

    func forgetOwners() {
        forgetOtherStores()
        owners = [:]
        ownersAreComplete = false
    }

    private var owners: [String: UUID] = [:]
    private var ownersAreComplete = false

    private func owner(of recordName: String) -> UUID? {
        if let kid = owners[recordName] { return kid }
        if !ownersAreComplete { _ = localStamps() }
        return owners[recordName]
    }

    static func stamp(_ kid: KidProfile) -> String {
        "\(stamp(kid.modifiedAt ?? kid.createdAt))|\(stamp(kid.pictureModifiedAt))"
    }

    static func stamp(_ date: Date?) -> String {
        date.map { String(ProfileStore.seconds($0)) } ?? "-"
    }

    // MARK: - This device → iCloud

    /// The record to send for `recordName`, or `nil` when the thing is gone.
    /// `known` is what iCloud already has: the big file is only attached when
    /// it is new or has changed.
    func makeRecord(named recordName: String, zoneID: CKRecordZone.ID, known: SyncMetadata.Entry?) -> CKRecord? {
        guard let (kind, id) = SyncKind.parse(recordName) else { return nil }
        let record = known.flatMap { CKRecord.fromSystemFields($0.systemFields) }
            ?? CKRecord(recordType: kind.recordType, recordID: CKRecord.ID(recordName: recordName, zoneID: zoneID))

        switch kind {
        case .kid:
            if let winner = profiles.redirects[id] {
                record[SyncField.mergedInto] = winner.uuidString
                return record
            }
            guard let kid = profiles.profile(id) else { return nil }
            record[SyncField.name] = kid.name
            record[SyncField.age] = kid.age
            record[SyncField.colorIndex] = kid.colorIndex
            record[SyncField.createdAt] = kid.createdAt
            record[SyncField.modifiedAt] = kid.modifiedAt ?? kid.createdAt
            record[SyncField.hasPicture] = kid.hasPicture ? 1 : 0
            record[SyncField.pictureModifiedAt] = kid.pictureModifiedAt
            record[SyncField.settings] = ProfileStore.settingsData(profiles.syncedSettings(for: id))
            record[SyncField.birthday] = kid.birthday
            let picture = profiles.pictureFile(for: id)
            if !kid.hasPicture {
                record[SyncField.picture] = nil
            } else if known?.assetStamp != Self.stamp(kid.pictureModifiedAt),
                      fileManager.fileExists(atPath: picture.path) {
                record[SyncField.picture] = CKAsset(fileURL: picture)
            }

        case .photo:
            guard let kid = owner(of: recordName) else { return nil }
            let store = photoStore(for: kid)
            guard let entry = store.syncEntry(for: id) else { return nil }
            record[SyncField.kid] = kid.uuidString
            record[SyncField.capturedAt] = entry.photo.capturedAt
            record[SyncField.deletedAt] = entry.deletedAt
            if known == nil {
                let file = store.fileURL(for: entry.photo)
                guard fileManager.fileExists(atPath: file.path) else { return nil }
                record[SyncField.image] = CKAsset(fileURL: file)
            }

        case .drawing:
            guard let kid = owner(of: recordName) else { return nil }
            let store = drawingStore(for: kid)
            guard let drawing = store.drawings.first(where: { $0.id == id }) else { return nil }
            record[SyncField.kid] = kid.uuidString
            record[SyncField.savedAt] = drawing.savedAt
            if known?.assetStamp != Self.stamp(drawing.savedAt) {
                let strokes = store.strokesURL(for: drawing)
                let image = store.imageURL(for: drawing)
                guard fileManager.fileExists(atPath: strokes.path),
                      fileManager.fileExists(atPath: image.path)
                else { return nil }
                record[SyncField.strokes] = CKAsset(fileURL: strokes)
                record[SyncField.image] = CKAsset(fileURL: image)
            }

        case .talk:
            guard let kid = owner(of: recordName),
                  let conversation = conversationStore(for: kid).conversations.first(where: { $0.id == id }),
                  let json = ConversationStore.encode(conversation),
                  json.count <= Self.largestConversation
            else { return nil }
            record[SyncField.kid] = kid.uuidString
            record[SyncField.endedAt] = conversation.endedAt
            record[SyncField.json] = json
        }
        return record
    }

    // MARK: - iCloud → this device

    func apply(_ record: CKRecord) -> Outcome {
        guard let (kind, id) = SyncKind.parse(record.recordID.recordName) else { return .matched }
        let recordName = record.recordID.recordName

        switch kind {
        case .kid:
            if let winner = (record[SyncField.mergedInto] as? String).flatMap(UUID.init(uuidString:)) {
                profiles.merge(id, into: winner, report: false)
                forgetOwners()
                return .matched
            }
            // Folded into another kid here, and iCloud has not heard yet.
            guard profiles.redirects[id] == nil else { return .sendLocal }
            let remote = ProfileStore.RemoteKid(
                id: id,
                name: record[SyncField.name] as? String ?? "",
                age: record[SyncField.age] as? Int ?? KidProfile.defaultAge,
                colorIndex: record[SyncField.colorIndex] as? Int ?? 0,
                createdAt: record[SyncField.createdAt] as? Date ?? record.creationDate ?? .now,
                modifiedAt: record[SyncField.modifiedAt] as? Date ?? .distantPast,
                hasPicture: (record[SyncField.hasPicture] as? Int ?? 0) != 0,
                pictureModifiedAt: record[SyncField.pictureModifiedAt] as? Date,
                pictureFile: (record[SyncField.picture] as? CKAsset)?.fileURL,
                settings: ProfileStore.settings(from: record[SyncField.settings] as? Data),
                birthday: record[SyncField.birthday] as? String
            )
            return profiles.applyRemote(remote) ? .matched : .sendLocal

        case .photo:
            guard let capturedAt = record[SyncField.capturedAt] as? Date else { return .matched }
            let kid = owner(of: recordName) ?? resolvedKid(of: record)
            guard let kid else { return .matched }
            let applied = photoStore(for: kid).applyRemote(
                id: id,
                capturedAt: capturedAt,
                deletedAt: record[SyncField.deletedAt] as? Date,
                imageFile: (record[SyncField.image] as? CKAsset)?.fileURL
            )
            if applied { owners[recordName] = kid }
            return .matched

        case .drawing:
            guard let savedAt = record[SyncField.savedAt] as? Date else { return .matched }
            let kid = owner(of: recordName) ?? resolvedKid(of: record)
            guard let kid else { return .matched }
            let store = drawingStore(for: kid)
            guard let strokes = (record[SyncField.strokes] as? CKAsset)?.fileURL,
                  let image = (record[SyncField.image] as? CKAsset)?.fileURL
            else {
                // No files came (the record is only bookkeeping): nothing to take.
                let local = store.drawings.first { $0.id == id }
                return ProfileStore.seconds(local?.savedAt) > ProfileStore.seconds(savedAt) ? .sendLocal : .matched
            }
            let applied = store.applyRemote(id: id, savedAt: savedAt, strokesFile: strokes, imageFile: image)
            owners[recordName] = kid
            return applied ? .matched : .sendLocal

        case .talk:
            guard let conversation = (record[SyncField.json] as? Data).flatMap(ConversationStore.decode) else {
                return .matched
            }
            guard !ConversationStore.isExpired(conversation) else { return .deleteRemote }
            let kid = owner(of: recordName) ?? resolvedKid(of: record)
            guard let kid else { return .matched }
            let applied = conversationStore(for: kid).applyRemote(conversation)
            owners[recordName] = kid
            return applied ? .matched : .sendLocal
        }
    }

    /// The thing was deleted on another device.
    func applyDeletion(recordName: String) {
        guard let (kind, id) = SyncKind.parse(recordName) else { return }
        switch kind {
        case .kid:
            profiles.removeLocally(id)
            forgetOwners()
        case .photo:
            if let kid = owner(of: recordName) { photoStore(for: kid).removeRemote(id: id) }
        case .drawing:
            if let kid = owner(of: recordName) { drawingStore(for: kid).removeRemote(id: id) }
        case .talk:
            if let kid = owner(of: recordName) { conversationStore(for: kid).removeRemote(id: id) }
        }
        owners[recordName] = nil
    }

    /// The kid a record says it belongs to, following any merge. A kid whose
    /// own record has not arrived yet still gets a folder; it shows up when
    /// the kid does.
    private func resolvedKid(of record: CKRecord) -> UUID? {
        (record[SyncField.kid] as? String).flatMap(UUID.init(uuidString:)).map(profiles.resolve)
    }
}
