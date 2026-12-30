//
//  KitTokens.swift
//  URnetwork
//
//  The kit: the few parts the sidecar's screens are made of, the same in every
//  app (plan/UI-KIT.md). The names here are its measures. A screen writes no
//  size, radius, duration or color of its own: it takes a part, or a name from
//  this file or from the theme. The shipped screens do not read it.
//

import SwiftUI

/// The spacing: multiples of 4.
enum KitSpace {
    static let hairline: CGFloat = 1
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32

    /// from the pane's edge to its content, and from a card's edge to its text
    static let edge = l

    // the Mac is made for a pointer, as Windows and Linux are, and has their
    // sizes (DESIGN-UI "Sizes")
    #if os(macOS)
    /// the least a control takes
    static let target: CGFloat = 32
    /// a filled or outlined button's height
    static let button: CGFloat = 36
    /// a row's least height
    static let row: CGFloat = 48
    #else
    static let target: CGFloat = 44
    static let button: CGFloat = 48
    static let row: CGFloat = 56
    #endif

    /// a row's icon, and the most its avatar may be
    static let icon: CGFloat = 24
    static let avatar: CGFloat = 40
    /// the tab's icon on the empty side of its home
    static let emptyIcon: CGFloat = 48
    static let dot: CGFloat = 8
    /// the progress bar's thickness, and the gap between its segments
    static let track: CGFloat = 6
    static let segment: CGFloat = 2
    /// the least width of a pane that opens every group of a list
    static let widePane: CGFloat = 600

    /// what SwiftUI adds between the lines of running text, so that the
    /// brand face's own line height (1.2 of the size) comes to within 2 of
    /// the type table's (mmm/DESIGNSTYLE.md)
    static let leading: CGFloat = 3
    /// the same between lines of code, whose face is about 1.19 of its size
    #if os(macOS)
    static let codeLeading: CGFloat = 4
    #else
    static let codeLeading: CGFloat = 6
    #endif

    /// a dialog of the app's own: how wide, without and with a form or a
    /// list, and from its edge to its content
    static let dialog: CGFloat = 440
    static let dialogWide: CGFloat = 560
    #if os(macOS)
    static let dialogEdge = xl
    #else
    static let dialogEdge = l
    #endif

    static func gap(_ gap: KitGap) -> CGFloat {
        switch gap {
        case .none:
            return 0
        case .tight:
            return s
        case .block:
            return l
        case .section:
            return xl
        }
    }
}

enum KitRadius {
    /// cards, buttons and the cards of sheets
    static let group: CGFloat = 12
    /// what sits on a card: chips, a code block
    static let small: CGFloat = 8
}

/// The type, by its use. The faces and sizes are the shipped app's; each grows
/// with the person's text size.
extension Theme {
    /// a tab's first page, a sheet or a dialog
    var kitHeadingFont: Font { secondaryTitleFont }
    /// the one number a page is about, such as a balance
    var kitFigureFont: Font { titleCondensedFont }
    /// what a person reads and taps: a row's title, a message, an action
    var kitBodyFont: Font { bodyFont }
    /// what supports it: a second line, a section's name, a state, a note
    var kitDetailFont: Font { secondaryBodyFont }
    /// an unread row, and the name a page's text hangs on
    var kitBodyBoldFont: Font { bodyBoldFont }
    var kitDetailBoldFont: Font { secondaryBodyBoldFont }
    /// the least: a chip, a chart's labels
    var kitCaptionFont: Font {
        #if os(macOS)
        Font.custom("PPNeueMontreal-Regular", size: 11, relativeTo: .caption)
        #else
        Font.custom("PPNeueMontreal-Regular", size: 12, relativeTo: .caption)
        #endif
    }
    /// commands, paths and keys, to type or to copy
    /// The platform's monospace face at 15 on a phone and tablet and 13 on a
    /// Mac: the text styles of those sizes. KitTextFace.code is the same.
    var kitCodeFont: Font {
        #if os(macOS)
        .system(.body, design: .monospaced)
        #else
        .system(.subheadline, design: .monospaced)
        #endif
    }
    /// the words of a primary or a secondary button, as the shipped app's
    /// buttons have them, on a phone and on a Mac alike
    var kitButtonFont: Font { toolbarTitleFont }
    /// the chevron at a row's or a title's end, a mark and not text
    var kitChevronFont: Font { .footnote.weight(.semibold) }
}

/// How far a label may give way.
enum KitType {
    /// as far as a one-line label of the detail size shrinks before it is cut:
    /// to the caption's size, and no smaller
    #if os(macOS)
    static let detailLeastScale: CGFloat = 11.0 / 12.0
    #else
    static let detailLeastScale: CGFloat = 12.0 / 14.0
    #endif
}

extension View {
    /// The type of a page or a sheet for what names none of its own: the body
    /// face, and the lines' room.
    func kitType() -> some View {
        modifier(KitTypeModifier())
    }
}

