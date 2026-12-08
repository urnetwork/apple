//
//  ThemeManager.swift
//  network
//
//  Created by Stuart Kuentzel on 2024/11/20.
//

import Foundation
import SwiftUI
import URnetworkSdk
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The theme, and the Appearance setting that picks between its dark and
/// light values. One for the process (`shared`), injected into every window.
///
/// The sdk keeps the setting in the local state (LocalState.GetAppearance,
/// SetAppearance), across a sign-out and while signed out. The local state
/// reads and writes a file, and a write syncs it to disk under the lock the
/// sign-in shares, so both run on `storeQueue`, in order, never on the main
/// actor; what they read lands on the main actor. The local state is ready
/// only once the network space is up (`follow`), after the first frame, so
/// the last setting the sdk held is mirrored in the app's defaults
/// (`appearanceMirrorKey`) and read synchronously at start: the first frame
/// draws with it, on iOS through the window's preferredColorScheme and on the
/// Mac through the application's appearance (AppDelegate). The sdk stays the
/// source of truth: its read reconciles what shows and fixes the mirror, and
/// every pick writes both.
final class ThemeManager: ObservableObject {
    @Published var currentTheme: Theme = Theme.standard

    /// The Appearance setting: Dark, Light, or Auto (the system's). The
    /// mirror's until the local state is read, Dark without one: the app is
    /// dark by default, from a fresh install's first frame.
    @Published private(set) var appearance: AppearanceMode

    /// The defaults key of the setting's mirror: the sdk's form of the last
    /// setting the sdk held (AppearanceMode.sdkAppearance).
    static let appearanceMirrorKey = "appearanceMirror"

    static let shared = ThemeManager()

    // the local state the setting is read from and written to, and its
    // change listener; nil before the first network space and without one
    private var localState: SdkLocalState?
    private var appearanceSub: SdkSubProtocol?
    // advanced by each pick and each local state followed: a read shows what
    // it read only when nothing newer happened since it started
    private var appearanceRevision = 0
    // the picks whose writes have not finished: the listener reports this
    // process's own writes, in order, and an earlier pick's report must not
    // undo a later pick
    private var pendingWriteCount = 0
    private let storeQueue = DispatchQueue(label: "network.ur.appearance")

    private init() {
        appearance = AppearanceMode(
            sdkAppearance: UserDefaults.standard.string(forKey: Self.appearanceMirrorKey)
        )
    }

    /// Mirrors a setting the sdk holds, or is about to, for the next start's
    /// first frame.
    private func mirror(_ appearance: AppearanceMode) {
        UserDefaults.standard.set(appearance.sdkAppearance, forKey: Self.appearanceMirrorKey)
    }

    /// The user's pick in Settings: applied to the app at once, and kept by
    /// the sdk.
    @MainActor
    func setAppearance(_ appearance: AppearanceMode) {
        guard self.appearance != appearance else {
            return
        }
        appearanceRevision += 1
        self.appearance = appearance
        applyAppearance()
        mirror(appearance)
        guard let localState else {
            return
        }
        pendingWriteCount += 1
        let value = appearance.sdkAppearance
        storeQueue.async { [weak self] in
            do {
                try localState.setAppearance(value)
            } catch {
                print("[theme] appearance not saved: \(error)")
            }
            DispatchQueue.main.async {
                self?.pendingWriteCount -= 1
            }
        }
    }

    /// Follows the local state of the network space in use: reads its
    /// setting, and every change it reports. A new space (a server switch)
    /// reads its own; none keeps what shows.
    @MainActor
    func follow(localState: SdkLocalState?) {
        if localState === self.localState {
            return
        }
        appearanceSub?.close()
        appearanceSub = nil
        self.localState = localState
        appearanceRevision += 1
        guard let localState else {
            return
        }
        appearanceSub = localState.add(AppearanceChangeListener { [weak self] value in
            DispatchQueue.main.async {
                self?.showStored(AppearanceMode(sdkAppearance: value), from: localState, revision: nil)
            }
        })
        let revision = appearanceRevision
        storeQueue.async { [weak self] in
            let value = AppearanceMode(sdkAppearance: localState.getAppearance())
            DispatchQueue.main.async {
                self?.showStored(value, from: localState, revision: revision)
            }
        }
    }

