import SwiftUI
import XCTest
@testable import Ooko

/// Draw and Letters share one layout. On every screen and in every orientation
/// the paper, the controls and the PencilKit tray must each have their own
/// space, and the controls must be in the same places in both apps.
final class PadChromeLayoutTests: XCTestCase {
    private struct Screen {
        let name: String
        /// Whole screen, in points.
        let size: CGSize
        let safeArea: EdgeInsets
        let trayInset: CGFloat
        let trayWidth: CGFloat
        let isRegular: Bool

        /// The view Draw and Letters lay out in: the screen inside its safe area.
        var viewSize: CGSize {
            CGSize(
                width: size.width - safeArea.leading - safeArea.trailing,
                height: size.height - safeArea.top - safeArea.bottom
            )
        }

        /// The tray, in the view's coordinates: centered on the screen.
        var tray: CGRect {
            let top = viewSize.height - trayInset
            return CGRect(
                x: size.width / 2 - trayWidth / 2 - safeArea.leading,
                y: top,
                width: trayWidth,
                height: trayInset + safeArea.bottom
            )
        }

        /// The screen, in the view's coordinates.
        var bounds: CGRect {
            CGRect(x: -safeArea.leading, y: -safeArea.top, width: size.width, height: size.height)
        }
    }

    private static func insets(top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0) -> EdgeInsets {
        EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing)
    }

    // Tray sizes are the measured ones: about 390pt wide on a phone, 610pt on
    // the Duo's inner display, up to 740pt on iPad.
    private static let screens: [Screen] = [
        Screen(name: "zoomed small phone", size: CGSize(width: 320, height: 568),
               safeArea: insets(top: 20), trayInset: 86, trayWidth: 300, isRegular: false),
        Screen(name: "small phone", size: CGSize(width: 375, height: 667),
               safeArea: insets(top: 20), trayInset: 86, trayWidth: 355, isRegular: false),
        Screen(name: "phone", size: CGSize(width: 402, height: 874),
               safeArea: insets(top: 62, bottom: 34), trayInset: 86, trayWidth: 362, isRegular: false),
        Screen(name: "phone landscape", size: CGSize(width: 874, height: 402),
               safeArea: insets(leading: 62, bottom: 21, trailing: 62), trayInset: 102, trayWidth: 390, isRegular: false),
        Screen(name: "small phone landscape", size: CGSize(width: 667, height: 375),
               safeArea: insets(), trayInset: 102, trayWidth: 390, isRegular: false),
        Screen(name: "big phone", size: CGSize(width: 440, height: 956),
               safeArea: insets(top: 62, bottom: 34), trayInset: 86, trayWidth: 400, isRegular: false),
        Screen(name: "Duo cover", size: CGSize(width: 466, height: 678),
               safeArea: insets(bottom: 34, trailing: 95), trayInset: 86, trayWidth: 390, isRegular: false),
        Screen(name: "Duo open flat", size: CGSize(width: 951, height: 669),
               safeArea: insets(bottom: 34, trailing: 84), trayInset: 86, trayWidth: 610, isRegular: true),
        Screen(name: "iPad mini", size: CGSize(width: 744, height: 1133),
               safeArea: insets(top: 24, bottom: 20), trayInset: 128, trayWidth: 700, isRegular: true),
        Screen(name: "iPad mini landscape", size: CGSize(width: 1133, height: 744),
               safeArea: insets(top: 24, bottom: 20), trayInset: 128, trayWidth: 650, isRegular: true),
        Screen(name: "iPad 11", size: CGSize(width: 820, height: 1180),
               safeArea: insets(top: 24, bottom: 20), trayInset: 128, trayWidth: 740, isRegular: true),
        Screen(name: "iPad 11 landscape", size: CGSize(width: 1180, height: 820),
               safeArea: insets(top: 24, bottom: 20), trayInset: 128, trayWidth: 650, isRegular: true),
        Screen(name: "iPad 13", size: CGSize(width: 1032, height: 1376),
               safeArea: insets(top: 24, bottom: 20), trayInset: 128, trayWidth: 760, isRegular: true),
        Screen(name: "iPad 13 landscape", size: CGSize(width: 1376, height: 1032),
               safeArea: insets(top: 24, bottom: 20), trayInset: 128, trayWidth: 760, isRegular: true),
        Screen(name: "iPad 13 landscape, More Space", size: CGSize(width: 1590, height: 1192),
               safeArea: insets(top: 24, bottom: 20), trayInset: 128, trayWidth: 760, isRegular: true),
    ]

    private func layout(_ screen: Screen, _ chooser: PadChromeLayout.Chooser) -> PadChromeLayout {
        PadChromeLayout(
            size: screen.viewSize,
            safeArea: screen.safeArea,
            trayInset: screen.trayInset,
            // The app only knows a rough widest width for the device.
            trayWidth: screen.isRegular ? (screen.trayWidth > 640 ? 760 : 630) : 400,
            controls: KidControlSize(container: screen.viewSize),
            isRegular: screen.isRegular,
            isLaptop: false,
            chooser: chooser
        )
    }

    /// A round button's frame, with the plastic lip under it.
    private func frame(_ center: CGPoint, _ diameter: CGFloat) -> CGRect {
        CGRect(
            x: center.x - diameter / 2, y: center.y - diameter / 2,
            width: diameter, height: diameter + OokoTheme.toyDepth
        )
    }

    private func forEachLayout(_ body: (Screen, PadChromeLayout, String) -> Void) {
        for screen in Self.screens {
            for chooser in [PadChromeLayout.Chooser.button, .pill] {
                body(screen, layout(screen, chooser), "\(screen.name), \(chooser)")
            }
        }
    }

    // MARK: - Everything has its own space

    func testTheLineOfControlsTurnsWithTheScreen() {
        forEachLayout { screen, layout, name in
            let expected: PadChromeLayout.Arrangement = screen.viewSize.width > screen.viewSize.height ? .rail : .row
            XCTAssertEqual(layout.arrangement, expected, name)
        }
    }

    func testNothingSitsUnderTheTray() {
        forEachLayout { screen, layout, name in
            let tray = screen.tray
            XCTAssertFalse(layout.paper.intersects(tray), "Paper under the tray: \(name)")
            XCTAssertFalse(frame(layout.checkCenter, layout.checkSize).intersects(tray), "Check under the tray: \(name)")
            XCTAssertFalse(frame(layout.eraserCenter, layout.buttonSize).intersects(tray), "Eraser under the tray: \(name)")
            XCTAssertFalse(layout.chooserSlot.intersects(tray), "Chooser under the tray: \(name)")
        }
    }

    func testControlsStayOnTheScreenAndOffThePaper() {
        forEachLayout { screen, layout, name in
            let check = frame(layout.checkCenter, layout.checkSize)
            let eraser = frame(layout.eraserCenter, layout.buttonSize)
            // The paper, with the sheets that peek out under it.
            let stack = layout.paper.insetBy(dx: 0, dy: 0)
                .union(layout.paper.offsetBy(dx: PadChromeLayout.stackPeek, dy: PadChromeLayout.stackPeek))

            for (what, rect) in [("Check", check), ("Eraser", eraser), ("Chooser", layout.chooserSlot)] {
                XCTAssertTrue(screen.bounds.contains(rect), "\(what) off the screen: \(name)")
                XCTAssertFalse(rect.intersects(stack), "\(what) on the paper: \(name)")
                // Inside the safe area top and bottom (home indicator, status bar).
                XCTAssertGreaterThanOrEqual(rect.minY, 0, "\(what): \(name)")
                XCTAssertLessThanOrEqual(rect.maxY, screen.viewSize.height, "\(what): \(name)")
            }
            XCTAssertFalse(check.intersects(eraser), "Eraser on Check: \(name)")
            XCTAssertFalse(layout.chooserSlot.intersects(eraser), "Chooser on Eraser: \(name)")
            XCTAssertFalse(layout.chooserSlot.intersects(check), "Chooser on Check: \(name)")
            // Back sits on the paper's top-left corner.
            XCTAssertTrue(layout.paper.contains(frame(layout.backCenter, layout.backSize)), "Back: \(name)")
        }
    }

    /// On a phone in landscape the camera housing may be on either side.
    func testPhoneLandscapeKeepsControlsInsideTheSideSafeArea() {
        let screen = Self.screens.first { $0.name == "phone landscape" }!
        let layout = layout(screen, .pill)
        XCTAssertLessThanOrEqual(frame(layout.checkCenter, layout.checkSize).maxX, screen.viewSize.width)
        XCTAssertLessThanOrEqual(layout.chooserSlot.maxX, screen.viewSize.width)
    }

    func testThePaperKeepsAUsefulSize() {
        forEachLayout { screen, layout, name in
            XCTAssertGreaterThanOrEqual(layout.paper.width, 240, name)
            XCTAssertGreaterThanOrEqual(layout.paper.height, 220, name)
            // The paper gets most of the screen.
            let share = layout.paper.width * layout.paper.height / (screen.viewSize.width * screen.viewSize.height)
            XCTAssertGreaterThanOrEqual(share, 0.42, "Paper is only \(Int(share * 100))% of the screen: \(name)")
        }
    }

    // MARK: - Sizes

    func testButtonsMeetTheKidMinimumAndCheckIsTheBiggest() {
        forEachLayout { _, layout, name in
            XCTAssertGreaterThanOrEqual(layout.buttonSize, OokoTheme.minTarget, name)
            XCTAssertGreaterThanOrEqual(layout.backSize, OokoTheme.backButtonSize, name)
            XCTAssertGreaterThan(layout.checkSize, layout.buttonSize, name)
        }
    }

    func testTheLetterPillHasRoom() {
        for screen in Self.screens {
            let layout = layout(screen, .pill)
            XCTAssertGreaterThanOrEqual(layout.chooserSlot.width, 118, screen.name)
            XCTAssertGreaterThanOrEqual(layout.chooserSlot.height, OokoTheme.minTarget, screen.name)
        }
    }

    // MARK: - Familiar places

    /// Check is in the bottom-right corner with Eraser right next to it, and
    /// the chooser is at the other end of the same line.
    func testControlsKeepTheirPlaces() {
        forEachLayout { _, layout, name in
            let check = frame(layout.checkCenter, layout.checkSize)
            let eraser = frame(layout.eraserCenter, layout.buttonSize)
            XCTAssertGreaterThan(check.midX, layout.paper.midX, "Check is on the right: \(name)")
            XCTAssertGreaterThan(check.midY, layout.paper.midY, "Check is at the bottom: \(name)")
            switch layout.arrangement {
            case .row:
                XCTAssertEqual(eraser.midY, check.midY, accuracy: 0.5, name)
                XCTAssertLessThan(eraser.maxX, check.minX, name)
                XCTAssertLessThanOrEqual(check.minX - eraser.maxX, 20, "Eraser is next to Check: \(name)")
                XCTAssertLessThan(layout.chooserSlot.minX, eraser.minX, name)
                XCTAssertEqual(layout.chooserSlot.minX, layout.paper.minX, accuracy: 0.5, name)
            case .rail:
                XCTAssertEqual(eraser.midX, check.midX, accuracy: 0.5, name)
                XCTAssertLessThan(eraser.maxY, check.minY, name)
                XCTAssertLessThanOrEqual(check.minY - eraser.maxY, 20, "Eraser is next to Check: \(name)")
                XCTAssertLessThan(layout.chooserSlot.maxY, eraser.minY, name)
                XCTAssertEqual(layout.chooserSlot.minY, layout.paper.minY, accuracy: 0.5, name)
            case .deck:
                XCTFail("Not a laptop: \(name)")
            }
        }
    }

    /// The whole point: Back, Eraser, Check and the paper are in exactly the
    /// same places in Draw and in Letters.
    func testDrawAndLettersMatch() {
        for screen in Self.screens {
            let draw = layout(screen, .button)
            let letters = layout(screen, .pill)
            XCTAssertEqual(draw.paper, letters.paper, screen.name)
            XCTAssertEqual(draw.backCenter, letters.backCenter, screen.name)
            XCTAssertEqual(draw.eraserCenter, letters.eraserCenter, screen.name)
            XCTAssertEqual(draw.checkCenter, letters.checkCenter, screen.name)
            XCTAssertEqual(draw.checkSize, letters.checkSize, screen.name)
            XCTAssertEqual(draw.buttonSize, letters.buttonSize, screen.name)
            XCTAssertEqual(draw.chooserSlot, letters.chooserSlot, screen.name)
        }
    }

    // MARK: - Laptop posture

    private func deck(height: CGFloat = 951, chooser: PadChromeLayout.Chooser) -> PadChromeLayout {
        let size = CGSize(width: 669, height: height)
        return PadChromeLayout(
            size: size,
            safeArea: Self.insets(bottom: 34),
            trayInset: 86,
            trayWidth: 630,
            controls: KidControlSize(container: size),
            isRegular: true,
            isLaptop: true,
            chooser: chooser
        )
    }

    /// Half-folded Duo: the paper stands on the top half, and nothing on the
    /// bottom half may reach under the tray or over the hinge (Check used to
    /// slide under the tray).
    func testLaptopDeckStaysBetweenTheHingeAndTheTray() {
        for chooser in [PadChromeLayout.Chooser.button, .pill] {
            let layout = deck(chooser: chooser)
            let trayTop: CGFloat = 951 - 34 - 86
            let hinge: CGFloat = 951 / 2
            XCTAssertEqual(layout.arrangement, .deck)
            XCTAssertLessThanOrEqual(layout.paper.maxY, hinge)

            let back = frame(layout.backCenter, layout.backSize)
            let eraser = frame(layout.eraserCenter, layout.buttonSize)
            let check = frame(layout.checkCenter, layout.checkSize)
            for (what, rect) in [("Back", back), ("Eraser", eraser), ("Check", check), ("Chooser", layout.chooserSlot)] {
                XCTAssertLessThanOrEqual(rect.maxY, trayTop, "\(what) under the tray")
                XCTAssertGreaterThanOrEqual(rect.minY, hinge, "\(what) over the hinge")
                XCTAssertGreaterThanOrEqual(rect.minX, 0, what)
                XCTAssertLessThanOrEqual(rect.maxX, 669, what)
            }
            XCTAssertFalse(eraser.intersects(check), "Eraser on Check")
            XCTAssertFalse(layout.chooserSlot.intersects(eraser), "Chooser on Eraser")
            XCTAssertFalse(layout.chooserSlot.intersects(back), "Chooser on Back")
            XCTAssertGreaterThanOrEqual(layout.checkSize, 1.5 * layout.buttonSize, "Check stays the big one")
        }
        // Same places in both apps here too.
        XCTAssertEqual(deck(chooser: .button).checkCenter, deck(chooser: .pill).checkCenter)
        XCTAssertEqual(deck(chooser: .button).eraserCenter, deck(chooser: .pill).eraserCenter)
        XCTAssertEqual(deck(chooser: .button).backCenter, deck(chooser: .pill).backCenter)
    }

    /// A shorter deck shrinks Check instead of clipping it.
    func testLaptopDeckShrinksCheckOnAShortDeck() {
        let layout = deck(height: 760, chooser: .pill)
        let trayTop: CGFloat = 760 - 34 - 86
        XCTAssertLessThan(layout.checkSize, PadChromeLayout.largestDeckCheck)
        XCTAssertLessThanOrEqual(frame(layout.checkCenter, layout.checkSize).maxY, trayTop)
        XCTAssertGreaterThanOrEqual(frame(layout.eraserCenter, layout.buttonSize).minY, 760 / 2)
    }

    // MARK: - Letters: Back and the guide

    /// Back sits on the letter pad. Bigger than its phone size, it must not
    /// cover any guide letter.
    func testLettersBackStaysOffTheGuide() {
        for screen in Self.screens {
            let base = layout(screen, .pill)
            for mode in LetterCaseMode.allCases {
                let guide = LetterGuideLayout(letter: "A", mode: mode, size: base.paper.size)
                let clear = guide.clearTopLeadingSide(inset: PadChromeLayout.cornerInset).rounded(.down)
                let back = max(OokoTheme.backButtonSize, min(base.backSize, clear))
                guard back > OokoTheme.backButtonSize else { continue }
                let button = CGRect(
                    x: PadChromeLayout.cornerInset, y: PadChromeLayout.cornerInset,
                    width: back, height: back
                )
                for letter in LetterRound.characters(for: mode) {
                    let layout = LetterGuideLayout(letter: letter, mode: mode, size: base.paper.size)
                    for glyph in layout.glyphs {
                        var id = GuideDrawing.drawnGlyph(glyph.text, font: layout.font)
                        var ink = CGRect.zero
                        CTFontGetBoundingRectsForGlyphs(layout.font as CTFont, .default, &id, &ink, 1)
                        let box = CGRect(
                            x: glyph.x + ink.minX, y: layout.baselineY - ink.maxY,
                            width: ink.width, height: ink.height
                        )
                        XCTAssertFalse(button.intersects(box), "Back covers \(letter) (\(mode)) on \(screen.name)")
                    }
                }
            }
        }
    }
}
