import CoreText
import SwiftUI
import UIKit

/// Kid-facing type: [Intern](https://github.com/bvvst/intern), a rounded variable
/// Inter (weight 100–900, optical size 14–32). Parent screens stay on the system font.
///
/// Variable axes are set on the font descriptor. iOS has honored `wght` / `opsz`
/// since iOS 13; this app’s deployment target is iOS 26. If a built font does not
/// report the requested axes, we fall back to a named instance (`Intern-Bold`, …),
/// then to SF Pro Rounded.
enum OokoTypography {
    /// PostScript name of the variable font (name ID 6). The file in the bundle is `Intern.ttf`.
    static let postScriptName = "Intern"

    static let minWeight: CGFloat = 100
    static let maxWeight: CGFloat = 900
    static let minOpticalSize: CGFloat = 14
    static let maxOpticalSize: CGFloat = 32

    /// 'wght' and 'opsz' as Core Text axis identifiers.
    static let weightAxisTag: UInt32 = 0x7767_6874
    static let opticalSizeAxisTag: UInt32 = 0x6F70_737A

    /// Point size clamped onto Intern’s optical-size axis.
    static func opticalSize(for pointSize: CGFloat) -> CGFloat {
        min(maxOpticalSize, max(minOpticalSize, pointSize))
    }

    /// Intern at `size`. `singleStoryA` turns on OpenType `cv11` (the schoolbook a).
    static func uiFont(
        size: CGFloat,
        weight: UIFont.Weight = .bold,
        opticalSize explicitOpticalSize: CGFloat? = nil,
        singleStoryA: Bool = false
    ) -> UIFont {
        let pointSize = max(1, size)
        let wght = weightValue(weight)
        let opsz = min(maxOpticalSize, max(minOpticalSize, explicitOpticalSize ?? opticalSize(for: pointSize)))
        registerIfNeeded()

        if let variable = variableFont(size: pointSize, weight: wght, opticalSize: opsz, singleStoryA: singleStoryA),
           axesHonored(variable, weight: wght, opticalSize: opsz) {
            return variable
        }
        if let instance = namedInstance(size: pointSize, weight: wght, singleStoryA: singleStoryA) {
            return instance
        }
        return systemRounded(size: pointSize, weight: weight, singleStoryA: singleStoryA)
    }

    /// Same font, scaled with Dynamic Type for `textStyle` (tracing glyphs should not use this).
    /// `textStyle` is SwiftUI’s `Font.TextStyle` (including `.title`) so call sites cannot pass a UIKit-only name.
    static func scaledFont(
        size: CGFloat,
        weight: UIFont.Weight = .bold,
        relativeTo textStyle: Font.TextStyle = .body,
        compatibleWith traits: UITraitCollection? = nil,
        singleStoryA: Bool = false
    ) -> UIFont {
        let scaled = UIFontMetrics(forTextStyle: textStyle.uiKit).scaledValue(for: size, compatibleWith: traits)
        return uiFont(size: scaled, weight: weight, singleStoryA: singleStoryA)
    }

    static func font(
        size: CGFloat,
        weight: UIFont.Weight = .bold,
        relativeTo textStyle: Font.TextStyle = .body,
        compatibleWith traits: UITraitCollection? = nil,
        singleStoryA: Bool = false
    ) -> Font {
        Font(scaledFont(
            size: size,
            weight: weight,
            relativeTo: textStyle,
            compatibleWith: traits,
            singleStoryA: singleStoryA
        ))
    }

    static func isIntern(_ font: UIFont) -> Bool {
        let name = CTFontCopyPostScriptName(font as CTFont) as String
        let family = CTFontCopyFamilyName(font as CTFont) as String
        return name == postScriptName || name.hasPrefix("\(postScriptName)-") || family == postScriptName
    }

    /// Current axis values. Nil when the font is not a variable Intern (named instance or system fallback).
    /// Missing axes are the font’s defaults (weight 400, optical size 14) — Core Text omits those.
    static func variation(of font: UIFont) -> (weight: CGFloat, opticalSize: CGFloat)? {
        guard isIntern(font), let raw = CTFontCopyVariation(font as CTFont) else { return nil }
        let dict = raw as NSDictionary
        var weight: CGFloat = 400
        var opticalSize: CGFloat = minOpticalSize
        for key in dict.allKeys {
            guard let number = dict.object(forKey: key) as? NSNumber else { continue }
            let tag = axisTag(of: key)
            if tag == weightAxisTag { weight = CGFloat(number.doubleValue) }
            if tag == opticalSizeAxisTag { opticalSize = CGFloat(number.doubleValue) }
        }
        return (weight, opticalSize)
    }