    /// Shows a setting the local state holds: only the followed one's, not
    /// while a pick's write is on its way, and a read only when nothing
    /// newer happened since it started. The mirror takes it either way, so
    /// a mirror that differs from the sdk is fixed.
    @MainActor
    private func showStored(_ appearance: AppearanceMode, from localState: SdkLocalState, revision: Int?) {
        guard localState === self.localState, pendingWriteCount == 0 else {
            return
        }
        if let revision, revision != appearanceRevision {
            return
        }
        mirror(appearance)
        guard self.appearance != appearance else {
            return
        }
        self.appearance = appearance
        applyAppearance()
    }

    /// Applies the setting to the whole app. On iOS every window of every
    /// scene takes the style, so sheets, alerts and popovers do too; the
    /// root view's preferredColorScheme (followsAppearance) covers a window
    /// before its first frame. On the Mac the application takes the
    /// appearance, which every window, sheet, alert and menu inherits, the
    /// menu bar extra's included. Auto leaves both to the system.
    @MainActor
    func applyAppearance() {
        #if os(iOS)
        let style: UIUserInterfaceStyle
        switch appearance {
        case .dark:
            style = .dark
        case .light:
            style = .light
        case .auto:
            style = .unspecified
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else {
                continue
            }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
        #elseif os(macOS)
        switch appearance {
        case .dark:
            NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        case .light:
            NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case .auto:
            NSApplication.shared.appearance = nil
        }
        #endif
    }
}

/// The Appearance setting's choices.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case dark
    case light
    case auto

    var id: String { rawValue }

    /// The sdk's appearance: Dark for anything that is not Light or Auto, as
    /// the sdk reads a missing or unknown record. Dark is the default (owner,
    /// 2026-12-07: "The default app should be dark mode"), so a fresh install,
    /// with no setting and no mirror, draws dark from its first frame.
    init(sdkAppearance: String?) {
        switch sdkAppearance ?? SdkAppearanceDark {
        case SdkAppearanceLight:
            self = .light
        case SdkAppearanceAuto:
            self = .auto
        default:
            self = .dark
        }
    }

    /// The sdk's form of the choice.
    var sdkAppearance: String {
        switch self {
        case .dark:
            return SdkAppearanceDark
        case .light:
            return SdkAppearanceLight
        case .auto:
            return SdkAppearanceAuto
        }
    }

    /// The color scheme a window prefers: none for Auto, which follows the
    /// system.
    var colorScheme: ColorScheme? {
        switch self {
        case .dark:
            return .dark
        case .light:
            return .light
        case .auto:
            return nil
        }
    }
}

/// The local state's appearance listener: called on the writer's thread with
/// the new setting, each time this process saves a change.
private class AppearanceChangeListener: NSObject, SdkAppearanceChangeListenerProtocol {

    private let callback: @Sendable (String?) -> Void

    init(callback: @escaping @Sendable (String?) -> Void) {
        self.callback = callback
    }

    func appearanceChanged(_ appearance: String?) {
        callback(appearance)
    }
}

extension View {

    /// The root of a window follows the Appearance setting: the color scheme
    /// SwiftUI gives the window from its first frame (iOS), and the setting
    /// applied app wide at launch and on every change (ThemeManager).
    func followsAppearance(_ themeManager: ThemeManager) -> some View {
        modifier(FollowsAppearance(themeManager: themeManager))
    }
}

private struct FollowsAppearance: ViewModifier {
    @ObservedObject var themeManager: ThemeManager

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            // the Mac takes it from the application's appearance alone: a
            // window's own appearance would outlive a switch back to Auto
            .preferredColorScheme(themeManager.appearance.colorScheme)
            #endif
            .onAppear {
                themeManager.applyAppearance()
            }
            .onChange(of: themeManager.appearance) { _ in
                themeManager.applyAppearance()
            }
    }
}

extension View {

    /// Text over a dark image or illustration under the light appearance: a
    /// dark halo, three blurs of its glyphs, so its pink
    /// (ThemePalette.textOverImageColor) reads at 4.5:1 or more over the
    /// image's light parts. Nothing under the dark appearance, where the text
    /// is white as it always was.
    func textOverImageHalo() -> some View {
        self
            .shadow(color: ThemePalette.textOverImageHaloColor, radius: 1)
            .shadow(color: ThemePalette.textOverImageHaloColor, radius: 2)
            .shadow(color: ThemePalette.textOverImageHaloColor, radius: 4)
    }
}

