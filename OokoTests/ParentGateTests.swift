import XCTest
@testable import Ooko

@MainActor
final class ParentGateTests: XCTestCase {
    func testChallengeAcceptsOnlyItsOwnDigitsInOrder() {
        let challenge = ParentGateChallenge(digits: [7, 3, 9])
        XCTAssertEqual(challenge.words, "seven, three, nine")
        XCTAssertTrue(challenge.accepts([7, 3, 9]))
        XCTAssertFalse(challenge.accepts([9, 3, 7]))
        XCTAssertFalse(challenge.accepts([7, 3]))
        XCTAssertFalse(challenge.accepts([]))
    }

    func testRandomChallengesUseThreeDifferentDigits() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let challenge = ParentGateChallenge.random(using: &generator)
            XCTAssertEqual(challenge.digits.count, ParentGateChallenge.length)
            XCTAssertEqual(Set(challenge.digits).count, ParentGateChallenge.length)
            XCTAssertTrue(challenge.digits.allSatisfy { (0...9).contains($0) })
        }
    }

    func testGateStartsLockedAndLocksAgain() {
        let gate = ParentGate()
        XCTAssertFalse(gate.isUnlocked)
        gate.unlock()
        XCTAssertTrue(gate.isUnlocked)
        gate.lock()
        XCTAssertFalse(gate.isUnlocked)
    }

    func testShortTripAwayKeepsTheGateOpen() {
        let gate = ParentGate()
        gate.unlock()
        let left = Date(timeIntervalSince1970: 1_000)
        gate.appDidEnterBackground(at: left)
        gate.appDidBecomeActive(at: left.addingTimeInterval(20))
        XCTAssertTrue(gate.isUnlocked, "Allowing the microphone in system Settings shouldn't lock a parent out")
    }

    func testLongTripAwayLocksTheGate() {
        let gate = ParentGate()
        gate.unlock()
        let left = Date(timeIntervalSince1970: 1_000)
        gate.appDidEnterBackground(at: left)
        gate.appDidBecomeActive(at: left.addingTimeInterval(ParentGate.backgroundGrace + 1))
        XCTAssertFalse(gate.isUnlocked)
    }

    func testBecomingActiveWithoutABackgroundTripChangesNothing() {
        let gate = ParentGate()
        gate.unlock()
        gate.appDidBecomeActive(at: .distantFuture)
        XCTAssertTrue(gate.isUnlocked)
    }
}
