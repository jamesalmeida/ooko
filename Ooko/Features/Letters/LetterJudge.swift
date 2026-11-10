import CoreGraphics
import CoreText
import UIKit

/// Offline letter check. Compares the *shape* of the kid's ink with the guide
/// letter, not just overlap, so scribbles and filled blobs don't pass.
///
/// The picture on the pad is Intern Bold. The geometry and thresholds below are
/// the SF Rounded Bold reference from 4f0ecbd. Ink is mapped from the Intern
/// lines onto that reference before scoring, so the old sample set scores the
/// same way it did then.
///
/// Per letter (each half of "Aa" separately):
/// 1. Find the ink's bounding box (trimming stray specks) and the glyph's box.
/// 2. Map both onto the same small grid, so a well-formed letter that's a bit
///    small or off-centre still lines up (also covers "draw from memory").
/// 3. Score it:
///    - precision: ink sits near the letter's strokes;
///    - recall: most of the letter's strokes have ink near them;
///    - fill: the empty space in and around the letter (O's hole, A's gaps)
///      stays mostly empty — this is what catches scribbles;
///    - proportions and size: a round blob can't pass for a tall "I".
enum LetterJudge {
    enum Result: Equatable {
        case blank
        case needsPractice
        case lookingGood
    }

    struct Score: Equatable {
        var precision: Double
        var recall: Double
        /// Share of the letter's empty space covered by ink.
        var fill: Double
        /// Ink aspect ÷ glyph aspect (1 = same proportions).
        var aspect: Double
        /// Ink height ÷ glyph height.
        var size: Double

        var passes: Bool {
            precision >= Thresholds.precision
                && recall >= Thresholds.recall
                && fill <= Thresholds.fill
                && aspect >= Thresholds.aspectRange.lowerBound
                && aspect <= Thresholds.aspectRange.upperBound
                && size >= Thresholds.minSize
                // Scribbles land partly on the letter *and* spill into its gaps;
                // real attempts are either clean on the strokes or leave gaps open.
                && (precision >= Thresholds.cleanPrecision || fill <= Thresholds.cleanFill)
        }
    }

    /// Tuned on synthetic drawings in `LetterJudgeTests` (thinner and handwriting
    /// fonts must pass; blobs, scribbles, slashes and specks must fail).
    enum Thresholds {
        static let precision = 0.70
        static let recall = 0.70
        static let fill = 0.25
        static let aspectRange = 0.45...1.6
        static let minSize = 0.4
        static let cleanPrecision = 0.88
        static let cleanFill = 0.15
    }

    /// Grid cells per side for shape comparison.
    private static let grid = 40

    static func evaluate(inkImage: UIImage?, letter: Character, mode: LetterCaseMode) -> Result {
        result(for: scores(inkImage: inkImage, letter: letter, mode: mode))
    }

    static func result(for scores: [Score?]?) -> Result {
        guard let scores else { return .blank }
        return scores.allSatisfy { $0?.passes ?? false } ? .lookingGood : .needsPractice
    }

    /// One score per glyph (nil = nothing drawn there). Nil overall = blank page.
    static func scores(inkImage: UIImage?, letter: Character, mode: LetterCaseMode) -> [Score?]? {
        guard let inkImage else { return nil }
        let width = max(1, Int(inkImage.size.width * inkImage.scale))
        let height = max(1, Int(inkImage.size.height * inkImage.scale))
        guard width > 8, height > 8,
              let inkAlpha = alphaMap(from: inkImage, width: width, height: height)
        else { return nil }

        let inkCount = inkAlpha.reduce(0) { $0 + ($1 > 24 ? 1 : 0) }
        if Double(inkCount) / Double(inkAlpha.count) < 0.004 { return nil }

        let size = CGSize(width: width, height: height)
        // Visible Intern guide (where the kid drew) and the frozen SF Rounded
        // guide from 4f0ecbd (what we score against).
        let visible = LetterGuideLayout(letter: letter, mode: mode, size: size)
        let reference = LetterScoreLayout(letter: letter, mode: mode, size: size)
        let warped = remap(inkAlpha, width: width, height: height, from: visible, to: reference)
        guard let guideAlpha = guideAlphaMap(reference: reference, width: width, height: height) else { return nil }

        let ink = Bitmap(alpha: warped, width: width, height: height)
        let guide = Bitmap(alpha: guideAlpha, width: width, height: height)
        return columnRanges(xs: reference.glyphs.map(\.x), widths: reference.glyphs.map(\.width), width: width).map { columns in
            score(ink: ink, guide: guide, columns: columns)
        }
    }

