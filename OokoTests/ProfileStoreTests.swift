import UIKit
import XCTest
@testable import Ooko

@MainActor
final class ProfileStoreTests: XCTestCase {
    private var base: URL!
    private var defaults: UserDefaults!
    private var defaultsName: String!
    private var suitePrefix: String!

    override func setUp() async throws {
        base = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defaultsName = "ProfileStoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsName)
        suitePrefix = "ProfileStoreTests.kid.\(UUID().uuidString)."
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: base)
        defaults.removePersistentDomain(forName: defaultsName)
    }

    private var legacy: ProfileFolders { .legacy(in: base) }

    private func makeStore() -> ProfileStore {
        ProfileStore(
            root: base.appendingPathComponent("OokoProfiles", isDirectory: true),
            legacyFolders: legacy,
            defaults: defaults,
            suitePrefix: suitePrefix
        )
    }

    func testFreshInstallHasNoKidAndUsesTheOldFolders() {
        let store = makeStore()
        XCTAssertTrue(store.profiles.isEmpty)
        XCTAssertNil(store.current)
        XCTAssertFalse(store.needsChoice)
        XCTAssertEqual(store.currentFolders, legacy)
    }

    func testFirstKidTakesOverPhotosDrawingsConversationsAndSettings() throws {
        let photo = legacy.photos.appendingPathComponent("photos.json")
        try FileManager.default.createDirectory(at: legacy.photos, withIntermediateDirectories: true)
        try Data("[]".utf8).write(to: photo)
        try FileManager.default.createDirectory(at: legacy.conversations, withIntermediateDirectories: true)
        defaults.set(TalkModelSettings.Model.openAIRealtime.rawValue, forKey: TalkModelSettings.selectedModelKey)
        defaults.set(false, forKey: "lettersVoiceEnabled")

        let store = makeStore()
        let mia = store.add(name: "  Mia ", age: 4)

        XCTAssertEqual(mia.name, "Mia")
        XCTAssertEqual(store.currentID, mia.id)
        let folders = store.folders(for: mia.id)
        XCTAssertEqual(store.currentFolders, folders)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folders.photos.appendingPathComponent("photos.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folders.conversations.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.photos.path))

        let settings = store.settings(for: mia.id)
        XCTAssertEqual(settings.string(forKey: TalkModelSettings.selectedModelKey), TalkModelSettings.Model.openAIRealtime.rawValue)
        XCTAssertEqual(settings.object(forKey: "lettersVoiceEnabled") as? Bool, false)
        XCTAssertNil(defaults.object(forKey: TalkModelSettings.selectedModelKey))
        XCTAssertTrue(defaults.bool(forKey: ProfileStore.legacyAdoptedKey))
        settings.removePersistentDomain(forName: suitePrefix + mia.id.uuidString)
    }

    func testAnInstallWithAChildNameBecomesTheirProfile() {
        defaults.set("Leo", forKey: ProfileStore.legacyNameKey)
        defaults.set(7, forKey: ProfileStore.legacyAgeKey)

        let store = makeStore()
        XCTAssertEqual(store.profiles.map(\.name), ["Leo"])
        XCTAssertEqual(store.current?.age, 7)
        XCTAssertNil(defaults.string(forKey: ProfileStore.legacyNameKey))
        XCTAssertFalse(store.needsChoice)
    }

    func testSecondKidGetsTheirOwnFoldersAndStartsWithTheSameTalkModel() {
        let store = makeStore()
        let mia = store.add(name: "Mia", age: 4)
        store.settings(for: mia.id).set(TalkModelSettings.Model.grokVoice.rawValue, forKey: TalkModelSettings.selectedModelKey)
        store.settings(for: mia.id).set("Be silly", forKey: TalkPromptSettings.customPromptKey)

        let leo = store.add(name: "Leo", age: 7)
        XCTAssertEqual(store.currentID, leo.id)
        XCTAssertNotEqual(store.folders(for: leo.id), store.folders(for: mia.id))
        XCTAssertNotEqual(leo.colorIndex, mia.colorIndex)

        let leoSettings = store.settings(for: leo.id)
        XCTAssertEqual(leoSettings.string(forKey: TalkModelSettings.selectedModelKey), TalkModelSettings.Model.grokVoice.rawValue)
        XCTAssertNil(leoSettings.string(forKey: TalkPromptSettings.customPromptKey))

        for id in [mia.id, leo.id] {
            store.settings(for: id).removePersistentDomain(forName: suitePrefix + id.uuidString)
        }
    }

    func testTwoKidsAskWhoIsPlayingOnLaunchAndAfterALongTimeAway() {
        let first = makeStore()
        let mia = first.add(name: "Mia", age: 4)
        let leo = first.add(name: "Leo", age: 7)
        XCTAssertFalse(first.needsChoice)

        let relaunched = makeStore()
        XCTAssertTrue(relaunched.needsChoice)
        XCTAssertEqual(relaunched.currentID, leo.id)
        relaunched.select(mia.id)
        XCTAssertFalse(relaunched.needsChoice)
        XCTAssertEqual(relaunched.currentID, mia.id)

        let now = Date()
        relaunched.appDidEnterBackground(at: now)
        relaunched.appDidBecomeActive(at: now.addingTimeInterval(60))
        XCTAssertFalse(relaunched.needsChoice)
        relaunched.appDidEnterBackground(at: now)
        relaunched.appDidBecomeActive(at: now.addingTimeInterval(ProfileStore.askAgainAfter + 1))
        XCTAssertTrue(relaunched.needsChoice)
    }

    func testPictureIsSavedSquareAndRemoved() {
        let store = makeStore()
        let mia = store.add(name: "Mia", age: 4)
        let wide = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 600)).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 900, height: 600))
        }

        store.setPicture(wide, for: mia.id)
        XCTAssertTrue(store.current?.hasPicture ?? false)
        XCTAssertEqual(store.pictures[mia.id]?.size, CGSize(width: ProfileStore.pictureSide, height: ProfileStore.pictureSide))

        let reloaded = makeStore()
        XCTAssertNotNil(reloaded.pictures[mia.id])

        reloaded.setPicture(nil, for: mia.id)
        XCTAssertFalse(reloaded.current?.hasPicture ?? true)
        XCTAssertNil(reloaded.pictures[mia.id])
    }

    func testRemovingAKidDeletesTheirThingsButNeverTheLastKid() throws {
        let store = makeStore()
        let mia = store.add(name: "Mia", age: 4)
        let leo = store.add(name: "Leo", age: 7)
        let leoPhotos = store.folders(for: leo.id).photos
        try FileManager.default.createDirectory(at: leoPhotos, withIntermediateDirectories: true)
        store.settings(for: leo.id).set("x", forKey: TalkPromptSettings.customPromptKey)

        store.delete(leo.id)
        XCTAssertEqual(store.profiles.map(\.id), [mia.id])
        XCTAssertEqual(store.currentID, mia.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: leoPhotos.path))

        store.delete(mia.id)
        XCTAssertEqual(store.profiles.map(\.id), [mia.id])
        store.settings(for: mia.id).removePersistentDomain(forName: suitePrefix + mia.id.uuidString)
    }

    func testPhotoStoreSwitchesKids() throws {
        let store = makeStore()
        let mia = store.add(name: "Mia", age: 4)
        let leo = store.add(name: "Leo", age: 7)

        let photos = PhotoStore(directory: store.folders(for: mia.id).photos)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        try photos.save(image: image)
        XCTAssertEqual(photos.photos.count, 1)

        photos.open(directory: store.folders(for: leo.id).photos)
        XCTAssertTrue(photos.photos.isEmpty)

        photos.open(directory: store.folders(for: mia.id).photos)
        XCTAssertEqual(photos.photos.count, 1)
    }
}
