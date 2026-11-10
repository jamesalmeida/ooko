import CoreGraphics
import UIKit

/// Other correct ways to write a letter, besides the Intern guide on the pad.
///
/// Each form is a full reference in the same place as the guide. A try passes
/// when it matches any of them, so a plain I and an I with top and bottom bars
/// are both the letter, and a scribble still matches none.
///
/// Marks (bars, a flag, a hook, a flick) are extra strokes on the guide.
/// Replacement outlines (the other a, g, y, or 4) stand in for the guide glyph.
enum LetterVariants {
    enum Form: Equatable {
        case guide
        case marks(Mark)
        case doubleStoryA
        case singleStoryG
        case curvedY
        case straightY
        case alternateFour
    }

    struct Mark: OptionSet, Equatable {
        let rawValue: Int
        static let topBar = Mark(rawValue: 1 << 0)
        static let midBar = Mark(rawValue: 1 << 1)
        static let bottomBar = Mark(rawValue: 1 << 2)
        static let flag = Mark(rawValue: 1 << 3)
        static let hook = Mark(rawValue: 1 << 4)
        static let flick = Mark(rawValue: 1 << 5)

        static let serifs: Mark = [.topBar, .bottomBar]
        static let oneWithBase: Mark = [.flag, .bottomBar]
    }

    static func forms(for text: String) -> [Form] {
        guard text.count == 1, let character = text.first else { return [.guide] }
        switch character {
        case "I": return [.guide, .marks(.serifs)]
        case "J": return [.guide, .marks(.topBar)]
        case "1": return [.guide, .marks(.oneWithBase)]
        case "7": return [.guide, .marks(.midBar)]
        case "z", "Z": return [.guide, .marks(.midBar)]
        case "t": return [.guide, .marks(.hook)]
        case "q": return [.guide, .marks(.flick)]
        case "a": return [.guide, .doubleStoryA]
        case "g": return [.guide, .singleStoryG]
        case "y": return [.guide, .curvedY]
        case "Y": return [.guide, .straightY]
        case "4": return [.guide, .alternateFour]
        default: return [.guide]
        }
    }

    /// One alpha bitmap per combination of forms, in guide coordinates.
    static func bitmaps(for layout: LetterGuideLayout, width: Int, height: Int) -> [[UInt8]] {
        var choices: [[Form]] = Array(repeating: [.guide], count: layout.glyphs.count)
        for (index, glyph) in layout.glyphs.enumerated() {
            let forms = forms(for: glyph.text)
            if forms.count > 1 { choices[index] = forms }
        }
        // Base, plus one image per non-guide form (other glyphs stay the guide).
        var images: [[UInt8]] = [render(layout, width: width, height: height, forms: Array(repeating: .guide, count: layout.glyphs.count))]
        for index in layout.glyphs.indices {
            for form in choices[index] where form != .guide {
                var forms = Array(repeating: Form.guide, count: layout.glyphs.count)
                forms[index] = form
                images.append(render(layout, width: width, height: height, forms: forms))
            }
        }
        return images
    }

