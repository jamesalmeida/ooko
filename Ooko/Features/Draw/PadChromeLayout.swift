import SwiftUI

/// Where the paper and the round controls go in Draw and Letters.
///
/// Both apps lay out with this, so a child finds every control in the same
/// place in both:
/// - **Back** sits on the paper's top-left corner.
/// - **Check** is in the bottom-right corner and is the biggest button.
/// - **Eraser** is right next to Check.
/// - The app's own **chooser** (My Drawings in Draw, the letter pill in Letters)
///   is at the other end of the same line of controls.
///
/// The line of controls turns with the screen so the paper keeps the long side:
/// - `row`: taller than wide. A row between the paper and the PencilKit tray.
/// - `rail`: wider than tall. A column right of the paper; the tray floats
///   under the paper.
/// - `deck`: iPhone Duo half-folded like a laptop. The paper stands on the top
///   half; the controls lie on the bottom half, above the tray.
///
/// Nothing is ever placed where the tray may be: it floats centered on the
/// screen, and its width changes with the device and iOS version.
struct PadChromeLayout: Equatable {
    enum Arrangement: Equatable {
        case row
        case rail
        case deck
    }

    /// The app's own control at the far end of the line.
    enum Chooser: Equatable {
        /// A round button the size of the Eraser (My Drawings).
        case button
        /// A text pill (the letter pill), which needs more width than a button.
        case pill
    }

    enum SlotAlignment: Equatable {
        case leading
        case center
    }

    let arrangement: Arrangement
    let paper: CGRect

    let backCenter: CGPoint
    let backSize: CGFloat

    /// Space for the chooser, and which side of it the chooser hugs.
    let chooserSlot: CGRect
    let chooserAlignment: SlotAlignment

    /// Eraser (and a round chooser).
    let buttonSize: CGFloat
    let eraserCenter: CGPoint

    let checkSize: CGFloat
    let checkCenter: CGPoint

    // MARK: - Fixed measures

    /// Paper's leading margin.
    static let margin: CGFloat = 16
    static let paperTop: CGFloat = 12
    /// How far the notepad sheets peek out under and right of the paper.
    static let stackPeek: CGFloat = 10
    /// Back's inset from the paper's corner.
    static let cornerInset: CGFloat = 14
    /// Gap between neighbouring controls.
    static let spacing: CGFloat = 12
    /// Gap between the controls and the paper or tray.
    static let gap: CGFloat = 8
    /// The rail is at least this wide in both apps, so the letter pill fits and
    /// Draw's buttons sit where Letters' do.
    static let railWidthCompact: CGFloat = 132
    static let railWidthRegular: CGFloat = 150
    /// Check on the laptop deck is up to twice the 76pt deck button.
    static let largestDeckCheck: CGFloat = 2 * OokoTheme.laptopButtonSize

    // MARK: - Init

