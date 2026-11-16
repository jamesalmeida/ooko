import CloudKit
import Foundation

/// What syncs through iCloud, and what each thing is called there.
///
/// Every record's name is `<kind>-<uuid>`, so a record's kind is known from
/// its name alone. Photos, drawings and conversations carry the kid they
/// belong to in `kid`.
enum SyncKind: String, CaseIterable {
    case kid
    case photo
    case drawing
    case talk

    var recordType: String {
        switch self {
        case .kid: "Kid"
        case .photo: "Photo"
        case .drawing: "Drawing"
        case .talk: "Talk"
        }
    }

    init?(recordType: String) {
        guard let kind = SyncKind.allCases.first(where: { $0.recordType == recordType }) else { return nil }
        self = kind
    }

    func recordName(_ id: UUID) -> String {
        "\(rawValue)-\(id.uuidString)"
    }

    static func parse(_ recordName: String) -> (kind: SyncKind, id: UUID)? {
        guard let dash = recordName.firstIndex(of: "-"),
              let kind = SyncKind(rawValue: String(recordName[..<dash])),
              let id = UUID(uuidString: String(recordName[recordName.index(after: dash)...]))
        else { return nil }
        return (kind, id)
    }
}

/// Field names on the iCloud records.
enum SyncField {
    static let kid = "kid"
    // Kid
    static let name = "name"
    static let age = "age"
    static let colorIndex = "colorIndex"
    static let createdAt = "createdAt"
    static let modifiedAt = "modifiedAt"
    static let hasPicture = "hasPicture"
    static let picture = "picture"
    static let pictureModifiedAt = "pictureModifiedAt"
    static let settings = "settings"
    /// "yyyy-MM-dd", or missing.
    static let birthday = "birthday"
    /// Set when this kid was folded into another: that kid's id.
    static let mergedInto = "mergedInto"
    // Photo
    static let capturedAt = "capturedAt"
    static let deletedAt = "deletedAt"
    static let image = "image"
    // Drawing
    static let savedAt = "savedAt"
    static let strokes = "strokes"
    // Talk
    static let endedAt = "endedAt"
    static let json = "json"
}

extension CKRecord {
    /// What this record says about its content, to tell whether the copy on
    /// this device has changed since it was last sent or received.
    var contentStamp: String {
        func seconds(_ key: String) -> String {
            (self[key] as? Date).map { String(ProfileStore.seconds($0)) } ?? "-"
        }
        switch SyncKind(recordType: recordType) {
        case .kid:
            if let winner = self[SyncField.mergedInto] as? String { return "merged:\(winner)" }
            return "\(seconds(SyncField.modifiedAt))|\(seconds(SyncField.pictureModifiedAt))"
        case .photo:
            return seconds(SyncField.deletedAt)
        case .drawing:
            return seconds(SyncField.savedAt)
        case .talk:
            return seconds(SyncField.endedAt)
        case nil:
            return ""
        }
    }

    /// Which version of the big file (picture, photo, drawing) iCloud has.
    var assetStamp: String {
        switch SyncKind(recordType: recordType) {
        case .kid:
            (self[SyncField.pictureModifiedAt] as? Date).map { String(ProfileStore.seconds($0)) } ?? "-"
        case .photo:
            "1"
        case .drawing:
            (self[SyncField.savedAt] as? Date).map { String(ProfileStore.seconds($0)) } ?? "-"
        case .talk, nil:
            ""
        }
    }

    func encodedSystemFields() -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    static func fromSystemFields(_ data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }
}

/// What this device remembers about iCloud between launches: where the sync
/// engine got to, and for every record, iCloud's bookkeeping for it and which
/// version was last sent or received. Kept out of device backups: it only
/// makes sense on this device.
struct SyncMetadata: Codable {
    struct Entry: Codable {
        var systemFields: Data
        var contentStamp: String
        var assetStamp: String
    }

    /// Which iCloud database this is about: "development" or "production".
    /// Missing in files written before this was recorded, which only
    /// development builds ever wrote.
    var environment: String?
    var engineState: CKSyncEngine.State.Serialization?
    var records: [String: Entry] = [:]
    /// Everything on this device has been offered to iCloud at least once.
    var didFirstSync = false

    /// Development builds and TestFlight or App Store builds talk to two
    /// separate iCloud databases. When a device moves from one kind of build
    /// to the other, what it remembers is about the wrong database: start
    /// again, so everything on the device is offered to the new one.
    /// Returns true when it started again.
    @discardableResult
    mutating func adopt(environment current: String) -> Bool {
        let remembered = environment ?? "development"
        guard remembered != current else {
            environment = current
            return false
        }
        self = SyncMetadata()
        environment = current
        return true
    }

    mutating func remember(_ record: CKRecord) {
        records[record.recordID.recordName] = Entry(
            systemFields: record.encodedSystemFields(),
            contentStamp: record.contentStamp,
            assetStamp: record.assetStamp
        )
    }

    static func load(from url: URL) -> SyncMetadata {
        guard let data = try? Data(contentsOf: url),
              let saved = try? PropertyListDecoder().decode(SyncMetadata.self, from: data)
        else { return SyncMetadata() }
        return saved
    }

    func save(to url: URL) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(self) else { return }
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableFolder = folder
        try? mutableFolder.setResourceValues(values)
        try? data.write(to: url, options: .atomic)
    }
}
