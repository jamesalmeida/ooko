import CoreText
import UIKit

/// Guide-letter font shared by the pad, the picker, and `LetterJudge`.
/// Sized to the pad — not Dynamic Type.
///
/// The on-screen guide is Intern Bold. `LetterJudge` compares ink to a regular-weight
/// copy of the same outlines: Bold’s thick strokes close the counters (a scribble in
/// the letter’s box can look like a V), and Regular keeps those counters open.
enum LetterGuideFont {
    static func uiFont(size: CGFloat) -> UIFont {
        OokoTypography.uiFont(size: size, weight: .bold, singleStoryA: true)
    }

    /// Same optical size and single-story “a”, lighter strokes for scoring only.
    static func referenceFont(matching guide: UIFont) -> UIFont {
        OokoTypography.uiFont(
            size: guide.pointSize,
            weight: .regular,
            opticalSize: OokoTypography.opticalSize(for: guide.pointSize),
            singleStoryA: true
        )
    }
}

/// Draws Intern the way the letter guide does, including the schoolbook “a”.
///
/// `CTFontGetGlyphsForCharacters` ignores OpenType `cv11`, and UIFont feature-key
/// dictionaries were not changing the shaped glyph on iOS 27. The single-story
/// outline is glyph `a.1` in the font; drawing uses that glyph by name.
enum GuideDrawing {
    static func singleStoryAGlyph(in font: UIFont) -> CGGlyph {
        CTFontGetGlyphWithName(font as CTFont, "a.1" as CFString)
    }

    /// Glyph that `draw` will paint for a one-character string.
    static func drawnGlyph(_ text: String, font: UIFont) -> CGGlyph {
        let shaped = glyphs(for: text, font: font)
        return shaped.glyphs.first ?? 0
    }

    static func draw(_ text: String, font: UIFont, in context: CGContext) {
        let shaped = glyphs(for: text, font: font)
        guard !shaped.glyphs.isEmpty else { return }
        shaped.glyphs.withUnsafeBufferPointer { glyphBuffer in
            shaped.positions.withUnsafeBufferPointer { positionBuffer in
                guard let glyphs = glyphBuffer.baseAddress, let positions = positionBuffer.baseAddress else { return }
                CTFontDrawGlyphs(font as CTFont, glyphs, positions, shaped.glyphs.count, context)
            }
        }
    }

    private static func glyphs(for text: String, font: UIFont) -> (glyphs: [CGGlyph], positions: [CGPoint]) {
        let ctFont = font as CTFont
        let altA = singleStoryAGlyph(in: font)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let runs = CTLineGetGlyphRuns(line) as NSArray
        let characters = Array(text.utf16)
        var glyphs: [CGGlyph] = []
        var positions: [CGPoint] = []
        var shift: CGFloat = 0

        for index in 0..<runs.count {
            let run = runs[index] as! CTRun
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            var runGlyphs = [CGGlyph](repeating: 0, count: count)
            var runPositions = [CGPoint](repeating: .zero, count: count)
            var stringIndices = [CFIndex](repeating: 0, count: count)
            let range = CFRange(location: 0, length: 0)
            CTRunGetGlyphs(run, range, &runGlyphs)
            CTRunGetPositions(run, range, &runPositions)
            CTRunGetStringIndices(run, range, &stringIndices)

            for glyphIndex in 0..<count {
                var glyph = runGlyphs[glyphIndex]
                let stringIndex = stringIndices[glyphIndex]
                if altA != 0, stringIndex >= 0, stringIndex < characters.count, characters[stringIndex] == 97 {
                    var oldAdvance = CGSize.zero
                    var newAdvance = CGSize.zero
                    var previous = glyph
                    var replacement = altA
                    CTFontGetAdvancesForGlyphs(ctFont, .horizontal, &previous, &oldAdvance, 1)
                    CTFontGetAdvancesForGlyphs(ctFont, .horizontal, &replacement, &newAdvance, 1)
                    glyph = altA
                    let delta = newAdvance.width - oldAdvance.width
                    positions.append(CGPoint(x: runPositions[glyphIndex].x + shift, y: runPositions[glyphIndex].y))
                    shift += delta
                } else {
                    positions.append(CGPoint(x: runPositions[glyphIndex].x + shift, y: runPositions[glyphIndex].y))
                }
                glyphs.append(glyph)
            }
        }
        return (glyphs, positions)
    }

    static func typographicWidth(_ text: String, font: UIFont) -> CGFloat {
        let shaped = glyphs(for: text, font: font)
        guard let last = shaped.glyphs.indices.last else { return 0 }
        var glyph = shaped.glyphs[last]
        var advance = CGSize.zero
        CTFontGetAdvancesForGlyphs(font as CTFont, .horizontal, &glyph, &advance, 1)
        return shaped.positions[last].x + advance.width
    }
}

/// Where guide letters and handwriting lines sit on a pad of a given size.
/// The on-screen guide and `LetterJudge` share these positions. Judging paints a
/// regular-weight copy into them so the counters stay open. Everything scales
/// with the pad, so a 2× ink bitmap lines up too.
///
/// Font size depends on the mode (widest letter or digit in its set), not the
/// current letter, so the lines stay put from letter to letter.
struct LetterGuideLayout {
    struct Glyph {
        let text: String
        /// Left edge at the baseline.
        let x: CGFloat
        let width: CGFloat
    }

