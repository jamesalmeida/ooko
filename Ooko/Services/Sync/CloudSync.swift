import CloudKit
import Foundation
import UIKit

/// iCloud sync, when a parent turns it on in Settings. Kids, their settings,
/// photos, drawings and Talk conversations go to the family's own private
/// iCloud database (CloudKit, one zone) and come back on their other devices.
/// Ooko has no server and no account of its own.
///
/// `SyncLibrary` decides what a record means; this class owns the
/// `CKSyncEngine`, what is waiting to be sent, and what a parent sees.
@MainActor
final class CloudSync: ObservableObject {
    static let containerID = "iCloud.com.gsv.ooko"
    static let zoneID = CKRecordZone.ID(zoneName: "Ooko", ownerName: CKCurrentUserDefaultName)
    static let enabledKey = "iCloudSyncEnabled"
    /// Records sent at a time. Photos carry files, so batches stay small.
    static let batchSize = 30

    /// Which iCloud database this build uses. A build signed for development
    /// (run from Xcode, or installed from a Mac) uses the development one;
    /// TestFlight and App Store builds use production.
    static var environment: String {
        #if DEBUG
        return "development"
        #else
        let signedForDevelopment = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") != nil
        return signedForDevelopment ? "development" : "production"
        #endif
    }

    enum Status: Equatable {
        case off
        case starting
        /// Not signed in to iCloud (or iCloud is restricted) on this device.
        case noAccount
        case syncing
        case upToDate(Date)
        case problem(String)
    }

    @Published private(set) var isEnabled: Bool
    @Published private(set) var status: Status = .off
    /// Sync was just turned on and the first look at iCloud is not done:
    /// kids made on another device may be about to appear.
    @Published private(set) var isLookingForKids = false

    let library: SyncLibrary
    private let profiles: ProfileStore
    private let defaults: UserDefaults
    private let metadataURL: URL
    private var metadata: SyncMetadata
    private var engine: CKSyncEngine?
    private var database: CKDatabase?
    private var firstSyncTask: Task<Void, Never>?
    private var settingsObserver: NSObjectProtocol?
    private var settingsCheck: Task<Void, Never>?
    private var activity = 0

