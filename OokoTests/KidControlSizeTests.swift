import SwiftUI
import XCTest
@testable import Ooko

/// Kid buttons must be big on big screens and still meet the minimum on the
/// smallest phone. Where they go is `PadChromeLayoutTests`.
final class KidControlSizeTests: XCTestCase {
    // Screen sizes in points, portrait.
    private static let zoomedSmallPhone = CGSize(width: 320, height: 568)
    private static let smallPhone = CGSize(width: 375, height: 667)
    private static let phone = CGSize(width: 402, height: 874)
    private static let bigPhone = CGSize(width: 440, height: 956)
    private static let duoCover = CGSize(width: 466, height: 678)
    private static let duoInner = CGSize(width: 951, height: 669)
    private static let padMini = CGSize(width: 744, height: 1133)
    private static let padBig = CGSize(width: 1032, height: 1376)

    private static let allScreens = [
        zoomedSmallPhone, smallPhone, phone, bigPhone, duoCover, duoInner, padMini, padBig,
    ]

    // MARK: - Shared sizes

    func testEveryScreenMeetsTheKidMinimum() {
        for screen in Self.allScreens {
            let kid = KidControlSize(container: screen)
            XCTAssertGreaterThanOrEqual(kid.standard, OokoTheme.minTarget, "\(screen)")
            XCTAssertGreaterThanOrEqual(kid.back, OokoTheme.backButtonSize, "\(screen)")
            XCTAssertGreaterThan(kid.primary, kid.standard, "\(screen)")
        }
    }

    func testBigScreensGetBiggerButtons() {
        let small = KidControlSize(container: Self.smallPhone)
        let phone = KidControlSize(container: Self.phone)
        let duo = KidControlSize(container: Self.duoInner)
        let pad = KidControlSize(container: Self.padMini)

        XCTAssertLessThanOrEqual(small.primary, phone.primary)
        XCTAssertGreaterThan(duo.primary, phone.primary)
        XCTAssertGreaterThan(duo.standard, phone.standard)
        XCTAssertGreaterThanOrEqual(pad.primary, duo.primary)
        // Check on the Duo's inner display used to be 54pt.
        XCTAssertGreaterThanOrEqual(duo.primary, 100)
    }

    func testSizeIsTheSameInEitherOrientation() {
        let portrait = KidControlSize(container: Self.phone)
        let landscape = KidControlSize(container: CGSize(width: Self.phone.height, height: Self.phone.width))
        XCTAssertEqual(portrait, landscape)
    }
}
