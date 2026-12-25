//
//  ProviderUtils.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/12.
//

import Foundation
import URnetworkSdk
import SwiftUI

func getProviderColor(_ provider: SdkConnectLocation) -> Color {
    return themedDataColor(hex: SdkGetColorHex(
        provider.locationType == SdkLocationTypeCountry ? provider.countryCode : provider.connectLocationId?.string()
    ))
}

func getProviderColor(locationType: String, countryCode: String, id: String?) -> Color {
    return themedDataColor(hex: SdkGetColorHex(
        locationType == SdkLocationTypeCountry ? countryCode : id
    ))
}

// MARK: - data colors
//
// A data color, a location's from the sdk (SdkGetColorHex), as the theme draws
// it as text, an icon or a mark on its page, sheets and cards. The light
// appearance lowers its lightness (HSL), 2% at a time, until it reads at 3:1,
// an icon's and a mark's, on both the page #DCDFE4 and the raised #E9EBEF (the
// light theme review: 50 of the sdk's 67 country colors read under 3:1 there,
// United States' #BAC5B3 at 1.34:1). The dark appearance raises it the same
// way until it reads at 3:1 on both cards, #1C1C1C and #242424 (the dark theme
// review: Germany's #663F46 read at 1.92:1). Android's rule (DataColors.kt),
// so the apps adjust a color alike. Deterministic, and each color's result is
// kept.

/// The least contrast a data color has on the light surfaces.
let dataColorMinimumContrast = 3.0
/// The lightness (HSL) each darkening step takes.
let dataColorLightnessStep = 0.02
/// The light surfaces a data color is drawn on: the page and raised.
let dataColorLightSurfaces = [0xDCDFE4, 0xE9EBEF]
/// The dark cards a data color is drawn on, at rest and hovered.
let dataColorDarkSurfaces = [0x1C1C1C, 0x242424]