    /// Glyph id in this font (not its cascade). 0 means the font has no glyph for the character.
    static func glyphIdentifier(_ text: String, font: UIFont) -> CGGlyph {
        var characters = Array(text.utf16)
        guard !characters.isEmpty else { return 0 }
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        let ok = CTFontGetGlyphsForCharacters(font as CTFont, &characters, &glyphs, characters.count)
        return ok ? glyphs[0] : 0
    }

    // MARK: - Building a face

    private static func variableFont(
        size: CGFloat,
        weight: CGFloat,
        opticalSize: CGFloat,
        singleStoryA: Bool
    ) -> UIFont? {
        guard UIFont(name: postScriptName, size: size) != nil else { return nil }
        let variations: [NSNumber: NSNumber] = [
            NSNumber(value: weightAxisTag): NSNumber(value: Double(weight)),
            NSNumber(value: opticalSizeAxisTag): NSNumber(value: Double(opticalSize)),
        ]
        var attributes: [UIFontDescriptor.AttributeName: Any] = [
            .name: postScriptName,
            variationAttribute: variations,
            cascadeAttribute: fallbackCascade(size: size),
        ]
        if singleStoryA {
            attributes[.featureSettings] = [singleStoryAFeature]
        }
        let descriptor = UIFontDescriptor(fontAttributes: attributes)
        let font = UIFont(descriptor: descriptor, size: size)
        guard isIntern(font) else { return nil }
        return singleStoryA ? applyingSingleStoryA(font) : font
    }

    private static func namedInstance(size: CGFloat, weight: CGFloat, singleStoryA: Bool) -> UIFont? {
        guard let face = UIFont(name: instancePostScriptName(weight: weight), size: size) else { return nil }
        var attributes: [UIFontDescriptor.AttributeName: Any] = [
            cascadeAttribute: fallbackCascade(size: size),
        ]
        if singleStoryA {
            attributes[.featureSettings] = [singleStoryAFeature]
        }
        let font = UIFont(descriptor: face.fontDescriptor.addingAttributes(attributes), size: size)
        return singleStoryA ? applyingSingleStoryA(font) : font
    }

    /// SF Rounded, with the system “one storey a” when the guide needs it.
    private static func systemRounded(size: CGFloat, weight: UIFont.Weight, singleStoryA: Bool) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        var descriptor = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        if singleStoryA {
            descriptor = descriptor.addingAttributes([
                .featureSettings: [[
                    UIFontDescriptor.FeatureKey.type: 35,
                    UIFontDescriptor.FeatureKey.selector: 14,
                ]],
            ])
        }
        return UIFont(descriptor: descriptor, size: size)
    }

    private static func axesHonored(_ font: UIFont, weight: CGFloat, opticalSize: CGFloat) -> Bool {
        guard let read = variation(of: font) else {
            // All-default instance: Core Text returns no variation dictionary.
            return abs(weight - 400) < 1.5 && abs(opticalSize - minOpticalSize) < 0.75
        }
        return abs(read.weight - weight) < 1.5 && abs(read.opticalSize - opticalSize) < 0.75
    }

    /// Intern covers Latin (including Vietnamese). Anything else walks the system cascade.
    private static func fallbackCascade(size: CGFloat) -> [UIFontDescriptor] {
        let system = UIFont.systemFont(ofSize: size)
        let rest = (CTFontCopyDefaultCascadeListForLanguages(system as CTFont, nil) as? [UIFontDescriptor]) ?? []
        return [system.fontDescriptor] + rest
    }

    private static func instancePostScriptName(weight: CGFloat) -> String {
        let snapped = Int((min(maxWeight, max(minWeight, weight)) / 100).rounded()) * 100
        switch snapped {
        case 100: return "Intern-Thin"
        case 200: return "Intern-ExtraLight"
        case 300: return "Intern-Light"
        case 400: return "Intern"
        case 500: return "Intern-Medium"
        case 600: return "Intern-SemiBold"
        case 700: return "Intern-Bold"
        case 800: return "Intern-ExtraBold"
        default: return "Intern-Black"
        }
    }

    private static func weightValue(_ weight: UIFont.Weight) -> CGFloat {
        let mapped: CGFloat
        if weight == .ultraLight { mapped = 100 }
        else if weight == .thin { mapped = 200 }
        else if weight == .light { mapped = 300 }
        else if weight == .regular { mapped = 400 }
        else if weight == .medium { mapped = 500 }
        else if weight == .semibold { mapped = 600 }
        else if weight == .bold { mapped = 700 }
        else if weight == .heavy { mapped = 800 }
        else if weight == .black { mapped = 900 }
        else { mapped = 400 + weight.rawValue * 750 }
        return min(maxWeight, max(minWeight, mapped))
    }

    private static func axisTag(of key: Any) -> UInt32? {
        if let number = key as? NSNumber { return number.uint32Value }
        if let string = key as? String, string.utf8.count == 4 {
            return string.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }
        return nil
    }

    private static let variationAttribute = UIFontDescriptor.AttributeName(
        rawValue: kCTFontVariationAttribute as String
    )
    private static let cascadeAttribute = UIFontDescriptor.AttributeName(
        rawValue: kCTFontCascadeListAttribute as String
    )
    private static let singleStoryAFeature: [UIFontDescriptor.FeatureKey: Any] = [
        UIFontDescriptor.FeatureKey(rawValue: kCTFontOpenTypeFeatureTag as String): "cv11",
        UIFontDescriptor.FeatureKey(rawValue: kCTFontOpenTypeFeatureValue as String): 1,
    ]

    /// UIFont feature-key dictionaries did not change the shaped glyph on iOS 27.
    /// Apply `cv11` on the CTFont itself so text layout can still opt into it.
    /// Guide drawing does not depend on this: it paints glyph `a.1` by name.
    private static func applyingSingleStoryA(_ font: UIFont) -> UIFont {
        let settings: [[CFString: Any]] = [[
            kCTFontOpenTypeFeatureTag: "cv11",
            kCTFontOpenTypeFeatureValue: 1,
        ]]
        var attributes: [CFString: Any] = [
            kCTFontFeatureSettingsAttribute: settings,
        ]
        // Keep the weight and optical size already chosen. A feature-only
        // descriptor can otherwise drop the variation.
        if let variation = CTFontCopyVariation(font as CTFont) {
            attributes[kCTFontVariationAttribute] = variation
        }
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        let featured = CTFontCreateCopyWithAttributes(font as CTFont, font.pointSize, nil, descriptor)
        let result = featured as UIFont
        return isIntern(result) ? result : font
    }

    private static func registerIfNeeded() {
        if UIFont(name: postScriptName, size: 12) != nil { return }
        let bundles = [Bundle(for: FontBundleToken.self), Bundle.main]
        for bundle in bundles {
            guard let url = bundle.url(forResource: "Intern", withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            if UIFont(name: postScriptName, size: 12) != nil { return }
        }
    }
}

