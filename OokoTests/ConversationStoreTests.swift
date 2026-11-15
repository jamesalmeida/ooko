import XCTest
@testable import Ooko

@MainActor
final class ConversationStoreTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        suiteName = "ConversationStoreTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func makeStore() -> ConversationStore {
        ConversationStore(directory: directory, defaults: defaults)
    }

    func testRecordAppendsTurnsAndSurvivesReload() {
        let store = makeStore()
        let id = UUID()
        let start = Date(timeIntervalSinceNow: -120)

        store.record(
            [
                TalkTurn(speaker: .child, text: "Do fish sleep?", at: start),
                TalkTurn(speaker: .ooko, text: "They rest, but their eyes stay open.", at: start),
            ],
            in: id,
            modelTitle: "Test Voice",
            at: start
        )
        store.record(
            [TalkTurn(speaker: .child, text: "Why?")],
            in: id,
            modelTitle: "Test Voice"
        )

        XCTAssertEqual(store.conversations.count, 1)
        let saved = try? XCTUnwrap(store.conversations.first)
        XCTAssertEqual(saved?.turns.map(\.text), ["Do fish sleep?", "They rest, but their eyes stay open.", "Why?"])
        XCTAssertEqual(saved?.preview, "Do fish sleep?")
        XCTAssertGreaterThan(saved?.duration ?? 0, 100)

        let reloaded = makeStore()
        XCTAssertEqual(reloaded.conversations.map(\.id), [id])
        XCTAssertEqual(reloaded.conversations.first?.turns.count, 3)
        XCTAssertEqual(reloaded.conversations.first?.modelTitle, "Test Voice")
    }

    func testNewestConversationComesFirst() {
        let store = makeStore()
        let older = UUID(), newer = UUID()
        store.record(
            [TalkTurn(speaker: .child, text: "older", at: Date(timeIntervalSinceNow: -3600))],
            in: older, modelTitle: "Test"
        )
        store.record([TalkTurn(speaker: .child, text: "newer")], in: newer, modelTitle: "Test")
        XCTAssertEqual(store.conversations.map(\.id), [newer, older])
    }

    func testHistoryOffWritesNothingAndIsRemembered() throws {
        let store = makeStore()
        XCTAssertTrue(store.isHistoryEnabled, "Saving is on until a parent turns it off")

        store.setHistoryEnabled(false)
        store.record([TalkTurn(speaker: .child, text: "hello")], in: UUID(), modelTitle: "Test")

        XCTAssertTrue(store.conversations.isEmpty)
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertTrue(files.isEmpty)
        XCTAssertFalse(makeStore().isHistoryEnabled)
    }

    func testConversationsExpireAfterThirtyDays() {
        let store = makeStore()
        let old = UUID(), recent = UUID()
        let longAgo = Date(timeIntervalSinceNow: -31 * 24 * 60 * 60)
        store.record(
            [TalkTurn(speaker: .child, text: "old", at: longAgo)],
            in: old, modelTitle: "Test", at: longAgo
        )
        store.record([TalkTurn(speaker: .child, text: "recent")], in: recent, modelTitle: "Test")

        store.purgeExpired()
        XCTAssertEqual(store.conversations.map(\.id), [recent])

        // Gone from disk too, not only from memory.
        XCTAssertEqual(makeStore().conversations.map(\.id), [recent])
    }

    func testDeleteOneAndDeleteAll() throws {
        let store = makeStore()
        let first = UUID(), second = UUID()
        store.record([TalkTurn(speaker: .child, text: "one")], in: first, modelTitle: "Test")
        store.record([TalkTurn(speaker: .child, text: "two")], in: second, modelTitle: "Test")

        store.delete(try XCTUnwrap(store.conversations.first { $0.id == first }))
        XCTAssertEqual(store.conversations.map(\.id), [second])
        XCTAssertEqual(makeStore().conversations.map(\.id), [second])

        store.deleteAll()
        XCTAssertTrue(store.conversations.isEmpty)
        XCTAssertTrue(makeStore().conversations.isEmpty)
    }

    func testSearchMatchesEitherSpeakerIgnoringCase() {
        let conversation = TalkConversation(
            id: UUID(),
            startedAt: .now,
            endedAt: .now,
            modelTitle: "Test",
            turns: [
                TalkTurn(speaker: .child, text: "Tell me about dinosaurs"),
                TalkTurn(speaker: .ooko, text: "Some were as tall as a house!"),
            ]
        )
        XCTAssertTrue(conversation.matches("DINOSAUR"))
        XCTAssertTrue(conversation.matches("house"))
        XCTAssertTrue(conversation.matches("  "))
        XCTAssertFalse(conversation.matches("rocket"))
    }

    func testDaysGroupNewestFirstWithASummary() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let dayOne = Date(timeIntervalSince1970: 1_800_000_000)
        let dayTwo = dayOne.addingTimeInterval(24 * 60 * 60)

        func conversation(_ start: Date, minutes: Double) -> TalkConversation {
            TalkConversation(
                id: UUID(), startedAt: start, endedAt: start.addingTimeInterval(minutes * 60),
                modelTitle: "Test", turns: [TalkTurn(speaker: .child, text: "hi", at: start)]
            )
        }

        let days = ConversationDay.group(
            [
                conversation(dayOne, minutes: 5),
                conversation(dayTwo, minutes: 2),
                conversation(dayOne.addingTimeInterval(600), minutes: 7),
            ],
            calendar: calendar
        )

        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days[0].conversations.count, 1)
        XCTAssertEqual(days[0].summary, "1 chat, 2 minutes")
        XCTAssertEqual(days[1].summary, "2 chats, 12 minutes")
        XCTAssertGreaterThan(days[1].conversations[0].startedAt, days[1].conversations[1].startedAt)
    }
}
