import UIKit
import XCTest
@testable import Ooko

final class KidBirthdayTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 15))!
    }

    private func kid(born: String?, age: Int = 3) -> KidProfile {
        KidProfile(name: "Ruby", age: age, birthday: born)
    }

    func testAgeComesFromTheBirthday() {
        let ruby = kid(born: "2023-02-20")
        let today = day(2026, 11, 15)
        let exact = ruby.exactAge(on: today, calendar: calendar)
        XCTAssertEqual(exact?.years, 3)
        XCTAssertEqual(exact?.months, 8)
        XCTAssertEqual(ruby.nearestAge(on: today, calendar: calendar), 4, "3 years 8 months is closer to 4")
        XCTAssertEqual(ruby.ageDescription(on: today, calendar: calendar), "3 years, 8 months")

        let justThree = kid(born: "2023-09-01")
        XCTAssertEqual(justThree.nearestAge(on: today, calendar: calendar), 3)
    }

    func testWithoutABirthdayTheChosenAgeIsUsed() {
        let leo = kid(born: nil, age: 7)
        XCTAssertNil(leo.exactAge(on: day(2026, 11, 15), calendar: calendar))
        XCTAssertEqual(leo.resolvedAge, 7)
        XCTAssertEqual(
            leo.talkLines(on: day(2026, 11, 15), calendar: calendar),
            KidProfile.makeProfileLines(name: "Ruby", age: 7)
        )
    }

    func testBirthdayStringRoundTrips() {
        let date = day(2023, 2, 20)
        let text = KidProfile.birthdayString(from: date, calendar: calendar)
        XCTAssertEqual(text, "2023-02-20")
        let back = kid(born: text).birthdayDate(calendar: calendar)
        XCTAssertEqual(back.map { calendar.component(.day, from: $0) }, 20)
        XCTAssertNil(kid(born: "nonsense").birthdayDate(calendar: calendar))
    }

    func testDaysToAndFromTheBirthday() {
        let ruby = kid(born: "2023-02-20")
        XCTAssertEqual(ruby.daysUntilBirthday(on: day(2027, 2, 20), calendar: calendar), 0)
        XCTAssertEqual(ruby.daysSinceBirthday(on: day(2027, 2, 20), calendar: calendar), 0)
        XCTAssertEqual(ruby.daysUntilBirthday(on: day(2027, 2, 19), calendar: calendar), 1)
        XCTAssertEqual(ruby.daysUntilBirthday(on: day(2027, 2, 10), calendar: calendar), 10)
        XCTAssertEqual(ruby.daysSinceBirthday(on: day(2027, 2, 22), calendar: calendar), 2)

        // Born on 29 February: the 28th in other years.
        let leap = kid(born: "2024-02-29")
        XCTAssertEqual(leap.daysUntilBirthday(on: day(2027, 2, 28), calendar: calendar), 0)
        XCTAssertEqual(leap.exactAge(on: day(2027, 2, 28), calendar: calendar)?.years, 3)
    }

    func testOokoIsToldTheAgeAndWhenTheBirthdayIsNearButNeverTheDate() {
        let ruby = kid(born: "2023-02-20")

        let ordinary = ruby.talkLines(on: day(2026, 11, 15), calendar: calendar)
        XCTAssertTrue(ordinary.contains("The child's name is Ruby."))
        XCTAssertTrue(ordinary.contains("They are 3 years and 8 months old (closer to 4 than 3)."))
        XCTAssertTrue(ordinary.contains(KidProfile.ageGuidance(for: 4)))
        XCTAssertFalse(ordinary.contains("birthday"))

        let soon = ruby.talkLines(on: day(2027, 2, 15), calendar: calendar)
        XCTAssertTrue(soon.contains("Their birthday is in 5 days: they will turn 4."))

        let tomorrow = ruby.talkLines(on: day(2027, 2, 19), calendar: calendar)
        XCTAssertTrue(tomorrow.contains("Their birthday is tomorrow"))

        let today = ruby.talkLines(on: day(2027, 2, 20), calendar: calendar)
        XCTAssertTrue(today.contains("They are 4 years old."))
        XCTAssertTrue(today.contains("Today is their birthday: they turned 4 today."))

        let after = ruby.talkLines(on: day(2027, 2, 21), calendar: calendar)
        XCTAssertTrue(after.contains("Their birthday was yesterday: they just turned 4."))

        for lines in [ordinary, soon, tomorrow, today, after] {
            XCTAssertFalse(lines.contains("2023"), "The birth date is never sent")
            XCTAssertFalse(lines.contains("February"))
        }
    }

    func testSafetyRulesStillComeLastWithABirthday() {
        let instructions = TalkPromptSettings.makeTalkInstructions(
            for: kid(born: "2023-02-20"),
            today: day(2027, 2, 20)
        )
        XCTAssertTrue(instructions.contains("Today is their birthday"))
        XCTAssertTrue(instructions.hasSuffix(TalkPromptSettings.safetyRules))
    }

    // MARK: - Cropping a profile picture

    /// Left half red, right half blue, twice as wide as tall.
    private func twoTone() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 200, y: 0, width: 200, height: 200))
        }
    }

    private func color(at point: CGPoint, in image: UIImage) -> (red: CGFloat, blue: CGFloat) {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.translateBy(x: -point.x, y: point.y - image.size.height + 1)
        context.draw(image.cgImage!, in: CGRect(origin: .zero, size: image.size))
        return (CGFloat(pixel[0]) / 255, CGFloat(pixel[2]) / 255)
    }

    func testCropKeepsThePictureOverTheCircle() {
        let size = CGSize(width: 400, height: 200)
        XCTAssertEqual(AvatarCrop.baseSize(for: size, side: 300), CGSize(width: 600, height: 300))
        // Unzoomed: 150 points of room each way sideways, none up and down.
        let dragged = AvatarCrop.clamped(CGSize(width: 900, height: 80), zoom: 1, imageSize: size, side: 300)
        XCTAssertEqual(dragged, CGSize(width: 150, height: 0))
        let zoomed = AvatarCrop.clamped(CGSize(width: -900, height: -900), zoom: 2, imageSize: size, side: 300)
        XCTAssertEqual(zoomed, CGSize(width: -450, height: -150))
    }

    func testCropCutsOutWhatIsInsideTheCircle() {
        let image = twoTone()
        let middle = CGPoint(x: 240, y: 240)

        // Dragged all the way right: the left (red) half fills the square.
        let left = AvatarCrop.render(image, zoom: 1, offset: CGSize(width: 150, height: 0), side: 300)
        XCTAssertEqual(left.size, CGSize(width: ProfileStore.pictureSide, height: ProfileStore.pictureSide))
        XCTAssertGreaterThan(color(at: middle, in: left).red, 0.9)
        XCTAssertLessThan(color(at: middle, in: left).blue, 0.1)

        // Dragged all the way left: the right (blue) half.
        let right = AvatarCrop.render(image, zoom: 1, offset: CGSize(width: -150, height: 0), side: 300)
        XCTAssertGreaterThan(color(at: middle, in: right).blue, 0.9)

        // Centered: red on the left of the square, blue on the right.
        let centered = AvatarCrop.render(image, zoom: 1, offset: .zero, side: 300)
        XCTAssertGreaterThan(color(at: CGPoint(x: 60, y: 240), in: centered).red, 0.9)
        XCTAssertGreaterThan(color(at: CGPoint(x: 420, y: 240), in: centered).blue, 0.9)
    }
}