extension Theme {

    /// The app's one theme. Its colors adapt to the appearance: the asset
    /// catalog's (UrBlack the page, #101010, light #DCDFE4; UrElectricBlue
    /// the button blue, #0039DE, light #2A60FF) carry both values themselves,
    /// the rest are ThemePalette's.
    #if os(iOS)
    static let standard = Theme(
        backgroundColor: Color("UrBlack"),
        tintedBackgroundBase: ThemePalette.raisedColor,

        accentColor: Color("UrElectricBlue"),
        accentTextColor: ThemePalette.accentTextColor,
        dangerColor: ThemePalette.dangerColor,

        textColor: ThemePalette.textColor,
        inverseTextColor: ThemePalette.inkColor,
        onAccentTextColor: ThemePalette.onAccentTextColor,
        textMutedColor: ThemePalette.textMutedColor,
        textFaintColor: ThemePalette.textFaintColor,

        borderBaseColor: ThemePalette.borderBaseColor,
        borderStrongColor: ThemePalette.borderStrongColor,
        borderEmphasisColor: ThemePalette.borderEmphasisColor,

        titleFont: Font.custom("ABCGravity-Extended", size: 32),
        titleCondensedFont: Font.custom("ABCGravity-ExtraCondensed", size: 32),
        secondaryTitleFont: Font.custom("ABCGravity-Extended", size: 24),

        bodyFont: Font.custom("PPNeueMontreal-Regular", size: 16),
        bodyFontLarge: Font.custom("PP NeueBit", size: 28).bold(),
        secondaryBodyFont: Font.custom("PPNeueMontreal-Regular", size: 14),
        toolbarTitleFont: Font.custom("PP NeueBit", size: 24)
    )
    #elseif os(macOS)
    static let standard = Theme(
        backgroundColor: Color("UrBlack"),
        tintedBackgroundBase: ThemePalette.raisedColor,

        accentColor: Color("UrElectricBlue"),
        accentTextColor: ThemePalette.accentTextColor,
        dangerColor: ThemePalette.dangerColor,

        textColor: ThemePalette.textColor,
        inverseTextColor: ThemePalette.inkColor,
        onAccentTextColor: ThemePalette.onAccentTextColor,
        textMutedColor: ThemePalette.textMutedColor,
        textFaintColor: ThemePalette.textFaintColor,

        borderBaseColor: ThemePalette.borderBaseColor,
        borderStrongColor: ThemePalette.borderStrongColor,
        borderEmphasisColor: ThemePalette.borderEmphasisColor,

        titleFont: Font.custom("ABCGravity-Extended", size: 32),
        titleCondensedFont: Font.custom("ABCGravity-ExtraCondensed", size: 32),
        secondaryTitleFont: Font.custom("ABCGravity-Extended", size: 24),

        bodyFont: Font.custom("PPNeueMontreal-Regular", size: 14),
        bodyFontLarge: Font.custom("PP NeueBit", size: 28).bold(),
        secondaryBodyFont: Font.custom("PPNeueMontreal-Regular", size: 12),
        toolbarTitleFont: Font.custom("PP NeueBit", size: 24)
    )
    #endif
}

/// The theme's colors and the app's other adaptive colors, each with its dark
/// value, the dark-only app's, and its light value from the dim column of the
/// dark to light color map (owner, 2026-12-07), or, where the map has none,
/// derived to read at 4.5:1 for text and 3:1 for icons on the light page
/// (#DCDFE4).
enum ThemePalette {