    let font: UIFont
    let glyphs: [Glyph]
    /// Top of capitals / tall lowercase (b, d, h, k, l).
    let topLineY: CGFloat
    /// Top of short lowercase (x-height) — the dashed middle line.
    let midLineY: CGFloat
    let baselineY: CGFloat
    /// Where the baseline rule is drawn: just under the glyphs' rounded bottoms,
    /// which overshoot the true baseline a little in Intern.
    let baselineRuleY: CGFloat
    /// Bottom of descenders (g, j, p, q, y).
    let descenderY: CGFloat

    /// Gap between big and little letters in "both" mode, in ems.
    private static let pairGap: CGFloat = 0.22

    init(letter: Character, mode: LetterCaseMode, size: CGSize) {
        let metrics = Self.referenceMetrics
        let widestEm = Self.widestEm[mode] ?? 1
        let bandEm = metrics.top + metrics.bottom

        let fontSize = max(1, min(size.height * 0.74 / bandEm, size.width * 0.84 / widestEm))
        let font = LetterGuideFont.uiFont(size: fontSize)
        self.font = font

        // Center the top-line→descender band, nudged up a touch for the pad's
        // corner buttons.
        let centerY = size.height * 0.48
        let baselineY = centerY + (metrics.top - metrics.bottom) * fontSize / 2
        self.baselineY = baselineY
        baselineRuleY = baselineY + metrics.overshoot * fontSize
        topLineY = baselineY - metrics.top * fontSize
        midLineY = baselineY - metrics.xHeight * fontSize
        descenderY = baselineY + metrics.bottom * fontSize

        let texts = mode.glyphs(for: letter)
        let widths = texts.map { Self.width(of: $0, font: font) }
        let gap = Self.pairGap * fontSize
        let total = widths.reduce(0, +) + gap * CGFloat(max(0, texts.count - 1))
        var x = (size.width - total) / 2
        var placed: [Glyph] = []
        for (text, width) in zip(texts, widths) {
            placed.append(Glyph(text: text, x: x, width: width))
            x += width + gap
        }
        glyphs = placed
    }

    /// Draw the guide letters in a y-down context (UIKit renderer or SwiftUI Canvas).
    func drawGlyphs(in context: CGContext, color: UIColor, only indices: Set<Int>? = nil, font drawingFont: UIFont? = nil) {
        let face = drawingFont ?? font
        context.saveGState()
        context.setFillColor(color.cgColor)
        for (index, glyph) in glyphs.enumerated() where indices?.contains(index) ?? true {
            context.saveGState()
            context.textMatrix = .identity
            context.translateBy(x: glyph.x, y: baselineY)
            context.scaleBy(x: 1, y: -1)
            GuideDrawing.draw(glyph.text, font: face, in: context)
            context.restoreGState()
        }
        context.restoreGState()
    }

    // MARK: - Metrics

    private static let referenceFont = LetterGuideFont.uiFont(size: 100)
    private static let referenceMetrics = metrics(for: referenceFont)

    /// Widest target per mode, in ems, so size never jumps between letters.
    private static let widestEm: [LetterCaseMode: CGFloat] = Dictionary(
        uniqueKeysWithValues: LetterCaseMode.allCases.map { mode in
            let widest = LetterRound.characters(for: mode).map { base in
                rowWidth(mode.glyphs(for: base), font: referenceFont) / referenceFont.pointSize
            }.max() ?? 1
            return (mode, widest)
        }
    )

    private struct Metrics {
        /// Em heights above the baseline (top line, x-height) and below it (descender).
        let top: CGFloat
        let xHeight: CGFloat
        let bottom: CGFloat
        /// How far round bottoms dip below the baseline.
        let overshoot: CGFloat
    }

    private static func metrics(for font: UIFont) -> Metrics {
        let ctFont = font as CTFont
        let size = font.pointSize
        let tall = glyphBounds("bdfhklt", font: ctFont)
        let deep = glyphBounds("gjpqy", font: ctFont)
        let sitting = glyphBounds("ABCHNOSUWacemnosuw", font: ctFont)
        let top = max(font.capHeight, tall.maxY)
        return Metrics(
            top: top / size,
            xHeight: font.xHeight / size,
            bottom: max(-font.descender * 0.6, -deep.minY) / size,
            overshoot: max(0, -sitting.minY) / size
        )
    }

    private static func glyphBounds(_ string: String, font: CTFont) -> CGRect {
        var characters = Array(string.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count)
        var rects = [CGRect](repeating: .zero, count: glyphs.count)
        return CTFontGetBoundingRectsForGlyphs(font, .default, glyphs, &rects, glyphs.count)
    }

    private static func width(of text: String, font: UIFont) -> CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private static func rowWidth(_ texts: [String], font: UIFont) -> CGFloat {
        let widths = texts.map { width(of: $0, font: font) }
        return widths.reduce(0, +) + pairGap * font.pointSize * CGFloat(max(0, texts.count - 1))
    }
}
