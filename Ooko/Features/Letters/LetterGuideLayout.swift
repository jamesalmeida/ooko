import CoreText
import UIKit

/// Guide-letter font shared by the pad, the picker, and `LetterJudge`:
/// SF Rounded Bold with the one-storey "a" kids learn to write.
enum LetterGuideFont {
    static func uiFont(size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: .bold)
        let rounded = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        // Stylistic alternatives (type 35) selector 14 = "One storey a".
        let descriptor = rounded.addingAttributes([
            .featureSettings: [[
                UIFontDescriptor.FeatureKey.type: 35,
                UIFontDescriptor.FeatureKey.selector: 14,
            ]],
        ])
        return UIFont(descriptor: descriptor, size: size)
    }
}

/// Where guide letters and handwriting lines sit on a pad of a given size.
/// The on-screen guide and `LetterJudge` both use this, so judging matches what
/// kids see. Everything scales with the pad, so a 2× ink bitmap lines up too.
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
    /// which overshoot the true baseline a little in SF Rounded.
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
    func drawGlyphs(in context: CGContext, color: UIColor, only indices: Set<Int>? = nil) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        context.saveGState()
        context.setFillColor(color.cgColor)
        for (index, glyph) in glyphs.enumerated() where indices?.contains(index) ?? true {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: glyph.text, attributes: attributes))
            context.saveGState()
            context.textMatrix = .identity
            context.translateBy(x: glyph.x, y: baselineY)
            context.scaleBy(x: 1, y: -1)
            context.textPosition = .zero
            CTLineDraw(line, context)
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