    static func render(
        _ layout: LetterGuideLayout,
        width: Int,
        height: Int,
        forms: [Form]
    ) -> [UInt8] {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.black.cgColor)
            cg.setStrokeColor(UIColor.black.cgColor)
            for (index, form) in forms.enumerated() where index < layout.glyphs.count {
                draw(form, glyph: index, layout: layout, in: cg)
            }
        }
        return alpha(of: image, width: width, height: height)
    }

    static func draw(_ form: Form, glyph index: Int, layout: LetterGuideLayout, in context: CGContext) {
        let glyph = layout.glyphs[index]
        switch form {
        case .guide:
            drawGuide(glyph, layout: layout, in: context, singleStoryA: true)
        case let .marks(mark):
            drawGuide(glyph, layout: layout, in: context, singleStoryA: true)
            draw(mark, glyph: glyph, layout: layout, in: context)
        case .doubleStoryA:
            drawGuide(glyph, layout: layout, in: context, singleStoryA: false)
        case .singleStoryG:
            drawSingleStoryG(glyph, layout: layout, in: context)
        case .curvedY:
            drawCurvedY(glyph, layout: layout, in: context, capital: glyph.text == "Y")
        case .straightY:
            drawStraightY(glyph, layout: layout, in: context, capital: true)
        case .alternateFour:
            drawNamed("four.ss01", glyph: glyph, layout: layout, in: context)
        }
    }

    // MARK: - Strokes

    private static func drawGuide(
        _ glyph: LetterGuideLayout.Glyph,
        layout: LetterGuideLayout,
        in context: CGContext,
        singleStoryA: Bool
    ) {
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: glyph.x, y: layout.baselineY)
        context.scaleBy(x: 1, y: -1)
        GuideDrawing.draw(glyph.text, font: layout.font, in: context, singleStoryA: singleStoryA)
        context.restoreGState()
    }

    private static func drawNamed(
        _ name: String,
        glyph: LetterGuideLayout.Glyph,
        layout: LetterGuideLayout,
        in context: CGContext
    ) {
        let advance = GuideDrawing.advance(ofNamed: name, font: layout.font)
        guard advance > 0 else { return }
        let dx = (glyph.width - advance) / 2
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: glyph.x + dx, y: layout.baselineY)
        context.scaleBy(x: 1, y: -1)
        GuideDrawing.drawNamed(name, font: layout.font, in: context)
        context.restoreGState()
    }

    private static func draw(
        _ mark: Mark,
        glyph: LetterGuideLayout.Glyph,
        layout: LetterGuideLayout,
        in context: CGContext
    ) {
        let em = layout.font.pointSize
        let center = glyph.x + glyph.width / 2
        let thick = max(2, em * 0.11)
        context.setLineWidth(thick)
        context.setLineCap(.round)
        if mark.contains(.topBar) {
            bar(center: center, y: layout.topLineY, width: em * 0.46, thick: thick, in: context)
        }
        if mark.contains(.midBar) {
            let y = glyph.text == "7"
                ? layout.topLineY + (layout.baselineY - layout.topLineY) * 0.42
                : (layout.midLineY + layout.baselineY) / 2
            let width = glyph.text == "7" ? glyph.width * 0.72 : glyph.width * 0.82
            bar(center: center, y: y, width: width, thick: thick, in: context)
        }
        if mark.contains(.bottomBar) {
            bar(center: center, y: layout.baselineY - thick * 0.5, width: em * 0.50, thick: thick, in: context)
        }
        if mark.contains(.flag) {
            context.move(to: CGPoint(x: center, y: layout.topLineY + thick))
            context.addLine(to: CGPoint(x: center - em * 0.22, y: layout.topLineY + em * 0.28))
            context.strokePath()
        }
        if mark.contains(.hook) {
            let y = layout.baselineY
            context.move(to: CGPoint(x: center, y: y))
            context.addQuadCurve(
                to: CGPoint(x: center + em * 0.22, y: y + em * 0.16),
                control: CGPoint(x: center + em * 0.16, y: y)
            )
            context.strokePath()
        }
        if mark.contains(.flick) {
            context.move(to: CGPoint(x: center + em * 0.16, y: layout.baselineY + em * 0.02))
            context.addQuadCurve(
                to: CGPoint(x: center + em * 0.34, y: layout.descenderY * 0.15 + layout.baselineY * 0.85),
                control: CGPoint(x: center + em * 0.36, y: layout.baselineY + em * 0.02)
            )
            context.strokePath()
        }
    }

    private static func bar(center: CGFloat, y: CGFloat, width: CGFloat, thick: CGFloat, in context: CGContext) {
        context.fill(CGRect(x: center - width / 2, y: y, width: width, height: thick))
    }

    /// Schoolbook g: a bowl on the line and an open hook.
    private static func drawSingleStoryG(
        _ glyph: LetterGuideLayout.Glyph,
        layout: LetterGuideLayout,
        in context: CGContext
    ) {
        let em = layout.font.pointSize
        let thick = max(2, em * 0.13)
        let center = glyph.x + glyph.width / 2
        let bowl = CGRect(
            x: center - em * 0.34,
            y: layout.midLineY,
            width: em * 0.68,
            height: max(1, layout.baselineY - layout.midLineY)
        )
        context.setLineWidth(thick)
        context.setLineCap(.round)
        context.strokeEllipse(in: bowl.insetBy(dx: thick / 2, dy: thick / 2))
        let start = CGPoint(x: bowl.maxX - thick, y: layout.baselineY - thick)
        let end = CGPoint(x: center - em * 0.20, y: layout.baselineY + em * 0.38)
        context.move(to: start)
        context.addQuadCurve(to: end, control: CGPoint(x: bowl.maxX + em * 0.08, y: layout.baselineY + em * 0.28))
        context.strokePath()
    }

    /// A y whose tail curves, rather than the font's straight diagonal.
    private static func drawCurvedY(
        _ glyph: LetterGuideLayout.Glyph,
        layout: LetterGuideLayout,
        in context: CGContext,
        capital: Bool
    ) {
        let em = layout.font.pointSize
        let thick = max(2, em * 0.12)
        let center = glyph.x + glyph.width / 2
        let top = capital ? layout.topLineY : layout.midLineY
        let join = layout.baselineY - thick
        context.setLineWidth(thick)
        context.setLineCap(.round)
        context.move(to: CGPoint(x: center - em * 0.28, y: top))
        context.addQuadCurve(to: CGPoint(x: center, y: join), control: CGPoint(x: center - em * 0.20, y: layout.baselineY))
        context.move(to: CGPoint(x: center + em * 0.28, y: top))
        context.addQuadCurve(to: CGPoint(x: center, y: join), control: CGPoint(x: center + em * 0.20, y: layout.baselineY))
        context.move(to: CGPoint(x: center, y: join))
        context.addQuadCurve(
            to: CGPoint(x: center - em * 0.16, y: layout.baselineY + em * 0.36),
            control: CGPoint(x: center + em * 0.18, y: layout.baselineY + em * 0.22)
        )
        context.strokePath()
    }

    /// A capital Y made of three straight strokes.
    private static func drawStraightY(
        _ glyph: LetterGuideLayout.Glyph,
        layout: LetterGuideLayout,
        in context: CGContext,
        capital: Bool
    ) {
        let em = layout.font.pointSize
        let thick = max(2, em * 0.12)
        let center = glyph.x + glyph.width / 2
        let top = layout.topLineY
        let join = layout.topLineY + (layout.baselineY - layout.topLineY) * 0.55
        context.setLineWidth(thick)
        context.setLineCap(.round)
        context.move(to: CGPoint(x: center - em * 0.32, y: top))
        context.addLine(to: CGPoint(x: center, y: join))
        context.move(to: CGPoint(x: center + em * 0.32, y: top))
        context.addLine(to: CGPoint(x: center, y: join))
        context.move(to: CGPoint(x: center, y: join))
        context.addLine(to: CGPoint(x: center, y: layout.baselineY))
        context.strokePath()
        _ = capital
    }

    /// Same channel read as `LetterJudge`, so a reference lines up with the ink bitmap.
    private static func alpha(of image: UIImage, width: Int, height: Int) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(
            data: &data,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }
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
