//
//  AdaptiveColor.swift
//  URnetwork
//
//  A color with a value for each appearance. The app follows the Appearance
//  setting (Dark, Light, or Auto: the system's), so each app color carries
//  its dark value, unchanged from the dark-only app, and its light value from
//  the dark to light color map, the dim column (owner, 2026-12-07). Only
//  colors change between the two: no layout, shape or size.
//
//  The colors here are dynamic: SwiftUI, UIKit and AppKit resolve them with
//  the appearance of the view drawing them, so a change of setting redraws
//  with the other value without rebuilding anything. The asset catalog's
//  brand colors (UrBlack, UrWhite, UrGreen, ...) adapt the same way, from
//  their any and dark entries; the colors made in code use these.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension Color {

    /// `dark` under the dark appearance, `light` under the light one. Both
    /// are fixed colors.
    init(dark: Color, light: Color) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor(dark: UIColor(dark), light: UIColor(light)))
        #elseif canImport(AppKit)
        self.init(nsColor: NSColor(dark: NSColor(dark), light: NSColor(light)))
        #endif
    }
}

#if canImport(UIKit)
extension UIColor {

    /// `dark` under the dark interface style, `light` otherwise: a trait
    /// collection without a style (a resolution outside any view) reads
    /// light, as the system's own dynamic colors do.
    convenience init(dark: UIColor, light: UIColor) {
        self.init(dynamicProvider: { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}
#elseif canImport(AppKit)
extension NSColor {

    /// `dark` under a dark appearance (dark aqua and its vibrant and high
    /// contrast forms), `light` otherwise.
    convenience init(dark: NSColor, light: NSColor) {
        self.init(name: nil, dynamicProvider: { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}
#endif
