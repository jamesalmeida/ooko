import CloudKit
import PencilKit
import UIKit
import XCTest
@testable import Ooko

/// Two pretend devices pass records to each other, the way iCloud would,
/// without iCloud.
@MainActor
final class SyncLibraryTests: XCTestCase {
    private let zone = CKRecordZone.ID(zoneName: "Test", ownerName: CKCurrentUserDefaultName)
    private var devices: [Device] = []

    override func tearDown() async throws {
        for device in devices { device.cleanUp() }
        devices = []
    }

    @MainActor
    final class Device {
        let base: URL
        let defaults: UserDefaults
        let defaultsName: String
        let suitePrefix: String
        let profiles: ProfileStore
        let photos: PhotoStore
        let drawings: DrawingStore
        let conversations: ConversationStore
        let library: SyncLibrary

        init() {
            base = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            defaultsName = "SyncLibraryTests.\(UUID().uuidString)"
            defaults = UserDefaults(suiteName: defaultsName)!
            suitePrefix = "SyncLibraryTests.kid.\(UUID().uuidString)."
            profiles = ProfileStore(
                root: base.appendingPathComponent("OokoProfiles", isDirectory: true),
                legacyFolders: .legacy(in: base),
                defaults: defaults,
                suitePrefix: suitePrefix
            )
            let folders = profiles.currentFolders
            photos = PhotoStore(directory: folders.photos)
            drawings = DrawingStore(directory: folders.drawings)
            conversations = ConversationStore(directory: folders.conversations, defaults: defaults)
            library = SyncLibrary(profiles: profiles, photos: photos, drawings: drawings, conversations: conversations)
            profiles.onChange = { [weak self] change in
                if case .merged = change {
                    self?.library.forgetOwners()
                    self?.library.reloadLiveStores()
                }
            }
            profiles.onMergedFromElsewhere = { [weak self] _, _ in self?.library.reloadLiveStores() }
        }

        /// What the app does when the kid who is playing changes.
        func openCurrentKid() {
            let folders = profiles.currentFolders
            photos.open(directory: folders.photos)
            drawings.open(directory: folders.drawings)
            conversations.open(directory: folders.conversations, defaults: profiles.currentSettings)
            library.forgetOwners()
        }

        @discardableResult
        func addKid(_ name: String, age: Int = 5) -> KidProfile {
            let kid = profiles.add(name: name, age: age)
            openCurrentKid()
            return kid
        }

        func cleanUp() {
            for kid in profiles.profiles {
                profiles.settings(for: kid.id).removePersistentDomain(forName: suitePrefix + kid.id.uuidString)
            }
            defaults.removePersistentDomain(forName: defaultsName)
            try? FileManager.default.removeItem(at: base)
        }
    }

    private func makeDevice() -> Device {
        let device = Device()
        devices.append(device)
        return device
    }

    /// Everything `from` has, sent to `to`. Returns what `to` wants to send back.
    @discardableResult
    private func send(from: Device, to: Device) -> [String] {
        var sendBack: [String] = []
        // Kids' own records travel last, as they can from iCloud.
        let names = from.library.localStamps().keys.sorted { !$0.hasPrefix("kid") && $1.hasPrefix("kid") }
        for name in names {
            guard let record = from.library.makeRecord(named: name, zoneID: zone, known: nil) else {
                XCTFail("No record for \(name)")
                continue
            }
            if to.library.apply(record) == .sendLocal { sendBack.append(name) }
        }
        to.openCurrentKid()
        return sendBack
    }

