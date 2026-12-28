//
//  Theme.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/20.
//

import SwiftUI

/// The app's colors and fonts. Every color has a dark value and a light one
/// and resolves to the appearance it is drawn in (AdaptiveColor.swift); the
/// Appearance setting picks the appearance (ThemeManager).
struct Theme {
    /// The page: every screen's background. In a sheet (Theme.sheet) the
    /// sheet's, the raised color under the light appearance.
    var backgroundColor: Color
    /// A raised surface on the page: cards, the connect drawer. In a sheet
    /// the sheet's cards, the page color under the light appearance.
    var tintedBackgroundBase: Color
    /// A panel in such a card: code, a quote, a result.
    var panelColor: Color = ThemePalette.panelColor

    /// The button blue: filled buttons, toggles, strokes and icons.
    let accentColor: Color
    /// Text in the accent blue: under the light appearance a darker blue than
    /// the buttons', which reads at 4.5:1 on the page.
    let accentTextColor: Color
    let dangerColor: Color

    let textColor: Color
    /// Ink on a fixed bright fill, such as a white sign-in button or the pale
    /// yellow welcome card: dark under both appearances.
    let inverseTextColor: Color
    /// Ink on a fill in the accent or a brand color, which darkens under the
    /// light appearance: dark under the dark appearance, white under the light.
    let onAccentTextColor: Color
    let textMutedColor: Color
    let textFaintColor: Color

    let borderBaseColor: Color
    let borderStrongColor: Color
    let borderEmphasisColor: Color

    let titleCondensedFont: Font
    let secondaryTitleFont: Font
    let bodyFont: Font
    /// Body and Detail in Bold, the one step up
    let bodyBoldFont: Font
    let secondaryBodyBoldFont: Font
    let secondaryBodyFont: Font
    let toolbarTitleFont: Font
}
