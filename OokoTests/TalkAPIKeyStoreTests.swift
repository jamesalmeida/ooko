import XCTest
@testable import Ooko

final class TalkAPIKeyStoreTests: XCTestCase {
    private var store: TalkAPIKeyStore!

    override func setUp() {
        super.setUp()
        store = TalkAPIKeyStore(service: "com.gsv.ooko.tests.\(UUID().uuidString)")
    }

    override func tearDown() {
        for provider in [TalkModelSettings.LiveProvider.gemini, .openAI, .xAI] {
            store.remove(for: provider)
        }
        super.tearDown()
    }

    func testSaveReadReplaceAndRemove() {
        XCTAssertNil(store.savedKey(for: .openAI))

        XCTAssertTrue(store.save("  sk-first  ", for: .openAI))
        XCTAssertEqual(store.savedKey(for: .openAI), "sk-first", "Pasted keys are trimmed")
        XCTAssertEqual(store.key(for: .openAI), "sk-first")

        XCTAssertTrue(store.save("sk-second", for: .openAI))
        XCTAssertEqual(store.savedKey(for: .openAI), "sk-second")

        store.remove(for: .openAI)
        XCTAssertNil(store.savedKey(for: .openAI))
    }

    func testKeysAreKeptPerProvider() {
        store.save("gemini-key", for: .gemini)
        store.save("xai-key", for: .xAI)

        XCTAssertEqual(store.savedKey(for: .gemini), "gemini-key")
        XCTAssertEqual(store.savedKey(for: .xAI), "xai-key")
        XCTAssertNil(store.savedKey(for: .openAI))
    }

    func testSavingAnEmptyKeyRemovesIt() {
        store.save("gemini-key", for: .gemini)
        XCTAssertTrue(store.save("   ", for: .gemini))
        XCTAssertNil(store.savedKey(for: .gemini))
    }

    func testASavedKeyIsNotCalledADeveloperKey() {
        store.save("gemini-key", for: .gemini)
        XCTAssertFalse(store.isUsingDeveloperKey(for: .gemini))
    }
}