private struct KitTypeModifier: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager

    func body(content: Content) -> some View {
        content
            .font(themeManager.currentTheme.kitBodyFont)
            .lineSpacing(KitSpace.leading)
    }
}

extension View {
    /// A dialog of the app's own, over its scrim: the sheet's fill, a hairline
    /// and a shadow, 12 round, 16 from the window's sides and 32 from its top
    /// and bottom.
    func kitDialog(width: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: KitRadius.group)
        return padding(KitSpace.dialogEdge)
            .background(ThemePalette.sheetColor, in: shape)
            .overlay(shape.strokeBorder(ThemePalette.borderBaseColor, lineWidth: KitSpace.hairline))
            .shadow(color: ThemePalette.floatingShadowColor, radius: KitSpace.s, y: KitSpace.xs)
            .padding(.horizontal, KitSpace.edge)
            .padding(.vertical, KitSpace.xxl)
            .frame(maxWidth: width + 2 * KitSpace.edge)
    }
}

/// The motion: only to explain a change of place, never on a refresh of data,
/// and none under Reduce Motion.
enum KitMotion {
    /// a pane, a sheet's step or a group that opens
    static func place(isReduced: Bool) -> Animation? {
        isReduced ? nil : .easeInOut(duration: 0.2)
    }

    /// half the busy dot's pulse
    static let pulseSeconds: Double = 0.85
}

/// What a mark or a chip says by its color, always beside the words that say
/// it too.
enum KitTone {
    case neutral
    case info
    case good
    case caution
    case danger

    /// as text, 4.5:1 on a card and on its own tint
    var textColor: Color {
        switch self {
        case .neutral:
            return ThemePalette.textMutedColor
        case .info:
            return ThemePalette.blueTintTextColor
        case .good:
            return KitColor.goodText
        case .caution:
            return .urAmber
        case .danger:
            return ThemePalette.dangerColor
        }
    }

    /// as a mark beside its words, 3:1 on a card and brighter than its text
    var markColor: Color {
        switch self {
        case .neutral:
            return ThemePalette.textFaintColor
        case .info:
            return KitColor.working
        case .good:
            return KitColor.good
        case .caution:
            return KitColor.caution
        case .danger:
            return KitColor.failed
        }
    }

    /// the fill under it
    var tint: Color {
        self == .info ? ThemePalette.accentMarkColor.opacity(0.14) : textColor.opacity(0.14)
    }
}

/// The colors of the kit's marks, by their meaning.
enum KitColor {
    static let working = ThemePalette.accentDotColor
    static let good = ThemePalette.connectAddedColor
    static let goodText = Color("UrGreen")
    static let caution = ThemePalette.connectingStatusColor
    static let failed = ThemePalette.connectFailedColor
    /// a selected row's fill, a step up from its card
    static let selected = ThemePalette.connectShapeHoverColor
    /// what can't be used now
    static let disabledOpacity = 0.38
    /// a filled danger button under the pointer and pressed: the ink over it
    static let hoverWash = 0.08
    static let pressedWash = 0.12
    /// what a wash darkens a blue part with
    static let darken = ThemePalette.controlDarkenColor
    /// a system control that is only touched, over the kit's drawing of it
    static let unseen = 0.02
    /// over a card: a message the person wrote, and one their agent did
    static let mine = Color("UrPink").opacity(0.14)
    static let agent = ThemePalette.accentMarkColor.opacity(0.14)
}

/// The sizes of the table, for a finger and for a pointer.
enum KitControlSize {
    #if os(macOS)
    static let switchWidth: CGFloat = 40
    static let switchHeight: CGFloat = 20
    static let switchThumb: CGFloat = 12
    static let box: CGFloat = 16
    static let check: CGFloat = 16
    static let sliderThumb: CGFloat = 16
    static let chip: CGFloat = 24
    #else
    static let switchWidth: CGFloat = 44
    static let switchHeight: CGFloat = 24
    static let switchThumb: CGFloat = 16
    static let box: CGFloat = 20
    static let check: CGFloat = 24
    static let sliderThumb: CGFloat = 20
    static let chip: CGFloat = 32
    #endif
    static let switchInset: CGFloat = 4
    static let boxRadius: CGFloat = 4
    static let boxEdge: CGFloat = 2
    static let sliderTrack: CGFloat = 4
    static let spinnerInline: CGFloat = 16
    static let spinnerAlone: CGFloat = 24
    static let spinnerLine: CGFloat = 2
    static let spinnerInset: CGFloat = 1
    /// how long a change is on its way before the switch gives way
    static let busyNanoseconds: UInt64 = 1_000_000_000
    /// the check in a box, and the one at a row's end
    static let boxCheckFont = Font.system(size: box * 0.6, weight: .bold)
    static let rowCheckFont = Font.system(size: check * 0.7, weight: .semibold)
}
