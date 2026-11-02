import SwiftUI

/// Soft Reef tokens — canonical MVP palette + layout/motion.
/// Prefer Soft Reef names in new UI. Legacy aliases (`ink`, `ocean`, …) map
/// here so older call sites keep compiling until screens are fully migrated.
enum OokoTheme {
    // MARK: Soft Reef — color

    /// Primary kid-facing background wash.
    static let pool = Color(red: 0xDD / 255, green: 0xF4 / 255, blue: 0xFF / 255)
    static let poolDeep = Color(red: 0xB7 / 255, green: 0xE0 / 255, blue: 0xF2 / 255)
    /// Cards and neutral surfaces.
    static let foam = Color(red: 0xFF / 255, green: 0xFD / 255, blue: 0xF7 / 255)
    static let foamDeep = Color(red: 0xE8 / 255, green: 0xE2 / 255, blue: 0xD4 / 255)
    /// Primary text and dark controls.
    static let reefInk = Color(red: 0x17 / 255, green: 0x32 / 255, blue: 0x4D / 255)
    /// Brand / Ooko-owned moments.
    static let ookoPurple = Color(red: 0x9A / 255, green: 0x65 / 255, blue: 0xD6 / 255)
    /// Purple depth edge and white-text purple surfaces.
    static let deepPurple = Color(red: 0x74 / 255, green: 0x45 / 255, blue: 0xB0 / 255)
    /// Camera and primary creation.
    static let coral = Color(red: 0xFF / 255, green: 0x78 / 255, blue: 0x6F / 255)
    static let coralDeep = Color(red: 0xD9 / 255, green: 0x5A / 255, blue: 0x55 / 255)
    /// Photos and collection.
    static let aqua = Color(red: 0x49 / 255, green: 0xC8 / 255, blue: 0xD0 / 255)
    static let aquaDeep = Color(red: 0x26 / 255, green: 0x9F / 255, blue: 0xA8 / 255)
    /// Draw home tile — warm wood paint-palette tan.
    static let paletteWood = Color(red: 0xE4 / 255, green: 0xC4 / 255, blue: 0x96 / 255)
    static let paletteWoodDeep = Color(red: 0xC4 / 255, green: 0x9A / 255, blue: 0x68 / 255)
    /// Dark brown for the Draw brush on wood.
    static let paletteInk = Color(red: 0x4A / 255, green: 0x2E / 255, blue: 0x1A / 255)
    /// Stories / celebration (when that activity exists).
    static let sun = Color(red: 0xFF / 255, green: 0xC8 / 255, blue: 0x57 / 255)
    static let sunDeep = Color(red: 0xD8 / 255, green: 0x9D / 255, blue: 0x2C / 255)
    /// Save and success.
    static let kelp = Color(red: 0x55 / 255, green: 0xBE / 255, blue: 0x73 / 255)
    static let kelpDeep = Color(red: 0x37 / 255, green: 0x98 / 255, blue: 0x55 / 255)
    /// Letters “start over” — classic pink eraser.
    static let eraserPink = Color(red: 0xFF / 255, green: 0x9E / 255, blue: 0xB5 / 255)
    static let eraserPinkDeep = Color(red: 0xE0 / 255, green: 0x6F / 255, blue: 0x8C / 255)
    /// Destructive (Draw trash, parent purge).
    static let danger = Color(red: 0xB9 / 255, green: 0x38 / 255, blue: 0x48 / 255)
    static let dangerDeep = Color(red: 0x8E / 255, green: 0x28 / 255, blue: 0x36 / 255)
    /// Secondary / helper text.
    static let muted = Color(red: 0x5A / 255, green: 0x6D / 255, blue: 0x7D / 255)
    /// Soft dividers.
    static let line = Color(red: 0xC7 / 255, green: 0xDD / 255, blue: 0xE8 / 255)
    /// Dark gray control deck under the viewfinder (iPhone Duo laptop posture).
    static let cameraDeck = Color(red: 0x2B / 255, green: 0x2E / 255, blue: 0x33 / 255)

    // MARK: Soft Reef — home sky (peach → water)

    static let homeHorizon = Color(red: 0xFA / 255, green: 0xD1 / 255, blue: 0xBD / 255)
    static let homeMist = Color(red: 0xC7 / 255, green: 0xE0 / 255, blue: 0xF5 / 255)
    static let homeWater = Color(red: 0x9E / 255, green: 0xD1 / 255, blue: 0xF2 / 255)

    // MARK: Soft Reef — talk water (full-bleed blue for Ooko chat)

    static let talkShallow = Color(red: 0xB5 / 255, green: 0xE6 / 255, blue: 0xF8 / 255)
    static let talkMid = Color(red: 0x4E / 255, green: 0xB4 / 255, blue: 0xE0 / 255)
    static let talkDeep = Color(red: 0x2A / 255, green: 0x6F / 255, blue: 0xA8 / 255)

    // MARK: Soft Reef — layout

    /// Outer screen inset for kid surfaces (~20pt).
    static let screenMargin: CGFloat = 20
    /// Gap between home activity tiles.
    static let gridGap: CGFloat = 20
    /// Continuous corner radius for toy tiles.
    static let tileRadius: CGFloat = 30
    /// Minimum interactive target for kid controls.
    static let minTarget: CGFloat = 60
    /// Round Back / Close toy circle on every kid screen — above `minTarget`.
    static let backButtonSize: CGFloat = 64
    /// Chevron / X glyph inside the back circle.
    static let backIconSize: CGFloat = 22
    /// Big chrome circles on the iPhone Duo laptop-posture deck.
    static let laptopButtonSize: CGFloat = 76
    /// Plastic “lip” thickness under toy tiles.
    static let toyDepth: CGFloat = 5

    /// Cap home tiles so iPad (esp. landscape) doesn’t force scrolling.
    static let homeTileMaxPhone: CGFloat = 168
    static let homeTileMaxPadPortrait: CGFloat = 148
    static let homeTileMaxPadLandscape: CGFloat = 112

    // MARK: Soft Reef — motion

    static let pressScale: CGFloat = 0.96
    static let pressOffsetY: CGFloat = 3.5
    static let pressDuration: TimeInterval = 0.09

    // MARK: Legacy aliases (prefer Soft Reef names above)

    static let ink = reefInk
    static let ocean = aqua
    static let deepOcean = reefInk
    static let sand = foam
}

/// Placeholder face for empty / setup states until those screens use Rive.
struct OokoFace: View {
    var size: CGFloat = 96

    var body: some View {
        Text("🐙")
            .font(.system(size: size * 0.72))
            .frame(width: size, height: size)
            .background(OokoTheme.foam, in: Circle())
            .overlay {
                Circle().stroke(OokoTheme.ookoPurple.opacity(0.35), lineWidth: 2)
            }
            .accessibilityLabel("Ooko the octopus")
    }
}