    // MARK: - Scoring

    private struct Bitmap {
        let alpha: [UInt8]
        let width: Int
        let height: Int

        func isOn(_ x: Int, _ y: Int) -> Bool { alpha[y * width + x] > 24 }
    }

    private struct Box {
        var minX: Int, maxX: Int, minY: Int, maxY: Int
        var w: Int { maxX - minX + 1 }
        var h: Int { maxY - minY + 1 }
    }

    private static func score(ink: Bitmap, guide: Bitmap, columns: Range<Int>) -> Score? {
        guard let glyphBox = box(of: guide, columns: columns, trim: 0),
              let inkBox = box(of: ink, columns: columns, trim: 0.01)
        else { return nil }

        // Ignore a few specks in this half.
        let inkPixels = countOn(ink, in: inkBox)
        if inkPixels < max(30, glyphBox.w * glyphBox.h / 400) { return nil }

        let guideCells = rasterize(guide, box: glyphBox, minShare: 0.3)
        let inkCells = rasterize(ink, box: inkBox, minShare: 0.0)

        let near = dilate(guideCells, radius: 2)
        let reach = dilate(inkCells, radius: 3)
        let empty = dilate(guideCells, radius: 3).map { !$0 }

        let inkOn = inkCells.filter { $0 }.count
        let guideOn = guideCells.filter { $0 }.count
        let emptyOn = empty.filter { $0 }.count
        guard inkOn > 0, guideOn > 0 else { return nil }

        let precision = Double(zip(inkCells, near).filter { $0 && $1 }.count) / Double(inkOn)
        let recall = Double(zip(guideCells, reach).filter { $0 && $1 }.count) / Double(guideOn)
        // Letters like "I" barely have empty space; don't judge fill there.
        let fill = emptyOn < grid * grid / 20
            ? 0
            : Double(zip(inkCells, empty).filter { $0 && $1 }.count) / Double(emptyOn)

        let inkAspect = Double(inkBox.w) / Double(inkBox.h)
        let glyphAspect = Double(glyphBox.w) / Double(glyphBox.h)

        return Score(
            precision: precision,
            recall: recall,
            fill: fill,
            aspect: inkAspect / glyphAspect,
            size: Double(inkBox.h) / Double(glyphBox.h)
        )
    }

