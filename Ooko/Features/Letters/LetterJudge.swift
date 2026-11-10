import CoreGraphics
import UIKit

/// Offline letter check. Compares the *shape* of the kid's ink with the guide
/// letter, not just overlap, so scribbles and filled blobs don't pass.
///
/// The picture on the pad is Intern Bold, and that is the shape we score
/// against — in the same pixels, with no resample onto another font. Thin
/// stems were dropping out of that resample, so a careful I never reached
/// the second look. Other accepted forms live in `LetterVariants`.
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
        /// Share of the guide's real wedge (empty cells bracketed left and right
        /// on the unclosed guide) covered by ink. The gap between i's dot and
        /// stem is not a wedge: that row has no stroke on both sides.
        var counterFill: Double
        /// How many grid cells that wedge has. Small means the check stays off.
        var counterCount: Int

        var passes: Bool {
            let shape = precision >= Thresholds.precision
                && recall >= Thresholds.recall
                && fill <= Thresholds.fill
                && aspect >= Thresholds.aspectRange.lowerBound
                && aspect <= Thresholds.aspectRange.upperBound
                && size >= Thresholds.minSize
                // Scribbles land partly on the letter *and* spill into its gaps;
                // real attempts are either clean on the strokes or leave gaps open.
                && (precision >= Thresholds.cleanPrecision || fill <= Thresholds.cleanFill)
            // Only the band V scribble-1 lives in: it clears the rules above solely
            // because fill is 0.15 while precision is under 0.88, and it paints the
            // wedge. Cleaner traces (precision ≥ 0.88) are not asked this question,
            // so i, c, s and the other high-precision samples stay as they were.
            let paintsTheWedge = precision < Thresholds.cleanPrecision
                && fill <= Thresholds.cleanFill
                && counterCount >= Thresholds.minCounterCount
                && counterFill > Thresholds.counterFill
            return shape && !paintsTheWedge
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
        /// V scribble-1 covers about 0.41 of that wedge; an exact V is about 0.06.
        static let counterFill = 0.25
        /// 40×40 / 10. A stem's gap is far smaller and is left alone.
        static let minCounterCount = 160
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
        // Score in the guide's own pixels. Resampling onto SF Rounded dropped
        // thin stems (I, i, l) and the near-miss check then never ran.
        let layout = LetterGuideLayout(letter: letter, mode: mode, size: size)
        let references = LetterVariants.bitmaps(for: layout, width: width, height: height)
        guard !references.isEmpty else { return nil }
        let ink = Bitmap(alpha: inkAlpha, width: width, height: height)
        let columns = columnRanges(for: layout, width: width)
        return columns.indices.map { index in
            let options = references.compactMap { reference -> Score? in
                let guide = Bitmap(alpha: reference, width: width, height: height)
                return score(ink: ink, guide: guide, columns: columns[index])
            }
            if let passing = options.first(where: \.passes) { return passing }
            return options.max { $0.recall < $1.recall }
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

        let counter = wedge(guideCells)
        let counterOn = counter.filter { $0 }.count
        let counterFill = counterOn == 0
            ? 0
            : Double(zip(inkCells, counter).filter { $0 && $1 }.count) / Double(counterOn)

        let inkAspect = Double(inkBox.w) / Double(inkBox.h)
        let glyphAspect = Double(glyphBox.w) / Double(glyphBox.h)

        return Score(
            precision: precision,
            recall: recall,
            fill: fill,
            aspect: inkAspect / glyphAspect,
            size: Double(inkBox.h) / Double(glyphBox.h),
            counterFill: counterFill,
            counterCount: counterOn
        )
    }

    /// Empty cells sitting between ink on the same row of the unclosed guide.
    /// That is V's wedge and O's hole. It is not the gap between i's dot and
    /// stem, and not the open mouth of c: those rows are not bracketed on both sides.
    private static func wedge(_ guide: [Bool]) -> [Bool] {
        var cells = [Bool](repeating: false, count: grid * grid)
        for y in 0..<grid {
            var first = -1
            var last = -1
            for x in 0..<grid where guide[y * grid + x] {
                if first < 0 { first = x }
                last = x
            }
            guard first >= 0, last > first + 1 else { continue }
            for x in (first + 1)..<last where !guide[y * grid + x] {
                cells[y * grid + x] = true
            }
        }
        return cells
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