    /// Raised surfaces: cards on the page, the connect shape, the drawer.
    /// #1C1C1C, light #E9EBEF.
    static let raisedColor = Color(
        dark: Color(red: 0.11, green: 0.11, blue: 0.11),
        light: Color(hex: 0xE9EBEF)
    )
    /// The connect screen's shape, behind the connect button: the raised
    /// color under the dark appearance, and under the light one the raised
    /// #E9EBEF, a white shape on the #DCDFE4 page (owner, 2026-12-07:
    /// "actually use a white connector shape, and use the dimmer dot
    /// colors"). #101010 text on it reads at 15.9:1. The button's ring gap is
    /// drawn in it.
    static let connectShapeColor = Color(
        dark: Color(red: 0.11, green: 0.11, blue: 0.11),
        light: Color(hex: 0xE9EBEF)
    )
    /// The disconnected connect button inside the shape: its pulse, ring and
    /// circle. The electric blue #0039DE under the dark appearance; under the
    /// light one the light connect circle #2A60FF, 4.2:1 on the shape.
    static let connectCircleColor = Color(
        dark: Color(hex: 0x0039DE),
        light: Color(hex: 0x2A60FF)
    )
    /// A provider added to the connection: its dot on the connecting grid,
    /// and the status icon beside "Connected to N providers" under the shape,
    /// one role so the two cannot drift (owner, 2026-12-07: the green dot
    /// next to "connected to N providers" "should match the dot color in the
    /// connector shape, dim green"). The brand green #87FB67 under the dark
    /// appearance; under the light one the dim green #1B8308, 4.1:1 on the
    /// shape and 3.7:1 on the page.
    static let connectAddedColor = Color(
        dark: Color(hex: 0x87FB67),
        light: Color(hex: 0x1B8308)
    )
    /// A provider that failed its evaluation or was not added: its dot on the
    /// connecting grid. The coral #FF6C58 under the dark appearance; under the
    /// light one the dim red #E5351D, 3.6:1 on the shape.
    static let connectFailedColor = Color(
        dark: Color(hex: 0xFF6C58),
        light: Color(hex: 0xE5351D)
    )
    /// The cover: the connected globe's circles, which settle over the button
    /// once connected. The brand's own colors, the dark appearance's values,
    /// under both appearances (owner, 2026-12-07: "only the cover colors
    /// should remain the undimmed brand colors"): coral, green, light blue,
    /// light yellow, and the accent pink in the display P3 of the
    /// AccentColor's dark value.
    static let connectCoverColors: [Color] = [
        Color(hex: 0xFF6C58),
        Color(hex: 0x87FB67),
        Color(hex: 0xD6E6F4),
        Color(hex: 0xEFF7BB),
        Color(.displayP3, red: 0xED / 255.0, green: 0x8F / 255.0, blue: 1),
    ]
    /// The connecting globe's grid: its providers still being evaluated, the
    /// dots the connect button's tap lays over the shape. The pale yellow
    /// #EFF7BB under the dark appearance; under the light one the light gray
    /// #C9CCD1, a grid that reads on the #E9EBEF shape without weighing on it
    /// (owner, 2026-12-07: "should be a lighter colour, like a light grey").
    static let connectGridColor = Color(
        dark: Color(hex: 0xEFF7BB),
        light: Color(hex: 0xC9CCD1)
    )
    /// A card on a raised surface, such as the connect drawer's cards: the
    /// raised color under the dark appearance, and under the light one the
    /// page's #DCDFE4, set into the lighter drawer.
    static let raisedCardColor = Color(
        dark: Color(red: 0.11, green: 0.11, blue: 0.11),
        light: Color(hex: 0xDCDFE4)
    )
    /// Under the dark appearance the drawer and the panes made from it are
    /// the raised color multiplied by this, a step darker than their cards;
    /// under the light appearance they are the raised color itself.
    static let drawerMultiplyColor = Color(
        dark: Color(white: 0.8),
        light: Color(white: 1)
    )
    /// White, light #101010 (14.2:1 on the page).
    static let textColor = Color(
        dark: Color.white,
        light: Color(hex: 0x101010)
    )
    /// #999999, light #4A4D52 (6.4:1).
    static let textMutedColor = Color(
        dark: Color(red: 0.6, green: 0.6, blue: 0.6),
        light: Color(hex: 0x4A4D52)
    )
    /// #595959, light #5E6268 (4.6:1).
    static let textFaintColor = Color(
        dark: Color(red: 0.35, green: 0.35, blue: 0.35),
        light: Color(hex: 0x5E6268)
    )
    /// The electric blue, light #1F4FE6 (4.7:1), the button blue darkened
    /// for text.
    static let accentTextColor = Color(
        dark: Color(hex: 0x0039DE),
        light: Color(hex: 0x1F4FE6)
    )
    /// The coral, light #B4280F (4.8:1): the map's coral (#E5351D, 3.2:1)
    /// is for icons, and danger is mostly text.
    static let dangerColor = Color(
        dark: Color(hex: 0xFF6C58),
        light: Color(hex: 0xB4280F)
    )
    /// #101010 under both appearances.
    static let inkColor = Color(hex: 0x101010)
    /// #101010, light white (5.0:1 on the button blue).
    static let onAccentTextColor = Color(
        dark: Color(hex: 0x101010),
        light: Color.white
    )
    /// The welcome and purchase cards' pale yellow (#EFF7BB, the dark
    /// UrLightYellow) under both appearances, under their dark ink.
    static let paleYellowCardColor = Color(hex: 0xEFF7BB)
    /// A wallet logo's white tile (#F8F8F8, the dark UrWhite) under both
    /// appearances.
    static let logoTileColor = Color(hex: 0xF8F8F8)
    /// The text field's warning mark: its art's #F8523B, light #B4280F
    /// (4.8:1), the danger color's.
    static let warningIconColor = Color(
        dark: Color(hex: 0xF8523B),
        light: Color(hex: 0xB4280F)
    )
    /// The slow internet pill's and the kill switch notice's box: black,
    /// light the raised #E9EBEF, its amber the light amber (5.2:1).
    static let noticeBoxColor = Color(
        dark: Color.black,
        light: Color(hex: 0xE9EBEF)
    )
    /// The brand's light blue and green on a surface that stays dark under
    /// both appearances (the referral gold panel): the colorsets' dark values.
    static let lightBlueOnDarkColor = Color(hex: 0xD6E6F4)
    static let greenOnDarkColor = Color(hex: 0x87FB67)
    /// Gold text and marks on the page: the Pro gold and its light form, and
    /// the referral gold's light form, all #7A5A00 under the light
    /// appearance (4.8:1). The golds themselves stay fixed, for the fills and
    /// glows.
    static let proGoldTextColor = Color(
        dark: introProGold,
        light: Color(hex: 0x7A5A00)
    )
    static let proGoldLightTextColor = Color(
        dark: introProGoldLight,
        light: Color(hex: 0x7A5A00)
    )
    static let referralGoldTextColor = Color(
        dark: Color.urReferralGoldLight,
        light: Color(hex: 0x7A5A00)
    )
    /// The referral gold as an icon on the page, such as the payout key's
    /// crown notice: #F5B93C, light #7A5A00.
    static let referralGoldIconColor = Color(
        dark: Color.urReferralGold,
        light: Color(hex: 0x7A5A00)
    )
    /// Text over a dark image or illustration, such as the sign-in screen's
    /// carousel: white under the dark appearance, and under the light one
    /// the pink #ED8FFF, never the theme's dark text (owner, 2026-12-07: "if
    /// there was white text and it is over a dark image, use pink not
    /// black"). The image stays dark under both appearances.
    static let textOverImageColor = Color(
        dark: Color.white,
        light: Color(hex: 0xED8FFF)
    )
    /// The halo behind that text (textOverImageHalo): none under the dark
    /// appearance; under the light one black at 90%, which darkens what lies
    /// under the pink enough for 4.5:1 over the illustrations' light parts
    /// and over the page where a line runs past the image.
    static let textOverImageHaloColor = Color(
        dark: Color.clear,
        light: Color.black.opacity(0.9)
    )
    /// A chip on a card, such as the Advanced row's: #2B2B2B, light the
    /// raised #E9EBEF, a step lighter than the card under both; its text the
    /// light blue (5.9:1).
    static let chipColor = Color(
        dark: Color(hex: 0x2B2B2B),
        light: Color(hex: 0xE9EBEF)
    )
    /// White at 12%, light #101010 at 12%.
    static let borderBaseColor = Color(
        dark: Color(red: 1, green: 1, blue: 1, opacity: 0.12),
        light: Color(hex: 0x101010, opacity: 0.12)
    )
    /// White at 80%, light #101010 at 80%.
    static let borderStrongColor = Color(
        dark: Color(red: 1, green: 1, blue: 1, opacity: 0.8),
        light: Color(hex: 0x101010, opacity: 0.8)
    )
    /// White at 24%, light #101010 at 24%.
    static let borderEmphasisColor = Color(
        dark: Color(red: 1, green: 1, blue: 1, opacity: 0.24),
        light: Color(hex: 0x101010, opacity: 0.24)
    )
}