    /// Bounding box of "on" pixels in `columns`, trimming `trim` of pixels from
    /// each end on both axes (so a stray speck doesn't stretch the box).
    private static func box(of bitmap: Bitmap, columns: Range<Int>, trim: Double) -> Box? {
        var xs = [Int](repeating: 0, count: bitmap.width)
        var ys = [Int](repeating: 0, count: bitmap.height)
        var total = 0
        for y in 0..<bitmap.height {
            for x in columns where bitmap.isOn(x, y) {
                xs[x] += 1
                ys[y] += 1
                total += 1
            }
        }
        guard total > 0 else { return nil }
        let cut = Int(Double(total) * trim)
        func range(_ hist: [Int]) -> (Int, Int) {
            var low = 0, acc = 0
            while low < hist.count - 1, acc + hist[low] <= cut { acc += hist[low]; low += 1 }
            var high = hist.count - 1
            acc = 0
            while high > low, acc + hist[high] <= cut { acc += hist[high]; high -= 1 }
            return (low, high)
        }
        let (minX, maxX) = range(xs)
        let (minY, maxY) = range(ys)
        return Box(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
    }

    private static func countOn(_ bitmap: Bitmap, in box: Box) -> Int {
        var count = 0
        for y in box.minY...box.maxY {
            for x in box.minX...box.maxX where bitmap.isOn(x, y) {
                count += 1
            }
        }
        return count
    }

    /// Map `box` onto a grid×grid board; a cell is on when more than `minShare`
    /// of its pixels are on (0 = any pixel).
    private static func rasterize(_ bitmap: Bitmap, box: Box, minShare: Double) -> [Bool] {
        var counts = [Int](repeating: 0, count: grid * grid)
        var areas = [Int](repeating: 0, count: grid * grid)
        for y in box.minY...box.maxY {
            let cy = min(grid - 1, (y - box.minY) * grid / box.h)
            for x in box.minX...box.maxX {
                let cx = min(grid - 1, (x - box.minX) * grid / box.w)
                let i = cy * grid + cx
                areas[i] += 1
                if bitmap.isOn(x, y) { counts[i] += 1 }
            }
        }
        return zip(counts, areas).map { count, area in
            area > 0 && Double(count) > Double(area) * minShare
        }
    }

    private static func dilate(_ cells: [Bool], radius: Int) -> [Bool] {
        var out = cells
        for y in 0..<grid {
            for x in 0..<grid where cells[y * grid + x] {
                for dy in -radius...radius {
                    for dx in -radius...radius where dx * dx + dy * dy <= radius * radius {
                        let nx = x + dx, ny = y + dy
                        if nx >= 0, nx < grid, ny >= 0, ny < grid {
                            out[ny * grid + nx] = true
                        }
                    }
                }
            }
        }
        return out
    }

    // MARK: - Bitmaps

    /// Split the bitmap halfway between neighbouring glyphs.
    static func columnRanges(for layout: LetterGuideLayout, width: Int) -> [Range<Int>] {
        columnRanges(xs: layout.glyphs.map(\.x), widths: layout.glyphs.map(\.width), width: width)
    }

    private static func columnRanges(xs: [CGFloat], widths: [CGFloat], width: Int) -> [Range<Int>] {
        guard xs.count > 1 else { return [0..<width] }
        var cuts = [0]
        for index in 0..<(xs.count - 1) {
            let mid = (xs[index] + widths[index] + xs[index + 1]) / 2
            cuts.append(min(width, max(0, Int(mid))))
        }
        cuts.append(width)
        return zip(cuts, cuts.dropFirst()).map { $0..<$1 }
    }

    /// Put ink that was drawn on the Intern guide into the SF Rounded guide's coordinates.
    ///
    /// Samples in `LetterJudgeTests` are drawn at `layout.font.pointSize`, on
    /// `layout.baselineY`, centered on each glyph. Before Intern, `layout` was
    /// `LetterScoreLayout`. Scaling by the point-size ratio around that baseline
    /// and each glyph center is the inverse of the layout change, so those
    /// samples land on the same pixels as they did at 4f0ecbd.
    ///
    /// Cap height and x-height come from the same metric formulas in both layouts.
    /// Intern and SF Rounded both sit near a 0.75 x-height/cap ratio, so one
    /// scale carries a stroke on those lines across. A non-uniform stretch would
    /// change aspect ratios and would not reproduce the old scores.
    private static func remap(
        _ alpha: [UInt8],
        width: Int,
        height: Int,
        from visible: LetterGuideLayout,
        to reference: LetterScoreLayout
    ) -> [UInt8] {
        guard visible.glyphs.count == reference.glyphs.count, !visible.glyphs.isEmpty else { return alpha }
        let scale = reference.font.pointSize / max(visible.font.pointSize, 0.001)
        let edges = columnRanges(xs: reference.glyphs.map(\.x), widths: reference.glyphs.map(\.width), width: width)
        var out = [UInt8](repeating: 0, count: width * height)
        for yRef in 0..<height {
            let yVis = visible.baselineY + (CGFloat(yRef) + 0.5 - reference.baselineY) / scale
            let yIndex = Int(yVis.rounded(.down))
            guard yIndex >= 0, yIndex < height else { continue }
            for xRef in 0..<width {
                let glyph = glyphIndex(CGFloat(xRef) + 0.5, edges: edges)
                let refCenter = reference.glyphs[glyph].x + reference.glyphs[glyph].width / 2
                let visCenter = visible.glyphs[glyph].x + visible.glyphs[glyph].width / 2
                let xVis = visCenter + (CGFloat(xRef) + 0.5 - refCenter) / scale
                let xIndex = Int(xVis.rounded(.down))
                guard xIndex >= 0, xIndex < width else { continue }
                out[yRef * width + xRef] = alpha[yIndex * width + xIndex]
            }
        }
        return out
    }

    private static func glyphIndex(_ x: CGFloat, edges: [Range<Int>]) -> Int {
        for (index, edge) in edges.enumerated() where CGFloat(edge.lowerBound) <= x && x < CGFloat(edge.upperBound) {
            return index
        }
        return max(0, edges.count - 1)
    }

    private static func guideAlphaMap(reference: LetterScoreLayout, width: Int, height: Int) -> [UInt8]? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            reference.drawGlyphs(in: ctx.cgContext, color: .black)
        }
        return alphaMap(from: image, width: width, height: height)
    }

    private static func alphaMap(from image: UIImage, width: Int, height: Int) -> [UInt8]? {
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &data,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))

        var alpha = [UInt8](repeating: 0, count: width * height)
        for i in 0..<(width * height) {
            alpha[i] = data[i * 4 + 3]
        }
        return alpha
    }
}