    private func image(_ color: UIColor = .orange) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
    }

    private func drawing(strokes: Int) -> PKDrawing {
        let ink = PKInk(.pen, color: .black)
        return PKDrawing(strokes: (0..<strokes).map { index in
            let y = CGFloat(20 + index * 10)
            let points = [CGPoint(x: 10, y: y), CGPoint(x: 80, y: y)].map {
                PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: 0)
            }
            return PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: .now))
        })
    }

    // MARK: - Tests

    func testRecordNamesRoundTrip() {
        let id = UUID()
        for kind in SyncKind.allCases {
            let parsed = SyncKind.parse(kind.recordName(id))
            XCTAssertEqual(parsed?.kind, kind)
            XCTAssertEqual(parsed?.id, id)
        }
        XCTAssertNil(SyncKind.parse("nonsense"))
    }

    func testEverythingReachesANewDevice() throws {
        let ipad = makeDevice()
        let mia = ipad.addKid("Mia", age: 4)
        ipad.profiles.setPicture(image(.purple), for: mia.id)
        ipad.profiles.settings(for: mia.id).set(
            TalkModelSettings.Model.grokVoice.rawValue,
            forKey: TalkModelSettings.selectedModelKey
        )
        let kept = try ipad.photos.save(image: image(), capturedAt: Date(timeIntervalSince1970: 1_000))
        let binned = try ipad.photos.save(image: image(.blue), capturedAt: Date(timeIntervalSince1970: 2_000))
        try ipad.photos.delete(binned)
        let page = try ipad.drawings.save(drawing: drawing(strokes: 2), image: image(.green))
        let talk = UUID()
        ipad.conversations.record([TalkTurn(speaker: .child, text: "Hi Ooko")], in: talk, modelTitle: "Test")

        let phone = makeDevice()
        XCTAssertEqual(send(from: ipad, to: phone), [])

        let arrived = try XCTUnwrap(phone.profiles.current)
        XCTAssertEqual(arrived.id, mia.id)
        XCTAssertEqual(arrived.name, "Mia")
        XCTAssertEqual(arrived.age, 4)
        XCTAssertNotNil(phone.profiles.pictures[mia.id])
        XCTAssertEqual(
            phone.profiles.settings(for: mia.id).string(forKey: TalkModelSettings.selectedModelKey),
            TalkModelSettings.Model.grokVoice.rawValue
        )
        XCTAssertEqual(phone.photos.photos.map(\.id), [kept.id])
        XCTAssertEqual(phone.photos.trashedPhotos.map(\.id), [binned.id])
        XCTAssertNotNil(phone.photos.image(for: kept))
        XCTAssertNotNil(phone.photos.thumbnail(for: kept))
        XCTAssertEqual(phone.drawings.drawings.map(\.id), [page.id])
        XCTAssertEqual(phone.drawings.pencilDrawing(for: page)?.strokes.count, 2)
        XCTAssertNotNil(phone.drawings.thumbnail(for: page))
        XCTAssertEqual(phone.conversations.conversations.map(\.id), [talk])

        // Nothing looks changed afterwards, so nothing bounces back and forth.
        let onPhone = phone.library.localStamps()
        for (name, stamp) in ipad.library.localStamps() {
            XCTAssertEqual(onPhone[name], stamp, name)
            let record = try XCTUnwrap(ipad.library.makeRecord(named: name, zoneID: zone, known: nil))
            XCTAssertEqual(record.contentStamp, stamp, name)
        }
    }

    func testTheSameKidOnTwoDevicesBecomesOneWithEverythingFromBoth() throws {
        let ipad = makeDevice()
        let miaOnPad = ipad.addKid("Mia", age: 4)
        let padPhoto = try ipad.photos.save(image: image())
        let padPage = try ipad.drawings.save(drawing: drawing(strokes: 1), image: image())

        let phone = makeDevice()
        let miaOnPhone = phone.addKid("mia ", age: 4)
        let phonePhoto = try phone.photos.save(image: image(.blue))
        phone.conversations.record([TalkTurn(speaker: .child, text: "Hello")], in: UUID(), modelTitle: "Test")
        XCTAssertNotEqual(miaOnPad.id, miaOnPhone.id)

        // The phone turns on sync second and sees the iPad's Mia. Nothing is
        // combined until a parent says they are the same kid.
        send(from: ipad, to: phone)
        XCTAssertEqual(phone.profiles.profiles.count, 2)
        let pair = try XCTUnwrap(phone.profiles.sameNameKids.first)
        XCTAssertEqual(pair.keeps.id, miaOnPad.id, "The one made first stays")
        XCTAssertEqual(pair.joins.id, miaOnPhone.id)
        phone.profiles.combine(pair)
        phone.openCurrentKid()
        XCTAssertTrue(phone.profiles.sameNameKids.isEmpty)
        XCTAssertEqual(phone.profiles.profiles.map(\.id), [miaOnPad.id])
        XCTAssertEqual(phone.profiles.currentID, miaOnPad.id)
        XCTAssertEqual(Set(phone.photos.photos.map(\.id)), [padPhoto.id, phonePhoto.id])
        XCTAssertEqual(phone.drawings.drawings.map(\.id), [padPage.id])
        XCTAssertEqual(phone.conversations.conversations.count, 1)

        // The phone sends its things, and a signpost from its old Mia.
        let signpost = try XCTUnwrap(phone.library.makeRecord(
            named: SyncKind.kid.recordName(miaOnPhone.id), zoneID: zone, known: nil
        ))
        XCTAssertEqual(signpost[SyncField.mergedInto] as? String, miaOnPad.id.uuidString)
        send(from: phone, to: ipad)

        XCTAssertEqual(ipad.profiles.profiles.map(\.id), [miaOnPad.id])
        XCTAssertEqual(Set(ipad.photos.photos.map(\.id)), [padPhoto.id, phonePhoto.id])
        XCTAssertEqual(ipad.conversations.conversations.count, 1)
        XCTAssertEqual(ipad.profiles.resolve(miaOnPhone.id), miaOnPad.id)
    }

    func testSameNameKidsStaySeparateWhenAParentSaysSo() throws {
        let ipad = makeDevice()
        ipad.addKid("Sam")
        let phone = makeDevice()
        phone.addKid("Sam")
        let phonePhoto = try phone.photos.save(image: image())

        send(from: ipad, to: phone)
        let pair = try XCTUnwrap(phone.profiles.sameNameKids.first)
        phone.profiles.keepSeparate(pair)

        XCTAssertTrue(phone.profiles.sameNameKids.isEmpty)
        XCTAssertEqual(phone.profiles.profiles.count, 2)
        XCTAssertEqual(phone.photos.photos.map(\.id), [phonePhoto.id])
    }

    func testAPhotoFiledUnderAMergedKidLandsWithTheKidTheyBecame() throws {
        let ipad = makeDevice()
        let mia = ipad.addKid("Mia")
        let oldMia = UUID()
        ipad.profiles.merge(oldMia, into: mia.id)

        let source = makeDevice()
        source.addKid("Someone")
        let photo = try source.photos.save(image: image())
        let record = try XCTUnwrap(source.library.makeRecord(
            named: SyncKind.photo.recordName(photo.id), zoneID: zone, known: nil
        ))
        record[SyncField.kid] = oldMia.uuidString

        XCTAssertEqual(ipad.library.apply(record), .matched)
        XCTAssertEqual(ipad.photos.photos.map(\.id), [photo.id])
    }

    func testAPhotoThatArrivesBeforeItsKidShowsUpWhenTheKidDoes() throws {
        let ipad = makeDevice()
        let leo = ipad.addKid("Leo")
        let photo = try ipad.photos.save(image: image())

        let phone = makeDevice()
        phone.addKid("Mia")
        let photoRecord = try XCTUnwrap(ipad.library.makeRecord(
            named: SyncKind.photo.recordName(photo.id), zoneID: zone, known: nil
        ))
        XCTAssertEqual(phone.library.apply(photoRecord), .matched)
        XCTAssertNil(phone.profiles.profile(leo.id))

        let kidRecord = try XCTUnwrap(ipad.library.makeRecord(
            named: SyncKind.kid.recordName(leo.id), zoneID: zone, known: nil
        ))
        XCTAssertEqual(phone.library.apply(kidRecord), .matched)
        XCTAssertEqual(phone.library.photoStore(for: leo.id).photos.map(\.id), [photo.id])
    }

    func testTrashRestoreAndDeleteFollowAPhoto() throws {
        let ipad = makeDevice()
        ipad.addKid("Mia")
        let photo = try ipad.photos.save(image: image())
        let phone = makeDevice()
        send(from: ipad, to: phone)
        let name = SyncKind.photo.recordName(photo.id)

        try ipad.photos.delete(photo)
        send(from: ipad, to: phone)
        XCTAssertTrue(phone.photos.photos.isEmpty)
        XCTAssertEqual(phone.photos.trashedPhotos.map(\.id), [photo.id])

        try ipad.photos.restore(XCTUnwrap(ipad.photos.trashedPhotos.first))
        send(from: ipad, to: phone)
        XCTAssertEqual(phone.photos.photos.map(\.id), [photo.id])

        phone.library.applyDeletion(recordName: name)
        XCTAssertNil(phone.photos.syncEntry(for: photo.id))
        XCTAssertNil(phone.photos.image(for: photo))
    }

    func testTheNewestDrawingWins() throws {
        let ipad = makeDevice()
        ipad.addKid("Mia")
        let page = try ipad.drawings.save(
            drawing: drawing(strokes: 1), image: image(), savedAt: Date(timeIntervalSince1970: 1_000)
        )
        let phone = makeDevice()
        send(from: ipad, to: phone)

        // Edited on the phone later.
        try phone.drawings.save(
            drawing: drawing(strokes: 3), image: image(), replacing: page.id, savedAt: Date(timeIntervalSince1970: 5_000)
        )
        // The iPad's older copy does not replace it; the phone asks to send its own.
        XCTAssertEqual(send(from: ipad, to: phone), [SyncKind.drawing.recordName(page.id)])
        XCTAssertEqual(phone.drawings.pencilDrawing(for: page)?.strokes.count, 3)

        send(from: phone, to: ipad)
        XCTAssertEqual(ipad.drawings.pencilDrawing(for: page)?.strokes.count, 3)
    }

    func testTheNewestKidChangeWinsAndSettingsFollow() throws {
        let ipad = makeDevice()
        let mia = ipad.addKid("Mia", age: 4)
        let phone = makeDevice()
        send(from: ipad, to: phone)

        var older = try XCTUnwrap(ipad.profiles.profile(mia.id))
        older.name = "Mia B"
        ipad.profiles.update(older)
        var onPhone = try XCTUnwrap(phone.profiles.profile(mia.id))
        onPhone.age = 5
        phone.profiles.update(onPhone)
        // Make the phone's change clearly the later one.
        var later = try XCTUnwrap(phone.profiles.profile(mia.id))
        later.modifiedAt = Date().addingTimeInterval(60)
        phone.profiles.applyRemote(ProfileStore.RemoteKid(
            id: later.id, name: later.name, age: later.age, colorIndex: later.colorIndex,
            createdAt: later.createdAt, modifiedAt: later.modifiedAt!, hasPicture: false,
            pictureModifiedAt: nil, pictureFile: nil,
            settings: [TalkPromptSettings.customPromptKey: "Be silly"]
        ))

        XCTAssertEqual(send(from: ipad, to: phone), [SyncKind.kid.recordName(mia.id)])
        XCTAssertEqual(phone.profiles.profile(mia.id)?.name, "Mia")
        XCTAssertEqual(phone.profiles.profile(mia.id)?.age, 5)

        send(from: phone, to: ipad)
        XCTAssertEqual(ipad.profiles.profile(mia.id)?.name, "Mia")
        XCTAssertEqual(ipad.profiles.profile(mia.id)?.age, 5)
        XCTAssertEqual(
            ipad.profiles.settings(for: mia.id).string(forKey: TalkPromptSettings.customPromptKey),
            "Be silly"
        )
    }

    func testAKidRemovedElsewhereIsRemovedHereWithTheirThings() throws {
        let ipad = makeDevice()
        ipad.addKid("Mia")
        let leo = ipad.addKid("Leo")
        try ipad.photos.save(image: image())
        let phone = makeDevice()
        send(from: ipad, to: phone)
        XCTAssertEqual(phone.profiles.profiles.count, 2)

        let leoPhotos = phone.profiles.folders(for: leo.id).photos
        XCTAssertTrue(FileManager.default.fileExists(atPath: leoPhotos.path))
        phone.library.applyDeletion(recordName: SyncKind.kid.recordName(leo.id))
        XCTAssertEqual(phone.profiles.profiles.map(\.name), ["Mia"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: leoPhotos.path))
    }

    func testOnlyNewOrChangedFilesAreAttached() throws {
        let ipad = makeDevice()
        ipad.addKid("Mia")
        let photo = try ipad.photos.save(image: image())
        let name = SyncKind.photo.recordName(photo.id)

        let first = try XCTUnwrap(ipad.library.makeRecord(named: name, zoneID: zone, known: nil))
        XCTAssertNotNil(first[SyncField.image])

        var metadata = SyncMetadata()
        metadata.remember(first)
        let again = try XCTUnwrap(ipad.library.makeRecord(named: name, zoneID: zone, known: metadata.records[name]))
        XCTAssertNil(again[SyncField.image], "A photo's file is sent once")
        XCTAssertEqual(again.recordID, first.recordID)
    }

    func testMovingBetweenDevelopmentAndTestFlightBuildsStartsSyncAgain() throws {
        let ipad = makeDevice()
        ipad.addKid("Mia")
        let photo = try ipad.photos.save(image: image())
        let record = try XCTUnwrap(ipad.library.makeRecord(
            named: SyncKind.photo.recordName(photo.id), zoneID: zone, known: nil
        ))

        // Written by a development build before the database was recorded.
        var metadata = SyncMetadata()
        metadata.remember(record)
        metadata.didFirstSync = true

        XCTAssertFalse(metadata.adopt(environment: "development"))
        XCTAssertEqual(metadata.records.count, 1)
        XCTAssertTrue(metadata.didFirstSync)

        // The TestFlight build: a different database, so nothing is assumed sent.
        XCTAssertTrue(metadata.adopt(environment: "production"))
        XCTAssertTrue(metadata.records.isEmpty)
        XCTAssertFalse(metadata.didFirstSync)
        XCTAssertNil(metadata.engineState)
        XCTAssertFalse(metadata.adopt(environment: "production"))
    }

    func testSettingsChangesMarkTheKidChanged() throws {
        let ipad = makeDevice()
        let mia = ipad.addKid("Mia")
        ipad.profiles.noteSettingsChanges()
        let before = try XCTUnwrap(ipad.profiles.profile(mia.id)?.modifiedAt)

        var reported: [ProfileStore.Change] = []
        ipad.profiles.onChange = { reported.append($0) }
        ipad.profiles.noteSettingsChanges()
        XCTAssertTrue(reported.isEmpty)

        ipad.profiles.settings(for: mia.id).set("Be silly", forKey: TalkPromptSettings.customPromptKey)
        ipad.profiles.noteSettingsChanges()
        XCTAssertEqual(reported, [.saved(mia.id)])
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(ipad.profiles.profile(mia.id)?.modifiedAt), before)
    }
}