    /// - Parameters:
    ///   - size: the view's size. Inside the safe area, except half-folded
    ///     (`isLaptop`), where the view covers the whole screen.
    ///   - safeArea: the screen's safe area.
    ///   - trayInset: how far the tray's top edge is above the safe area's bottom.
    ///   - trayWidth: the widest the floating tray gets on this device.
    ///   - isRegular: regular width and height (iPad, iPhone Duo's inner display).
    init(
        size: CGSize,
        safeArea: EdgeInsets,
        trayInset: CGFloat,
        trayWidth: CGFloat,
        controls: KidControlSize,
        isRegular: Bool,
        isLaptop: Bool,
        chooser: Chooser,
        backSize: CGFloat? = nil
    ) {
        let lip = OokoTheme.toyDepth
        let button = controls.standard
        let back = backSize ?? controls.back

        if isLaptop {
            arrangement = .deck
            // Top (standing) half only; the stack peeks out above the hinge.
            paper = CGRect(
                x: 20,
                y: 20,
                width: max(120, size.width - 50),
                height: max(120, size.height / 2 - 42)
            )

            let edge: CGFloat = 24
            let deckButton = max(OokoTheme.laptopButtonSize, button)
            let deckTop = size.height / 2 + edge
            let deckBottom = size.height - safeArea.bottom - trayInset - 16
            self.backSize = deckButton
            buttonSize = deckButton

            let topRowY = deckTop + deckButton / 2
            backCenter = CGPoint(x: edge + deckButton / 2, y: topRowY)

            // Eraser above Check, both on the right. Nothing else reaches this
            // column, so the pair may use the deck's whole height.
            let room = deckBottom - deckTop - (deckButton + lip + Self.spacing) - lip
            let check = max(deckButton, min(Self.largestDeckCheck, room))
            checkSize = check
            checkCenter = CGPoint(
                x: size.width - edge - 12 - check / 2,
                y: deckBottom - lip - check / 2
            )
            eraserCenter = CGPoint(
                x: size.width - edge - deckButton / 2,
                y: checkCenter.y - check / 2 - Self.spacing - lip - deckButton / 2
            )

            // The chooser shares the top row with Back, and stops short of the
            // Eraser's column.
            let slotLeft = edge + deckButton + 20
            let slotRight = size.width - edge - deckButton - 20
            chooserSlot = CGRect(
                x: slotLeft,
                y: deckTop,
                width: max(deckButton, slotRight - slotLeft),
                height: deckButton
            )
            // The pill is centered on the screen; a button sits beside Back.
            chooserAlignment = chooser == .pill ? .center : .leading
            return
        }

        let trayTop = size.height - trayInset
        buttonSize = button

        if size.width > size.height {
            arrangement = .rail
            // Keep clear of rounded corners and the camera housing on a phone;
            // on big screens the side safe area is an empty strip with the
            // status bar hidden, and the rail may use it.
            let screenMargin = isRegular ? Self.margin : max(Self.margin, safeArea.trailing)
            let right = size.width + safeArea.trailing - screenMargin
            let check = controls.primary
            let railWidth = max(check, isRegular ? Self.railWidthRegular : Self.railWidthCompact)
            let railMidX = right - railWidth / 2
            checkSize = check

            let paperRight = right - railWidth - Self.spacing - Self.stackPeek
            paper = CGRect(
                x: Self.margin,
                y: Self.paperTop,
                width: max(120, paperRight - Self.margin),
                height: max(120, trayTop - Self.paperTop - Self.stackPeek - Self.gap)
            )

            // The rail runs down past the tray's band when the tray, centered
            // on the screen, cannot reach it. Otherwise it stops above the tray.
            let screenMidX = (size.width + safeArea.leading + safeArea.trailing) / 2 - safeArea.leading
            let trayRight = screenMidX + trayWidth / 2 + Self.gap
            let railLeft = railMidX - max(check, button) / 2
            let railBottom = trayRight <= railLeft
                ? size.height - Self.gap
                : trayTop - Self.gap

            checkCenter = CGPoint(x: railMidX, y: railBottom - lip - check / 2)
            eraserCenter = CGPoint(
                x: railMidX,
                y: checkCenter.y - check / 2 - Self.spacing - lip - button / 2
            )
            chooserSlot = CGRect(
                x: right - railWidth,
                y: Self.paperTop,
                width: railWidth,
                height: button
            )
            chooserAlignment = .center
        } else {
            arrangement = .row
            let paperWidth = max(120, size.width - Self.margin - Self.stackPeek - 12)
            // On a narrow screen Check gives way so all three still fit.
            let rowRoom = paperWidth - 2 * Self.spacing - 2 * button
            let check = max(button, min(controls.primary, rowRoom))
            checkSize = check

            let rowHeight = check + lip
            let paperBottom = trayTop - Self.gap - rowHeight - Self.gap - Self.stackPeek
            paper = CGRect(
                x: Self.margin,
                y: Self.paperTop,
                width: paperWidth,
                height: max(120, paperBottom - Self.paperTop)
            )

            let rowMidY = paper.maxY + Self.stackPeek + Self.gap + check / 2
            checkCenter = CGPoint(x: paper.maxX - check / 2, y: rowMidY)
            eraserCenter = CGPoint(
                x: checkCenter.x - check / 2 - Self.spacing - button / 2,
                y: rowMidY
            )
            let slotRight = eraserCenter.x - button / 2 - Self.spacing
            chooserSlot = CGRect(
                x: paper.minX,
                y: rowMidY - check / 2,
                width: max(button, slotRight - paper.minX),
                height: check
            )
            chooserAlignment = .leading
        }

        self.backSize = back
        backCenter = CGPoint(
            x: paper.minX + Self.cornerInset + back / 2,
            y: paper.minY + Self.cornerInset + back / 2
        )
    }
}

extension View {
    /// Places a chooser (a button or the letter pill) in its slot.
    func placed(in slot: CGRect, alignment: PadChromeLayout.SlotAlignment) -> some View {
        frame(
            width: slot.width,
            height: slot.height,
            alignment: alignment == .leading ? .leading : .center
        )
        .position(x: slot.midX, y: slot.midY)
    }
}
