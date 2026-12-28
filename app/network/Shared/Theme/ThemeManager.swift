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

    /// The theme a sheet's content draws with: the shared one with the
    /// sheet's surfaces (Theme.sheet), its page the raised color and its
    /// cards the page color under the light appearance, as the drawer's
    /// (owner, 2026-12-07, the light theme review: "Make sheets #E9EBEF with
    /// #DCDFE4 cards"). The sheet presentations (sheetOffTheFold, and through
    /// it signedInSheet) put it in their content's environment. Its
    /// Appearance setting is the shared one's: it shows the shared one's and
    /// hands a pick to it.
    static let sheet = ThemeManager(sheetOf: shared)

    // the manager a sheet's hands the Appearance setting to; nil for the
    // shared one
    private let appearanceSource: ThemeManager?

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
        appearanceSource = nil
        appearance = AppearanceMode(
            sdkAppearance: UserDefaults.standard.string(forKey: Self.appearanceMirrorKey)
        )
    }

    private init(sheetOf source: ThemeManager) {
        appearanceSource = source
        appearance = source.appearance
        currentTheme = Theme.sheet
        source.$appearance.assign(to: &$appearance)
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
        if let appearanceSource {
            appearanceSource.setAppearance(appearance)
            return
        }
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
        if let appearanceSource {
            appearanceSource.follow(localState: localState)
            return
        }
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
        if let appearanceSource {
            appearanceSource.applyAppearance()
            return
        }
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

private struct FloatingShadow: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    let dark: Color
    let darkRadius: CGFloat
    let darkX: CGFloat
    let darkY: CGFloat

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        content.shadow(
            color: isDark ? dark : ThemePalette.floatingShadowColor,
            radius: isDark ? darkRadius : 8,
            x: isDark ? darkX : 0,
            y: isDark ? darkY : 4
        )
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

    /// A floating surface's shadow, with its hairline (owner, 2026-12-07, the
    /// light theme review: "hairline plus a shadow of #101010 at 14%, blur 16,
    /// y 4"): under the light appearance #101010 at 14%, blur 16 (radius 8),
    /// 4 pt down; under the dark one the surface's own, as before.
    func floatingShadow(dark: Color, radius: CGFloat, x: CGFloat = 0, y: CGFloat) -> some View {
        modifier(FloatingShadow(dark: dark, darkRadius: radius, darkX: x, darkY: y))
    }

    /// Text over a dark image or illustration under the light appearance: a
    /// dark halo, four blurs of its glyphs, a tight black core and a softer
    /// glow, so its pink (ThemePalette.textOverImageColor) reads at 4.5:1 or
    /// more on every pixel within 1 pt of a letter, over each slide and over
    /// the page the words run onto: 7.8:1 at the least, measured by
    /// scripts/measure_carousel_halo.swift (the light theme review: the three
    /// blurs of radius 1, 2 and 4 left 3.2:1 on the page). Nothing under the
    /// dark appearance, where the text is white as it always was.
    func textOverImageHalo() -> some View {
        self
            .shadow(color: ThemePalette.textOverImageHaloCoreColor, radius: 0.5)
            .shadow(color: ThemePalette.textOverImageHaloCoreColor, radius: 1)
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

    /// A sheet's theme (ThemeManager.sheet): the standard one with the
    /// sheet's page and cards.
    static let sheet: Theme = {
        var theme = Theme.standard
        theme.backgroundColor = ThemePalette.sheetColor
        theme.tintedBackgroundBase = ThemePalette.sheetCardColor
        theme.panelColor = ThemePalette.sheetPanelColor
        return theme
    }()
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
    /// The connecting grid's dots of the providers still being checked, which
    /// the connect button's tap lays over the shape. The pale yellow #EFF7BB
    /// under the dark appearance; under the light one the gray #A9AEB6, 1.9:1
    /// on the #E9EBEF shape (owner, 2026-12-07, the light theme review: "the
    /// dots of providers still being checked become #A9AEB6").
    static let connectCheckingColor = Color(
        dark: Color(hex: 0xEFF7BB),
        light: Color(hex: 0xA9AEB6)
    )
    /// A provider the connection did not add: its dot on the connecting
    /// grid. A provider not added did not fail, so it is gray under both
    /// appearances: #6B7280 under the dark one (3.5:1 on the shape; it was
    /// the failed coral), #A9AEB6 under the light one (owner, 2026-12-07:
    /// ""not added" provider dots are grey #A9AEB6").
    static let connectNotAddedColor = Color(
        dark: Color(hex: 0x6B7280),
        light: Color(hex: 0xA9AEB6)
    )
    /// The connecting globe's lines, the connector art behind the grid: its
    /// own art under the dark appearance (drawn as it is, this value unused);
    /// under the light one the light gray #C9CCD1, where the page color read
    /// at 1.12:1 on the shape.
    static let connectGlobeLineColor = Color(
        dark: Color(hex: 0x101010),
        light: Color(hex: 0xC9CCD1)
    )
    /// The ring around each of the cover's circles: none under the dark
    /// appearance; under the light one 1 pt of #101010 at 24%, so the light
    /// yellow, light blue and green circles (1.06 to 1.10:1 on the white
    /// shape) keep their edge (owner, 2026-12-07).
    static let connectCoverRingColor = Color(
        dark: Color.clear,
        light: Color(hex: 0x101010, opacity: 0.24)
    )
    /// The hairline around the connect shape's outer edge: none under the
    /// dark appearance; under the light one the hairline, #101010 at 16%
    /// (borderBaseColor's light value, the drawer's), a light gray (#BBBEC2)
    /// on the #DCDFE4 page (owner, 2026-12-07: "i thought you were putting a
    /// light gray outline around the connect shape on the connect screen?").
    static let connectShapeOutlineColor = Color(
        dark: Color.clear,
        light: Color(hex: 0x101010, opacity: 0.16)
    )
    /// The connect shape under the pointer: a step up the ladder, #242424
    /// under the dark appearance and #F1F3F7 under the light one.
    static let connectShapeHoverColor = Color(
        dark: Color(hex: 0x242424),
        light: Color(hex: 0xF1F3F7)
    )
    /// The status icon while connecting: the catalog's yellow under the dark
    /// appearance (#E6EA23); under the light one #9C7000, 3.3:1 on the page.
    static let connectingStatusColor = Color(
        dark: Color(hex: 0xE6EA23),
        light: Color(hex: 0x9C7000)
    )
    /// The iOS drawer's handle: #C8C8C8 under the dark appearance (it was the
    /// system's secondary at 60%), #A9AEB6 under the light one.
    static let drawerHandleColor = Color(
        dark: Color(hex: 0xC8C8C8),
        light: Color(hex: 0xA9AEB6)
    )
    /// A sheet's page and its cards (ThemeManager.sheet), the drawer's order:
    /// under the dark appearance #151515 with #1C1C1C cards (the dark theme
    /// review: sheets were the page #101010); under the light one the raised
    /// #E9EBEF with #DCDFE4 cards (the light theme review).
    static let sheetColor = Color(
        dark: Color(hex: 0x151515),
        light: Color(hex: 0xE9EBEF)
    )
    static let sheetCardColor = Color(
        dark: Color(red: 0.11, green: 0.11, blue: 0.11),
        light: Color(hex: 0xDCDFE4)
    )
    /// A sheet's presentation background, behind its content: the sheet's
    /// page under both appearances, #151515 and #E9EBEF, where the system's
    /// own showed (white under the light appearance).
    static let sheetPresentationColor = Color(
        dark: Color(hex: 0x151515),
        light: Color(hex: 0xE9EBEF)
    )
    /// The app's own secondary button, white no more under the light
    /// appearance: #F1F3F7, the ladder's top step, with the hairline. White
    /// under the dark appearance, as before. (Sign-in buttons and wallet logo
    /// tiles keep their brands' white.)
    static let secondaryButtonColor = Color(
        dark: Color.white,
        light: Color(hex: 0xF1F3F7)
    )
    /// Its edge: the hairline under the light appearance, none under the
    /// dark one, as before.
    static let secondaryButtonBorderColor = Color(
        dark: Color.clear,
        light: Color(hex: 0x101010, opacity: 0.16)
    )
    /// A filled button under the pointer and pressed: darker under both
    /// appearances, never lighter under its white label. The dark button blue
    /// under #101010 at 8% and 12%, #0136CE and #0234C5 (white text 8.7:1 and
    /// 9.1:1); #2152E6 and #1A47CC under the light appearance (6.2:1 and
    /// 7.5:1).
    static let primaryHoverColor = Color(
        dark: Color(hex: 0x0136CE),
        light: Color(hex: 0x2152E6)
    )
    static let primaryPressedColor = Color(
        dark: Color(hex: 0x0234C5),
        light: Color(hex: 0x1A47CC)
    )
    /// The one focus ring, 2 pt with a 2 pt gap: #0039DE under the light
    /// appearance (6.0:1 on the page), #D6E6F4 under the dark one.
    static let focusRingColor = Color(
        dark: Color(hex: 0xD6E6F4),
        light: Color(hex: 0x0039DE)
    )
    /// The one snackbar: #1C1C1C with white text under the dark appearance
    /// (17.0:1; it was the navy #1A1460), #101010 with #E9EBEF text under the
    /// light one (15.9:1); both with the hairline.
    static let snackbarColor = Color(
        dark: Color(hex: 0x1C1C1C),
        light: Color(hex: 0x101010)
    )
    static let snackbarTextColor = Color(
        dark: Color.white,
        light: Color(hex: 0xE9EBEF)
    )
    /// The shadow under a floating surface (the drawer, the snackbar), with
    /// the hairline (borderBaseColor): #101010 at 14% under the light
    /// appearance, blur 16, 4 pt down (floatingShadow).
    static let floatingShadowColor = Color(hex: 0x101010, opacity: 0.14)
    /// A card on a raised surface, such as the connect drawer's cards: the
    /// raised color under the dark appearance, and under the light one the
    /// page's #DCDFE4, set into the lighter drawer.
    static let raisedCardColor = Color(
        dark: Color(red: 0.11, green: 0.11, blue: 0.11),
        light: Color(hex: 0xDCDFE4)
    )
    /// The drawer and the panes made from it, the sheets' color: #151515 under
    /// the dark appearance (the dark theme review: it was the raised color
    /// multiplied to #161616), a step below their #1C1C1C cards; the raised
    /// #E9EBEF under the light one, with #DCDFE4 cards.
    static let drawerColor = Color(
        dark: Color(hex: 0x151515),
        light: Color(hex: 0xE9EBEF)
    )
    /// White, light #101010 (14.2:1 on the page).
    /// A panel in a card: code, a quote, a result. On the page's card, and on
    /// a sheet's.
    static let panelColor = Color(
        dark: Color(hex: 0x2A2A2A),
        light: Color(hex: 0xDCDFE4)
    )
    static let sheetPanelColor = Color(
        dark: Color(hex: 0x2A2A2A),
        light: Color(hex: 0xE9EBEF)
    )
    /// A surface that is pressed: two steps up its ladder.
    static let pressedSurfaceColor = Color(
        dark: Color(hex: 0x2A2A2A),
        light: Color(hex: 0xF1F3F7)
    )
    /// What lies behind a sheet or a dialog of the app's own.
    static let scrimColor = Color(
        dark: Color.black.opacity(0.6),
        light: Color(hex: 0x101010, opacity: 0.32)
    )
    static let textColor = Color(
        dark: Color.white,
        light: Color(hex: 0x101010)
    )
    /// Secondary text and inactive icons: #989898 (6.6:1 on the page, 5.4:1
    /// on #242424), light #4A4D52 (6.4:1).
    static let textMutedColor = Color(
        dark: Color(hex: 0x989898),
        light: Color(hex: 0x4A4D52)
    )
    /// Faint text, placeholders and the icons that carry meaning: the
    /// secondary #989898 under the dark appearance (the dark theme review:
    /// #595959 read at 2.5:1 on a card), light #5C6066 (4.7:1).
    static let textFaintColor = Color(
        dark: Color(hex: 0x989898),
        light: Color(hex: 0x5C6066)
    )
    /// Decoration in the faint gray, where #595959 stays under the dark
    /// appearance: disabled content, tracks and dividers, the skeleton's
    /// shimmer, inactive page dots; light #5C6066 as before.
    static let faintDecorationColor = Color(
        dark: Color(hex: 0x5A5A5A),
        light: Color(hex: 0x5C6066)
    )
    /// Blue text and links: #638BFC under the dark appearance (6.0:1 on the
    /// page, 5.4:1 on a card), where #0039DE is a fill only; light #0039DE
    /// (6.0:1).
    static let accentTextColor = Color(
        dark: Color(hex: 0x638BFC),
        light: Color(hex: 0x0039DE)
    )
    /// The action blue as a mark: strokes, icons, ticks, the switch's ring and
    /// thumb, focus edges, progress rings. #638BFC under the dark appearance
    /// (5.4:1 on a card), the button blue #2A60FF under the light one.
    static let accentMarkColor = Color(
        dark: Color(hex: 0x638BFC),
        light: Color(hex: 0x2A60FF)
    )
    /// The action blue as a dot or a chart series: the idle status dot, the
    /// used-data and P2P series. #2A60FF under both appearances (3.8:1 on
    /// the page, 3.1:1 on #242424).
    static let accentDotColor = Color(
        dark: Color(hex: 0x2A60FF),
        light: Color(hex: 0x2A60FF)
    )
    /// The compute balance bar's first part, what is used of the storage the
    /// plan includes: the brand green #87FB67 under the dark appearance, light
    /// #185710. What is left of it is the dim green #1B8308 under both, so the
    /// two read as one piece.
    static let computeStorageColor = Color(
        dark: Color(hex: 0x87FB67),
        light: Color(hex: 0x185710)
    )
    static let computeStorageLeftColor = Color(hex: 0x1B8308)
    /// The compute balance bar's used part, a pink, so that nobody takes it
    /// for the transfer bar's blue: #ED8FFF under the dark appearance, light
    /// #C320D9.
    static let computeUsedColor = Color(
        dark: Color(hex: 0xED8FFF),
        light: Color(hex: 0xC320D9)
    )
    /// The compute balance bar's part that is set aside, an amber: #F5C242
    /// under the dark appearance, light #9C7000.
    static let computeSetAsideColor = Color(
        dark: Color(hex: 0xF5C242),
        light: Color(hex: 0x9C7000)
    )
    /// The circle a message's sender is drawn on, by the sdk's number for the
    /// sender: the brand's own light colors under both appearances, each with
    /// #101010 on it. Android's BurnerSenderFills.
    static let senderColors: [Color] = [
        Color(hex: 0x87FB67),
        Color(hex: 0xF5CEFF),
        Color(hex: 0xE9F37D),
        Color(hex: 0xFFCEC7),
        Color(hex: 0xA4C4F4),
        Color(hex: 0xB0FF97),
        Color(hex: 0xED8FFF),
        Color(hex: 0xE6EA23),
    ]
    /// Text on a blue tint: the info blue #D6E6F4 under the dark appearance
    /// (blue text read at 4.4:1 on its tint on a card), the blue text #0039DE
    /// under the light one.
    static let blueTintTextColor = Color(
        dark: Color(hex: 0xD6E6F4),
        light: Color(hex: 0x0039DE)
    )
    /// A label on a fill of the action blue (#0039DE dark, #2A60FF light):
    /// white under both appearances (8.0:1 and 5.0:1).
    static let onBlueFillTextColor = Color.white
    /// The full-width sign-in buttons, white in both themes with ink on them.
    static let loginPillColor = Color.white
    /// The text a person types in a field: #D3D3D3 under the dark appearance,
    /// a step under the labels' white; the text color under the light one.
    static let typedTextColor = Color(
        dark: Color(hex: 0xD3D3D3),
        light: Color(hex: 0x101010)
    )
    /// The coral, light #A0221A (5.7:1): the map's coral (#E5351D, 3.2:1)
    /// is for icons, and danger is mostly text.
    static let dangerColor = Color(
        dark: Color(hex: 0xFF6C58),
        light: Color(hex: 0xA0221A)
    )
    /// #101010 under both appearances.
    static let inkColor = Color(hex: 0x101010)
    /// #101010, light white (5.0:1 on the button blue).
    static let onAccentTextColor = Color(
        dark: Color(hex: 0x101010),
        light: Color.white
    )
    /// What is drawn on a person's picture or page is part of their file, so it
    /// is the same under both appearances: "#RRGGBB", as the file will have it.
    static func fileInkColor(_ hex: String) -> Color {
        Color(hex: UInt32(hex.dropFirst(), radix: 16) ?? 0x101010)
    }
    /// The paper that a name is drawn on, and the frame of a part of a picture.
    static let filePaperColor = Color.white
    /// Over what a cut leaves out, and in the place of what is blurred.
    static let fileVeilColor = Color.black.opacity(0.5)
    static let fileCoverColor = Color.gray
    /// The welcome and purchase cards' pale yellow (#EFF7BB, the dark
    /// UrLightYellow) under both appearances, under their dark ink.
    static let paleYellowCardColor = Color(hex: 0xEFF7BB)
    /// A wallet logo's white tile (#F8F8F8, the dark UrWhite) under both
    /// appearances.
    static let logoTileColor = Color(hex: 0xF8F8F8)
    /// The text field's warning mark: the one danger color #FF6C58 under the
    /// dark appearance (it was its art's #F8523B), light #B4280F (4.8:1).
    static let warningIconColor = Color(
        dark: Color(hex: 0xFF6C58),
        light: Color(hex: 0xB4280F)
    )
    /// The slow internet pill's and the kill switch notice's box: black,
    /// light the raised #E9EBEF, its amber the light amber (5.2:1).
    static let noticeBoxColor = Color(
        dark: Color.black,
        light: Color(hex: 0xE9EBEF)
    )
    /// The connect screen's mode pill (ConnectPillStack.swift): Quality's
    /// gem in the pink (the UrPink colorset, #ED8FFF, light #A417B4), and
    /// Speed's bolt in the brand green #87FB67, light the dim green #1B8308
    /// (3.7:1 on the page).
    static let connectPillQualityColor = Color.urPink
    static let connectPillSpeedColor = Color(
        dark: Color(hex: 0x87FB67),
        light: Color(hex: 0x1B8308)
    )
    /// The mode switch's toast, inverted against the page: #E9EBEF with
    /// #101010 words under the dark appearance, #1C1C1C with white words
    /// under the light one.
    static let connectPillToastColor = Color(
        dark: Color(hex: 0xE9EBEF),
        light: Color(hex: 0x1C1C1C)
    )
    static let connectPillToastTextColor = Color(
        dark: Color(hex: 0x101010),
        light: Color.white
    )
    /// The brand's light blue and green on a surface that stays dark under
    /// both appearances (the referral gold panel): the colorsets' dark values.
    static let lightBlueOnDarkColor = Color(hex: 0xD6E6F4)
    static let greenOnDarkColor = Color(hex: 0x87FB67)
    /// Gold text and marks on the page: the Pro gold and its light form, and
    /// the referral gold's light form, all #6A5100 under the light
    /// appearance (5.6:1). The golds themselves stay fixed, for the fills and
    /// glows.
    static let proGoldTextColor = Color(
        dark: introProGold,
        light: Color(hex: 0x6A5100)
    )
    static let proGoldLightTextColor = Color(
        dark: introProGoldLight,
        light: Color(hex: 0x6A5100)
    )
    static let referralGoldTextColor = Color(
        dark: Color.urReferralGoldLight,
        light: Color(hex: 0x6A5100)
    )
    /// The referral gold as an icon on the page, such as the payout key's
    /// crown notice: #F5B93C, light #6A5100.
    static let referralGoldIconColor = Color(
        dark: Color.urReferralGold,
        light: Color(hex: 0x6A5100)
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
    /// The halo's core, its two tightest blurs: black under the light
    /// appearance, none under the dark one.
    static let textOverImageHaloCoreColor = Color(
        dark: Color.clear,
        light: Color.black
    )
    /// A chip on a card, such as the Advanced row's: #2B2B2B, light the
    /// raised #E9EBEF, a step lighter than the card under both; its text the
    /// light blue (5.9:1).
    static let chipColor = Color(
        dark: Color(hex: 0x2B2B2B),
        light: Color(hex: 0xE9EBEF)
    )
    /// The hairline: white at 12%, light #101010 at 16% (1.4:1 on the
    /// page).
    static let borderBaseColor = Color(
        dark: Color(red: 1, green: 1, blue: 1, opacity: 0.12),
        light: Color(hex: 0x101010, opacity: 0.16)
    )
    /// White at 80%, light #101010 at 80%.
    static let borderStrongColor = Color(
        dark: Color(red: 1, green: 1, blue: 1, opacity: 0.8),
        light: Color(hex: 0x101010, opacity: 0.8)
    )
    /// A control's outline, and a field's resting edge: white at 35% (3.2:1 on
    /// the page), light #101010 at 35% (2.2:1).
    static let borderEmphasisColor = Color(
        dark: Color(red: 1, green: 1, blue: 1, opacity: 0.35),
        light: Color(hex: 0x101010, opacity: 0.35)
    )
}