/// Scoring font and layout frozen from 4f0ecbd, before Intern.
/// SF Rounded Bold with the one-storey “a” (AAT type 35, selector 14).
/// Thresholds in `LetterJudge` are unchanged from that commit.
enum LetterScoreFont {
    static func uiFont(size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: .bold)
        let rounded = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        let descriptor = rounded.addingAttributes([
            .featureSettings: [[
                UIFontDescriptor.FeatureKey.type: 35,
                UIFontDescriptor.FeatureKey.selector: 14,
            ]],
        ])
        return UIFont(descriptor: descriptor, size: size)
    }
}

/// Copy of `LetterGuideLayout` as it was at 4f0ecbd, driven by `LetterScoreFont`.
struct LetterScoreLayout {
    struct Glyph {
        let text: String
        let x: CGFloat
        let width: CGFloat
    }

    let font: UIFont
    let glyphs: [Glyph]
    let topLineY: CGFloat
    let midLineY: CGFloat
    let baselineY: CGFloat
    let baselineRuleY: CGFloat
    let descenderY: CGFloat

    private static let pairGap: CGFloat = 0.22

    init(letter: Character, mode: LetterCaseMode, size: CGSize) {
        let metrics = Self.referenceMetrics
        let widestEm = Self.widestEm[mode] ?? 1
        let bandEm = metrics.top + metrics.bottom

        let fontSize = max(1, min(size.height * 0.74 / bandEm, size.width * 0.84 / widestEm))
        let font = LetterScoreFont.uiFont(size: fontSize)
        self.font = font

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

    func drawGlyphs(in context: CGContext, color: UIColor) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        context.saveGState()
        context.setFillColor(color.cgColor)
        for glyph in glyphs {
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

    private static let referenceFont = LetterScoreFont.uiFont(size: 100)
    private static let referenceMetrics = metrics(for: referenceFont)

    private static let widestEm: [LetterCaseMode: CGFloat] = Dictionary(
        uniqueKeysWithValues: LetterCaseMode.allCases.map { mode in
            let widest = LetterRound.characters(for: mode).map { base in
                rowWidth(mode.glyphs(for: base), font: referenceFont) / referenceFont.pointSize
            }.max() ?? 1
            return (mode, widest)
        }
    )

    private struct Metrics {
        let top: CGFloat
        let xHeight: CGFloat
        let bottom: CGFloat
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
