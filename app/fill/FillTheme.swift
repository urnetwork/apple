//
//  FillTheme.swift
//  URnetworkFill
//
//  The few colours of the app's palette that the extension's pages need,
//  restated: the app's ThemePalette needs the whole sdk, which the extension
//  has no memory for. The values are ThemePalette's and the asset catalog's
//  (UrElectricBlue, AccentColor). Everything else is the system's own controls.
//

import SwiftUI

enum FillTheme {
    /// ThemePalette.textMutedColor
    static let textMutedColor = Color(dark: color(0x989898), light: color(0x4A4D52))
    /// ThemePalette.dangerColor
    static let dangerColor = Color(dark: color(0xFF6C58), light: color(0xA0221A))
    /// the app's accent: icons, and buttons without a ground
    static let accentColor = Color(dark: color(0xED8FFF), light: color(0xA417B4))
    /// a filled button's ground, under white
    static let buttonColor = Color(dark: color(0x0039DE), light: color(0x2A60FF))

    /// `0xRRGGBB`
    private static func color(_ hex: UInt32) -> Color {
        Color(
            .sRGB,
            red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255
        )
    }
}