    init(
        profiles: ProfileStore,
        photos: PhotoStore,
        drawings: DrawingStore,
        conversations: ConversationStore,
        defaults: UserDefaults = .standard
    ) {
        self.profiles = profiles
        self.defaults = defaults
        library = SyncLibrary(profiles: profiles, photos: photos, drawings: drawings, conversations: conversations)
        metadataURL = ProfileFolders.applicationSupport
            .appendingPathComponent("OokoSync", isDirectory: true)
            .appendingPathComponent("state.plist")
        metadata = SyncMetadata.load(from: metadataURL)
        if metadata.adopt(environment: Self.environment) {
            metadata.save(to: metadataURL)
        }
        isEnabled = defaults.bool(forKey: Self.enabledKey)

        // Every store reports what it saves and removes on this device.
        library.onLocalChange = { [weak self] kind, change, kid in
            self?.storeChanged(change, kind: kind, kid: kid)
        }
        profiles.onChange = { [weak self] in self?.profilesChanged($0) }
        profiles.onMergedFromElsewhere = { [weak self] _, _ in self?.library.reloadLiveStores() }

        // A kid's settings live in UserDefaults; notice when one changes.
        settingsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.settingsMayHaveChanged() }
        }

        if isEnabled { start() }
        library.startListening()
    }

    // MARK: - Turning it on and off

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        if enabled {
            start()
        } else {
            stop()
        }
    }

    /// Opening the app is a good moment to catch up.
    func appDidBecomeActive() {
        guard isEnabled, let engine else { return }
        if status == .noAccount || !metadata.didFirstSync {
            // Maybe they have signed in to iCloud since, or are back online.
            checkAccountThenSync()
        } else {
            Task { try? await engine.fetchChanges() }
        }
    }

    private func start() {
        guard engine == nil else { return }
        status = .starting
        profiles.noteSettingsChanges()
        let container = CKContainer(identifier: Self.containerID)
        let configuration = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: metadata.engineState,
            delegate: self
        )
        engine = CKSyncEngine(configuration)
        database = container.privateCloudDatabase
        checkAccountThenSync()
    }

    private func checkAccountThenSync() {
        Task {
            let account = try? await CKContainer(identifier: Self.containerID).accountStatus()
            guard isEnabled, engine != nil else { return }
            // Silent pushes tell the engine another device changed something.
            UIApplication.shared.registerForRemoteNotifications()
            if account != .available {
                status = .noAccount
                return
            }
            if status == .noAccount { status = .starting }
            if metadata.didFirstSync {
                sendWhatChanged()
            } else {
                beginFirstSync()
            }
        }
    }

    private func stop() {
        firstSyncTask?.cancel()
        firstSyncTask = nil
        isLookingForKids = false
        let stopping = engine
        engine = nil
        database = nil
        activity = 0
        status = .off
        Task { await stopping?.cancelOperations() }
    }

    /// First time on this device (or after iCloud was reset): look at what
    /// iCloud already has, then offer everything iCloud does not have yet.
    /// Kids with the same name on both sides stay two kids until a parent
    /// says they are one (`ProfileStore.sameNameKids`, asked in Settings).
    private func beginFirstSync() {
        guard firstSyncTask == nil, let engine else { return }
        let hadNoKids = profiles.profiles.isEmpty
        isLookingForKids = hadNoKids
        firstSyncTask = Task {
            defer {
                firstSyncTask = nil
                isLookingForKids = false
            }
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
            do {
                try await engine.fetchChanges()
            } catch {
                guard isEnabled else { return }
                status = .problem(Self.message(for: error))
                return
            }
            guard isEnabled, self.engine === engine else { return }
            if hadNoKids { profiles.askWhoIsPlaying() }
            metadata.didFirstSync = true
            sendWhatChanged()
            saveMetadata()
        }
    }

    // MARK: - What changed on this device

    private func storeChanged(_ change: StoreChange, kind: SyncKind, kid: UUID?) {
        switch change {
        case .saved(let id):
            let name = kind.recordName(id)
            if let kid { library.noteOwner(kid, of: name) }
            enqueue(saves: [name])
        case .deleted(let id):
            enqueue(deletes: [kind.recordName(id)])
        }
    }

    private func profilesChanged(_ change: ProfileStore.Change) {
        switch change {
        case .saved(let id):
            enqueue(saves: [SyncKind.kid.recordName(id)])
        case .willDelete(let id):
            enqueue(deletes: library.recordNames(ofKid: id) + [SyncKind.kid.recordName(id)])
            library.forgetOwners()
        case .merged(let loser, let winner):
            library.forgetOwners()
            library.reloadLiveStores()
            // The loser's record becomes a signpost to the winner.
            enqueue(saves: [SyncKind.kid.recordName(loser), SyncKind.kid.recordName(winner)])
        }
    }

    private func settingsMayHaveChanged() {
        guard isEnabled, settingsCheck == nil else { return }
        settingsCheck = Task {
            try? await Task.sleep(for: .seconds(2))
            settingsCheck = nil
            profiles.noteSettingsChanges()
        }
    }

    /// Compares everything on this device with what was last sent or received
    /// and queues the differences. Catches changes made while sync was off.
    private func sendWhatChanged() {
        guard metadata.didFirstSync else { return }
        let local = library.localStamps()
        let changed = local.filter { metadata.records[$0.key]?.contentStamp != $0.value }.map(\.key)
        enqueue(saves: changed)
        if changed.isEmpty, activity == 0, case .starting = status {
            status = .upToDate(.now)
        }
    }

    private func enqueue(saves: [String] = [], deletes: [String] = []) {
        guard let engine, metadata.didFirstSync, !(saves.isEmpty && deletes.isEmpty) else { return }
        engine.state.add(pendingRecordZoneChanges:
            saves.map { .saveRecord(recordID($0)) } + deletes.map { .deleteRecord(recordID($0)) }
        )
    }

    private func recordID(_ name: String) -> CKRecord.ID {
        CKRecord.ID(recordName: name, zoneID: Self.zoneID)
    }

    // MARK: - Engine events

    fileprivate func handle(_ event: CKSyncEngine.Event) {
        switch event {
        case .stateUpdate(let update):
            metadata.engineState = update.stateSerialization
            saveMetadata()

        case .accountChange(let change):
            switch change.changeType {
            case .signIn:
                if status == .noAccount { checkAccountThenSync() }
            case .signOut, .switchAccounts:
                // Another iCloud account must not get this family's things
                // without a parent choosing to. Everything stays on the device.
                forgetICloud()
                setEnabled(false)
                status = .noAccount
            @unknown default:
                break
            }

        case .fetchedDatabaseChanges(let changes):
            if changes.deletions.contains(where: { $0.zoneID == Self.zoneID }) {
                // Ooko's data was deleted from iCloud (Settings → iCloud →
                // Manage Storage). Keep what is on the device and stop syncing.
                forgetICloud()
                setEnabled(false)
            }

        case .fetchedRecordZoneChanges(let changes):
            for modification in changes.modifications {
                received(modification.record)
            }
            for deletion in changes.deletions {
                let name = deletion.recordID.recordName
                library.applyDeletion(recordName: name)
                metadata.records[name] = nil
            }
            saveMetadata()

        case .sentRecordZoneChanges(let sent):
            for record in sent.savedRecords {
                metadata.remember(record)
            }
            for id in sent.deletedRecordIDs {
                metadata.records[id.recordName] = nil
            }
            for failure in sent.failedRecordSaves {
                saveFailed(failure.record, error: failure.error)
            }
            saveMetadata()

        case .willFetchChanges, .willSendChanges:
            activity += 1
            status = .syncing

        case .didFetchChanges, .didSendChanges:
            activity = max(0, activity - 1)
            if activity == 0, case .syncing = status {
                status = .upToDate(.now)
            }

        default:
            break
        }
    }

    private func received(_ record: CKRecord) {
        metadata.remember(record)
        switch library.apply(record) {
        case .matched:
            break
        case .sendLocal:
            // Forget the version iCloud has so the next look sees a difference.
            metadata.records[record.recordID.recordName]?.contentStamp = ""
            enqueueEvenDuringFirstSync(save: record.recordID)
        case .deleteRemote:
            engine?.state.add(pendingRecordZoneChanges: [.deleteRecord(record.recordID)])
        }
    }

    private func enqueueEvenDuringFirstSync(save id: CKRecord.ID) {
        engine?.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
    }

    private func saveFailed(_ record: CKRecord, error: CKError) {
        let id = record.recordID
        switch error.code {
        case .serverRecordChanged:
            // Another device got there first. Take its version (the newest
            // change wins inside `apply`), and send ours again if it is newer.
            // Asked for again in full: the copy in the error has no files.
            let fallback = error.serverRecord
            Task {
                if let fresh = try? await database?.record(for: id) {
                    received(fresh)
                } else if let fallback {
                    received(fallback)
                }
                saveMetadata()
            }
        case .zoneNotFound, .userDeletedZone:
            engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
            engine?.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
        case .unknownItem:
            // iCloud no longer has it; send it as new.
            metadata.records[id.recordName] = nil
            engine?.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
        case .quotaExceeded:
            status = .problem("iCloud storage is full")
        case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable,
             .requestRateLimited, .notAuthenticated, .operationCancelled:
            // The engine tries these again by itself.
            break
        default:
            status = .problem(Self.message(for: error))
        }
    }

    fileprivate func nextBatch(
        _ context: CKSyncEngine.SendChangesContext,
        engine: CKSyncEngine
    ) -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let pending = engine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        var saves: [CKRecord] = []
        var deletes: [CKRecord.ID] = []

        for change in pending {
            guard saves.count + deletes.count < Self.batchSize else { break }
            switch change {
            case .saveRecord(let id):
                if let record = library.makeRecord(
                    named: id.recordName,
                    zoneID: Self.zoneID,
                    known: metadata.records[id.recordName]
                ) {
                    saves.append(record)
                } else {
                    // It is gone from this device; nothing to send.
                    engine.state.remove(pendingRecordZoneChanges: [change])
                }
            case .deleteRecord(let id):
                deletes.append(id)
            @unknown default:
                break
            }
        }

        guard !(saves.isEmpty && deletes.isEmpty) else { return nil }
        return CKSyncEngine.RecordZoneChangeBatch(
            recordsToSave: saves,
            recordIDsToDelete: deletes,
            atomicByZone: false
        )
    }

    // MARK: - Housekeeping

    /// Drops everything remembered about iCloud. Nothing on the device changes.
    private func forgetICloud() {
        metadata = SyncMetadata()
        metadata.environment = Self.environment
        saveMetadata()
    }

    private func saveMetadata() {
        metadata.save(to: metadataURL)
    }

    private static func message(for error: Error) -> String {
        guard let error = error as? CKError else { return "Couldn’t reach iCloud" }
        switch error.code {
        case .notAuthenticated: return "Sign in to iCloud in the Settings app"
        case .networkFailure, .networkUnavailable: return "No internet connection"
        case .quotaExceeded: return "iCloud storage is full"
        default: return "iCloud problem (\(error.code.rawValue))"
        }
    }
}

extension CloudSync: CKSyncEngineDelegate {
    nonisolated func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        await handle(event)
    }

    nonisolated func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        await nextBatch(context, engine: syncEngine)
    }
}
