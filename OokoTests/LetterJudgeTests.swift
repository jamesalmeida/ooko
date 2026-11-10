import CoreText
import UIKit
import XCTest
@testable import Ooko

/// Synthetic "kid drawings" for tuning and guarding `LetterJudge`.
/// Good: the letter in thinner / handwriting fonts (tracing or from memory).
/// Bad: scribble blobs, wrong letters, single slashes, specks.
final class LetterJudgeTests: XCTestCase {
    static let padSize = CGSize(width: 640, height: 450)

    enum Ink {
        case font(UIFont, scale: CGFloat = 1, dx: CGFloat = 0, dy: CGFloat = 0)
        case letter(Character, UIFont)
        case blob(grow: CGFloat)
        /// Thick crisscrossing crayon strokes spilling past the letter (like a real scribble).
        case scribble(seed: Int)
        case slash
        case speck
    }

    static func roundedFont(_ weight: UIFont.Weight, size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        let rounded = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        let descriptor = rounded.addingAttributes([
            .featureSettings: [[UIFontDescriptor.FeatureKey.type: 35, UIFontDescriptor.FeatureKey.selector: 14]],
        ])
        return UIFont(descriptor: descriptor, size: size)
    }

    /// Draw `text` with its baseline/left edge where the guide glyph sits.
    static func drawText(_ text: String, font: UIFont, at glyph: LetterGuideLayout.Glyph, baseline: CGFloat,
                         scale: CGFloat, dx: CGFloat, dy: CGFloat, in cg: CGContext) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]))
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        cg.saveGState()
        cg.setFillColor(UIColor.red.cgColor)
        cg.textMatrix = .identity
        // Centre on the guide glyph horizontally.
        cg.translateBy(x: glyph.x + glyph.width / 2 + dx, y: baseline + dy)
        cg.scaleBy(x: scale, y: -scale)
        cg.textPosition = CGPoint(x: -width / 2, y: 0)
        CTLineDraw(line, cg)
        cg.restoreGState()
    }

    static func render(_ ink: Ink, letter: Character, mode: LetterCaseMode) -> UIImage {
        let layout = LetterGuideLayout(letter: letter, mode: mode, size: padSize)
        let texts = mode.glyphs(for: letter)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: padSize, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.red.cgColor)
            cg.setStrokeColor(UIColor.red.cgColor)
            for (glyph, text) in zip(layout.glyphs, texts) {
                let tall = text.first!.isUppercase || text.first!.isNumber || "bdfhklt".contains(text)
                let top = tall ? layout.topLineY : layout.midLineY
                let bottom = "gjpqy".contains(text) ? layout.descenderY : layout.baselineY
                let rect = CGRect(x: glyph.x, y: top, width: glyph.width, height: bottom - top)
                switch ink {
                case let .font(font, scale, dx, dy):
                    drawText(text, font: font, at: glyph, baseline: layout.baselineY, scale: scale, dx: dx, dy: dy, in: cg)
                case let .letter(other, font):
                    let otherText = text.first!.isUppercase ? String(other).uppercased() : String(other).lowercased()
                    drawText(otherText, font: font, at: glyph, baseline: layout.baselineY, scale: 1, dx: 0, dy: 0, in: cg)
                case let .blob(grow):
                    cg.fillEllipse(in: rect.insetBy(dx: -rect.width * (grow - 1) / 2, dy: -rect.height * (grow - 1) / 2))
                case let .scribble(seed):
                    var rng = SeededRandom(seed: seed &+ Int(text.unicodeScalars.first!.value))
                    let area = rect.insetBy(dx: -rect.width * 0.2, dy: -rect.height * 0.15)
                    cg.setLineWidth(layout.font.pointSize * 0.09)
                    cg.setLineCap(.round)
                    cg.setLineJoin(.round)
                    cg.move(to: CGPoint(x: area.minX + area.width * rng.next(), y: area.minY + area.height * rng.next()))
                    for _ in 0..<14 {
                        cg.addLine(to: CGPoint(x: area.minX + area.width * rng.next(), y: area.minY + area.height * rng.next()))
                    }
                    cg.strokePath()
                case .slash:
                    cg.setLineWidth(layout.font.pointSize * 0.09)
                    cg.setLineCap(.round)
                    cg.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                    cg.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                    cg.strokePath()
                case .speck:
                    cg.fillEllipse(in: CGRect(x: rect.midX, y: rect.midY, width: 18, height: 18))
                }
            }
        }
    }

    static var goodInks: [(String, (LetterGuideLayout) -> Ink)] {
        [
            ("rounded-regular", { .font(roundedFont(.regular, size: $0.font.pointSize)) }),
            ("rounded-light", { .font(roundedFont(.light, size: $0.font.pointSize)) }),
            ("rounded-medium-small-offset", { .font(roundedFont(.medium, size: $0.font.pointSize), scale: 0.75, dx: 40, dy: -20) }),
            ("chalkboard", { .font(UIFont(name: "ChalkboardSE-Regular", size: $0.font.pointSize)!) }),
            ("noteworthy", { .font(UIFont(name: "Noteworthy-Bold", size: $0.font.pointSize)!) }),
            ("system-regular", { .font(UIFont.systemFont(ofSize: $0.font.pointSize, weight: .regular)) }),
        ]
    }

    static var badInks: [(String, (LetterGuideLayout, Character) -> Ink)] {
        [
            ("blob", { _, _ in .blob(grow: 1.0) }),
            ("scribble-1", { _, _ in .scribble(seed: 1) }),
            ("scribble-2", { _, _ in .scribble(seed: 7) }),
            ("scribble-3", { _, _ in .scribble(seed: 42) }),
            ("big-blob", { _, _ in .blob(grow: 1.35) }),
            ("slash", { _, _ in .slash }),
            ("speck", { _, _ in .speck }),
            ("wrong-letter", { layout, letter in
                let set = letter.isNumber ? LetterRound.digits : LetterRound.alphabet
                let i = set.firstIndex(of: letter) ?? 0
                return .letter(set[(i + set.count / 2) % set.count], roundedFont(.regular, size: layout.font.pointSize))
            }),
        ]
    }

    func testPrintScoreTable() throws {
        var passFailures: [String] = []
        var badPasses: [String] = []
        for mode in [LetterCaseMode.upper, .lower, .numbers] {
            for letter in LetterRound.characters(for: mode) {
                let layout = LetterGuideLayout(letter: letter, mode: mode, size: Self.padSize)
                for (name, make) in Self.goodInks {
                    let score = autoreleasepool {
                        let image = Self.render(make(layout), letter: letter, mode: mode)
                        return LetterJudge.scores(inkImage: image, letter: letter, mode: mode)?.first ?? nil
                    }
                    print("SCORE,good,\(name),\(mode.text(for: letter)),\(Self.csv(score))")
                    if !(score?.passes ?? false) {
                        passFailures.append("\(mode.text(for: letter)) \(name) \(Self.describe(score))")
                    }
                }
                for (name, make) in Self.badInks {
                    let score = autoreleasepool {
                        let image = Self.render(make(layout, letter), letter: letter, mode: mode)
                        return LetterJudge.scores(inkImage: image, letter: letter, mode: mode)?.first ?? nil
                    }
                    print("SCORE,bad,\(name),\(mode.text(for: letter)),\(Self.csv(score))")
                    if score?.passes ?? false {
                        badPasses.append("\(mode.text(for: letter)) \(name) \(Self.describe(score))")
                    }
                }
            }
        }
        print("JUDGE good-but-failed (\(passFailures.count)):\n" + passFailures.joined(separator: "\n"))
        print("JUDGE bad-but-passed (\(badPasses.count)):\n" + badPasses.joined(separator: "\n"))

        // Real attempts should almost always pass, at the same bar as before Intern
        // (4f0ecbd allowed 10 misses out of 372 handwriting samples).
        XCTAssertLessThanOrEqual(passFailures.count, 10, "Too strict on good letters")
        // …and scribbles / blobs / slashes / specks never should.
        let junk = badPasses.filter { !$0.contains("wrong-letter") }
        XCTAssertTrue(junk.isEmpty, "Junk passed:\n" + junk.joined(separator: "\n"))
        // Look-alike letters (O for B, X for K) may slip through; most wrong letters must not.
        XCTAssertLessThanOrEqual(badPasses.count - junk.count, 10)
    }

    /// Ink that is the on-screen Intern guide must pass for every letter, digit, and Aa pair.
    func testInternGuideTracePasses() {
        var misses: [String] = []
        for mode in LetterCaseMode.allCases {
            for letter in LetterRound.characters(for: mode) {
                let layout = LetterGuideLayout(letter: letter, mode: mode, size: Self.padSize)
                let score = autoreleasepool {
                    let format = UIGraphicsImageRendererFormat()
                    format.scale = 1
                    let image = UIGraphicsImageRenderer(size: Self.padSize, format: format).image { ctx in
                        layout.drawGlyphs(in: ctx.cgContext, color: .red)
                    }
                    return LetterJudge.scores(inkImage: image, letter: letter, mode: mode)
                }
                let passed = score?.allSatisfy { $0?.passes ?? false } ?? false
                if !passed {
                    let described = score?.map { Self.describe($0) }.joined(separator: " | ") ?? "nil"
                    misses.append("\(mode.text(for: letter)) \(described)")
                }
            }
        }
        XCTAssertTrue(misses.isEmpty, "Guide trace failed:\n" + misses.joined(separator: "\n"))
    }

    /// Big + little: both halves must be real letters, not one letter and a scribble.
    func testBothModeScribbleHalfFails() {
        let layout = LetterGuideLayout(letter: "O", mode: .both, size: Self.padSize)
        let image = UIGraphicsImageRenderer(size: Self.padSize, format: {
            let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f
        }()).image { ctx in
            layout.drawGlyphs(in: ctx.cgContext, color: .red, only: [0])
            let o = layout.glyphs[1]
            ctx.cgContext.fillEllipse(in: CGRect(x: o.x, y: layout.midLineY, width: o.width, height: layout.baselineY - layout.midLineY))
        }
        XCTAssertEqual(LetterJudge.evaluate(inkImage: image, letter: "O", mode: .both), .needsPractice)
    }

    /// A slightly wobbly stick on the I, and an i made of a stem plus a dot.
    func testWobblyThinLettersPass() {
        XCTAssertEqual(judgeDrawn("I") { layout, glyph, cg in
            let em = layout.font.pointSize
            let x = glyph.x + glyph.width / 2
            var points: [CGPoint] = []
            for step in 0...12 {
                let t = CGFloat(step) / 12
                points.append(CGPoint(
                    x: x + CGFloat(sin(Double(t) * 7)) * em * 0.035,
                    y: layout.topLineY + t * (layout.baselineY - layout.topLineY)
                ))
            }
            cg.setLineWidth(em * 0.12)
            cg.setLineCap(.round)
            cg.setStrokeColor(UIColor.red.cgColor)
            cg.addLines(between: points)
            cg.strokePath()
        }, .lookingGood)
        XCTAssertEqual(judgeDrawn("i") { layout, glyph, cg in
            let em = layout.font.pointSize
            let x = glyph.x + glyph.width / 2
            cg.setFillColor(UIColor.red.cgColor)
            cg.setStrokeColor(UIColor.red.cgColor)
            cg.setLineWidth(em * 0.12)
            cg.setLineCap(.round)
            cg.move(to: CGPoint(x: x, y: layout.midLineY))
            cg.addLine(to: CGPoint(x: x, y: layout.baselineY))
            cg.strokePath()
            let dot = em * 0.16
            cg.fillEllipse(in: CGRect(x: x - dot / 2, y: layout.topLineY, width: dot, height: dot))
        }, .lookingGood)
    }

    /// Schoolbook extras and the other common form of a, g, y, and 4.
    func testAcceptedLetterVariantsPass() {
        let cases: [(Character, LetterVariants.Form)] = [
            ("I", .marks(.serifs)),
            ("J", .marks(.topBar)),
            ("1", .marks(.oneWithBase)),
            ("7", .marks(.midBar)),
            ("z", .marks(.midBar)),
            ("Z", .marks(.midBar)),
            ("t", .marks(.hook)),
            ("q", .marks(.flick)),
            ("a", .doubleStoryA),
            ("g", .singleStoryG),
            ("y", .curvedY),
            ("Y", .straightY),
            ("4", .alternateFour),
        ]
        for (letter, form) in cases {
            let mode: LetterCaseMode = letter.isNumber ? .numbers : (letter.isUppercase ? .upper : .lower)
            let image = renderForm(letter, mode: mode, form: form)
            XCTAssertEqual(
                LetterJudge.evaluate(inkImage: image, letter: letter, mode: mode),
                .lookingGood,
                "\(letter) \(form)"
            )
        }
    }

    @discardableResult
    private func judgeDrawn(
        _ letter: Character,
        _ draw: (LetterGuideLayout, LetterGuideLayout.Glyph, CGContext) -> Void
    ) -> LetterJudge.Result {
        let mode: LetterCaseMode = letter.isNumber ? .numbers : (letter.isUppercase ? .upper : .lower)
        let layout = LetterGuideLayout(letter: letter, mode: mode, size: Self.padSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: Self.padSize, format: format).image { ctx in
            draw(layout, layout.glyphs[0], ctx.cgContext)
        }
        return LetterJudge.evaluate(inkImage: image, letter: letter, mode: mode)
    }

    private func renderForm(_ letter: Character, mode: LetterCaseMode, form: LetterVariants.Form) -> UIImage {
        let layout = LetterGuideLayout(letter: letter, mode: mode, size: Self.padSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: Self.padSize, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.red.cgColor)
            cg.setStrokeColor(UIColor.red.cgColor)
            LetterVariants.draw(form, glyph: 0, layout: layout, in: cg)
        }
    }

    static func csv(_ s: LetterJudge.Score?) -> String {
        guard let s else { return "nil,nil,nil,nil,nil" }
        return String(
            format: "%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%d",
            s.precision, s.recall, s.fill, s.aspect, s.size, s.counterFill, s.counterCount
        )
    }

    static func describe(_ s: LetterJudge.Score?) -> String {
        guard let s else { return "nil" }
        return String(format: "p=%.2f r=%.2f fill=%.2f asp=%.2f size=%.2f", s.precision, s.recall, s.fill, s.aspect, s.size)
    }
}

/// Tiny deterministic RNG so synthetic scribbles are stable across runs.
struct SeededRandom {
    private var state: UInt64
    init(seed: Int) { state = UInt64(truncatingIfNeeded: seed) &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> CGFloat {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return CGFloat(state % 10_000) / 10_000
    }
}
