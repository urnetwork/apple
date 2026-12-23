//
//  BurnerSecret.swift
//  URnetwork
//
//  A password, a one-time code or a login's notes, while it shows. It is
//  asked of the controller as it is drawn and kept nowhere but on the screen.
//

import SwiftUI
import URnetworkSdk

/// A secret on a card, with its Copy, marked as one.
struct BurnerSecretText: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    /// a password's own order, whatever is in it; notes as they were written
    var isCode = true

    #if os(iOS)
    @State private var isCaptured = false
    #else
    private let isCaptured = false
    #endif

    /// the same for every secret, so it says nothing of the one it stands for
    private static let mask = "••••••••"

    var body: some View {
        HStack(spacing: KitSpace.s) {
            Text(verbatim: isCaptured ? Self.mask : isCode ? burnerAddress(text) : text)
                .font(isCode ? themeManager.currentTheme.kitCodeFont : themeManager.currentTheme.kitBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .privacySensitive()
            KitButton(
                action: KitAction(label: String(localized: "Copy")) { KitCopy.copy(text, isSecret: true) },
                weight: .text
            )
        }
        .padding(.leading, KitSpace.edge)
        // Copy's own padding is part of the edge, so its word ends where a
        // row's does
        .padding(.trailing, KitSpace.edge - KitSpace.s)
        .padding(.vertical, KitSpace.xs)
        #if os(iOS)
        // not in a recording or on a mirrored screen, as the payout key
        .onAppear { isCaptured = UIScreen.main.isCaptured }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
            isCaptured = UIScreen.main.isCaptured
        }
        #elseif os(macOS)
        .background(BittensorKeyWindowPrivacy())
        #endif
    }
}

enum BurnerSecretWords {
    /// Why this device can't show or make one. On the Mac `ur` holds the
    /// logins, and hands none over yet.
    static var unavailable: String {
        #if os(macOS)
        return sidecarText("ur_unsupported")
        #else
        return sidecarText("sidecar_state_unavailable")
        #endif
    }

    /// Why the logins can't be read on this device.
    static func vault(_ errorId: String) -> String {
        errorId == SdkSidecarMailErrorNotConsented
            ? sidecarText("burner_logins_not_consented")
            : sidecarText("burner_logins_failed")
    }
}