private final class FontBundleToken: NSObject {}

/// Kid-facing Intern text that follows Dynamic Type. Tracing glyphs stay on `LetterGuideFont`.
struct OokoKidFont: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var size: CGFloat
    var weight: UIFont.Weight = .bold
    var textStyle: Font.TextStyle = .body
    var singleStoryA = false

    func body(content: Content) -> some View {
        let traits = UITraitCollection(preferredContentSizeCategory: dynamicTypeSize.contentSizeCategory)
        content.font(OokoTypography.font(
            size: size,
            weight: weight,
            relativeTo: textStyle,
            compatibleWith: traits,
            singleStoryA: singleStoryA
        ))
    }
}

extension View {
    func ookoFont(
        _ size: CGFloat,
        weight: UIFont.Weight = .bold,
        relativeTo textStyle: Font.TextStyle = .body,
        singleStoryA: Bool = false
    ) -> some View {
        modifier(OokoKidFont(size: size, weight: weight, textStyle: textStyle, singleStoryA: singleStoryA))
    }
}

extension Font.TextStyle {
    /// UIKit’s text styles have `.title1`, not `.title`. SwiftUI’s `.title` is that style.
    var uiKit: UIFont.TextStyle {
        if self == .largeTitle { return .largeTitle }
        if self == .title { return .title1 }
        if self == .title2 { return .title2 }
        if self == .title3 { return .title3 }
        if self == .headline { return .headline }
        if self == .subheadline { return .subheadline }
        if self == .body { return .body }
        if self == .callout { return .callout }
        if self == .footnote { return .footnote }
        if self == .caption { return .caption1 }
        if self == .caption2 { return .caption2 }
        return .body
    }
}

extension DynamicTypeSize {
    var contentSizeCategory: UIContentSizeCategory {
        switch self {
        case .xSmall: .extraSmall
        case .small: .small
        case .medium: .medium
        case .large: .large
        case .xLarge: .extraLarge
        case .xxLarge: .extraExtraLarge
        case .xxxLarge: .extraExtraExtraLarge
        case .accessibility1: .accessibilityMedium
        case .accessibility2: .accessibilityLarge
        case .accessibility3: .accessibilityExtraLarge
        case .accessibility4: .accessibilityExtraExtraLarge
        case .accessibility5: .accessibilityExtraExtraExtraLarge
        @unknown default: .large
        }
    }
}
