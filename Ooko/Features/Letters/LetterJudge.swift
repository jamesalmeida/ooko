import CoreGraphics
import UIKit

/// Rough offline check: kid ink should land mostly on a thick letter stroke guide.
enum LetterJudge {
    enum Result: Equatable {
        case blank
        case needsPractice
        case lookingGood
    }

    static func evaluate(inkImage: UIImage?, letter: Character) -> Result {
        guard let inkImage else { return .blank }
        let size = inkImage.size
        let scale = inkImage.scale
        let width = max(1, Int(size.width * scale))
        let height = max(1, Int(size.height * scale))
        guard width > 8, height > 8 else { return .blank }

        guard let inkAlpha = alphaMap(from: inkImage, width: width, height: height) else {
            return .blank
        }

        let inkCoverage = coverage(of: inkAlpha)
        if inkCoverage < 0.004 { return .blank }

        guard let guideAlpha = guideAlphaMap(letter: letter, width: width, height: height) else {
            return .lookingGood
        }

        let overlap = overlapRatio(ink: inkAlpha, guide: guideAlpha)
        if overlap >= 0.28 { return .lookingGood }
        return .needsPractice
    }

    private static func guideAlphaMap(letter: Character, width: Int, height: Int) -> [UInt8]? {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.clear.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            // Keep in sync with LettersView guide size (~0.78 of pad).
            let fontSize = min(size.width, size.height) * 0.78
            let font = UIFont.systemFont(ofSize: fontSize, weight: .bold)
            let text = String(letter) as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: UIColor.black,
            ]
            let textSize = text.size(withAttributes: attrs)
            // Slight upward bias to match on-screen guide above pad actions.
            let origin = CGPoint(
                x: (size.width - textSize.width) / 2,
                y: (size.height - textSize.height) / 2 - 12
            )
            let offsets: [CGPoint] = [
                .zero,
                CGPoint(x: 4, y: 0), CGPoint(x: -4, y: 0),
                CGPoint(x: 0, y: 4), CGPoint(x: 0, y: -4),
                CGPoint(x: 3, y: 3), CGPoint(x: -3, y: -3),
                CGPoint(x: 3, y: -3), CGPoint(x: -3, y: 3),
            ]
            for o in offsets {
                text.draw(at: CGPoint(x: origin.x + o.x, y: origin.y + o.y), withAttributes: attrs)
            }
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

    private static func coverage(of alpha: [UInt8]) -> Double {
        guard !alpha.isEmpty else { return 0 }
        var ink = 0
        for a in alpha where a > 24 {
            ink += 1
        }
        return Double(ink) / Double(alpha.count)
    }

    private static func overlapRatio(ink: [UInt8], guide: [UInt8]) -> Double {
        guard ink.count == guide.count else { return 0 }
        var inkPixels = 0
        var hit = 0
        for i in 0..<ink.count {
            if ink[i] > 24 {
                inkPixels += 1
                if guide[i] > 24 {
                    hit += 1
                }
            }
        }
        guard inkPixels > 0 else { return 0 }
        return Double(hit) / Double(inkPixels)
    }
}