/// `hex`, the sdk's color, lightened for the dark cards under the dark
/// appearance and darkened for the light surfaces under the light one.
func themedDataColor(hex: String) -> Color {
    let rgb = dataColorRGB(hex)
    let light = DataColorCache.shared.darkenedForLight(rgb)
    let dark = DataColorCache.shared.lightenedForDark(rgb)
    func color(_ value: Int) -> Color {
        Color(
            .sRGB,
            red: Double(value >> 16 & 0xFF) / 255,
            green: Double(value >> 8 & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
    return Color(dark: color(dark), light: color(light))
}

/// The 0xRRGGBB of a hex color as Color(hex:) reads it: RGB, RRGGBB or
/// AARRGGBB (its alpha dropped); 0 for anything else.
func dataColorRGB(_ hex: String) -> Int {
    let digits = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    var value: UInt64 = 0
    guard Scanner(string: digits).scanHexInt64(&value) else {
        return 0
    }
    switch digits.count {
    case 3:
        let r = Int(value >> 8 & 0xF) * 17
        let g = Int(value >> 4 & 0xF) * 17
        let b = Int(value & 0xF) * 17
        return r << 16 | g << 8 | b
    case 6, 8:
        return Int(value & 0xFFFFFF)
    default:
        return 0
    }
}

/// `rgb` (0xRRGGBB) with its lightness lowered until it reads at 3:1 on both
/// light surfaces; black, the last step, passes on both. Pure.
func dataColorDarkenedForLight(_ rgb: Int) -> Int {
    func passes(_ candidate: Int) -> Bool {
        dataColorLightSurfaces.allSatisfy { surface in
            dataColorMinimumContrast <= dataColorContrast(candidate, surface)
        }
    }
    if passes(rgb) {
        return rgb
    }
    var (h, s, l) = dataColorHSL(rgb)
    var candidate = rgb
    while !passes(candidate) && 0 < l {
        l = max(0, l - dataColorLightnessStep)
        candidate = dataColorRGB(h: h, s: s, l: l)
    }
    return candidate
}

/// `rgb` (0xRRGGBB) with its lightness raised until it reads at 3:1 on both
/// dark cards; white, the last step, passes on both. Pure.
func dataColorLightenedForDark(_ rgb: Int) -> Int {
    func passes(_ candidate: Int) -> Bool {
        dataColorDarkSurfaces.allSatisfy { surface in
            dataColorMinimumContrast <= dataColorContrast(candidate, surface)
        }
    }
    if passes(rgb) {
        return rgb
    }
    var (h, s, l) = dataColorHSL(rgb)
    var candidate = rgb
    while !passes(candidate) && l < 1 {
        l = min(1, l + dataColorLightnessStep)
        candidate = dataColorRGB(h: h, s: s, l: l)
    }
    return candidate
}

/// The WCAG 2.x contrast of two opaque colors (0xRRGGBB).
func dataColorContrast(_ a: Int, _ b: Int) -> Double {
    let la = dataColorLuminance(a)
    let lb = dataColorLuminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}

/// The WCAG 2.x relative luminance of an opaque color (0xRRGGBB).
func dataColorLuminance(_ rgb: Int) -> Double {
    func linear(_ channel: Int) -> Double {
        let c = Double(channel) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(rgb >> 16 & 0xFF) + 0.7152 * linear(rgb >> 8 & 0xFF) + 0.0722 * linear(rgb & 0xFF)
}

/// HSL of an opaque color, as Android's ColorUtils.RGBToHSL: hue in degrees,
/// saturation and lightness in 0...1.
func dataColorHSL(_ rgb: Int) -> (h: Double, s: Double, l: Double) {
    let r = Double(rgb >> 16 & 0xFF) / 255
    let g = Double(rgb >> 8 & 0xFF) / 255
    let b = Double(rgb & 0xFF) / 255
    let maxC = max(r, g, b)
    let minC = min(r, g, b)
    let delta = maxC - minC
    let l = (maxC + minC) / 2
    var h = 0.0
    var s = 0.0
    if maxC != minC {
        if maxC == r {
            h = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
        } else if maxC == g {
            h = (b - r) / delta + 2
        } else {
            h = (r - g) / delta + 4
        }
        s = delta / (1 - abs(2 * l - 1))
    }
    h = (h * 60).truncatingRemainder(dividingBy: 360)
    if h < 0 {
        h += 360
    }
    return (min(max(h, 0), 360), min(max(s, 0), 1), min(max(l, 0), 1))
}

/// The opaque color (0xRRGGBB) of an HSL, as Android's ColorUtils.HSLToColor.
func dataColorRGB(h: Double, s: Double, l: Double) -> Int {
    let c = (1 - abs(2 * l - 1)) * s
    let m = l - 0.5 * c
    let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
    let (r, g, b): (Double, Double, Double)
    switch Int(h) / 60 {
    case 0: (r, g, b) = (c + m, x + m, m)
    case 1: (r, g, b) = (x + m, c + m, m)
    case 2: (r, g, b) = (m, c + m, x + m)
    case 3: (r, g, b) = (m, x + m, c + m)
    case 4: (r, g, b) = (x + m, m, c + m)
    default: (r, g, b) = (c + m, m, x + m)
    }
    func channel(_ v: Double) -> Int {
        min(max(Int((255 * v).rounded()), 0), 255)
    }
    return channel(r) << 16 | channel(g) << 8 | channel(b)
}

/// Each data color's darkened form, kept: there are as many as the sdk has
/// location colors.
private final class DataColorCache {

    static let shared = DataColorCache()

    private let lock = NSLock()
    private var darkened: [Int: Int] = [:]
    private var lightened: [Int: Int] = [:]

    func darkenedForLight(_ rgb: Int) -> Int {
        lock.lock()
        defer { lock.unlock() }
        if let kept = darkened[rgb] {
            return kept
        }
        let result = dataColorDarkenedForLight(rgb)
        darkened[rgb] = result
        return result
    }

    func lightenedForDark(_ rgb: Int) -> Int {
        lock.lock()
        defer { lock.unlock() }
        if let kept = lightened[rgb] {
            return kept
        }
        let result = dataColorLightenedForDark(rgb)
        lightened[rgb] = result
        return result
    }
}

/// The name the location list (and the connect screen's selected location)
/// shows. A country reads in the app's language: the platform's name for its
/// code, the lookup the connection region screens use (connectionRegionName),
/// so both name a country alike. The server's English name stays the fallback,
/// for a code the platform does not name and for every region, city, group and
/// device, which the platform cannot name.
func locationDisplayName(_ location: SdkConnectLocation, locale: Locale = .current) -> String {
    locationDisplayName(
        isCountry: location.locationType == SdkLocationTypeCountry,
        countryCode: location.countryCode,
        serverName: location.name,
        locale: locale
    )
}

/// Pure, for tests.
func locationDisplayName(isCountry: Bool, countryCode: String, serverName: String, locale: Locale = .current) -> String {
    guard isCountry else {
        return serverName
    }
    let name = shownCountryName(countryCode, locale: locale)
    return name.isEmpty ? serverName : name
}

/// The platform's name for a two letter country code in the app's language,
/// or "" for a code it does not name. The location list (locationDisplayName)
/// and the sdk's location searches (LocationListCountryNamer) name a country
/// with this one lookup.
func shownCountryName(_ countryCode: String, locale: Locale = .current) -> String {
    let code = countryCode.uppercased()
    guard code.count == 2,
          let name = locale.localizedString(forRegionCode: code),
          !name.isEmpty, name.uppercased() != code else {
        return ""
    }
    return name
}

/// The app's names for countries, which the sdk's location searches match
/// beside the server's English names (SdkSetCountryNamer): the lookup the
/// location list names a country with, so a search finds a country by the
/// name the list shows. It reads the current locale on each call; the sdk
/// calls it from its own threads.
final class LocationListCountryNamer: NSObject, SdkCountryNamerProtocol {
    func countryName(_ countryCode: String?) -> String {
        shownCountryName(countryCode ?? "")
    }
}
