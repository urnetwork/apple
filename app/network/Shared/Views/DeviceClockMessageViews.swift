//
//  DeviceClockMessageViews.swift
//  URnetwork
//

import SwiftUI

/**
 * The device clock message (DeviceClockMessage): "This device's clock is
 * {duration} ahead. Turn on setting the date and time automatically, then
 * connect again." Prominent in place of the "Can't reach URnetwork" prompt,
 * with a close; quieter in the connect drawer while connected. A tap opens the
 * date and time settings where the platform allows it, the app's page in
 * Settings on iPhone and iPad (DeviceClockSettings).
 */
struct DeviceClockMessageBanner: View {

    @EnvironmentObject var themeManager: ThemeManager
    let style: DeviceClockMessageStyle
    let skewMillis: Int64
    // the prominent message's close
    var dismiss: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top) {
            Button(action: DeviceClockSettings.open) {
                HStack(alignment: .top, spacing: KitSpace.s) {
                    Image(systemName: "clock.badge.exclamationmark")
                        .foregroundColor(.urAmber)
                    Text(DeviceClockMessageText.message(skewMillis: skewMillis))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(style == .prominent
                      ? themeManager.currentTheme.bodyFont
                      : themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(style == .prominent
                                 ? themeManager.currentTheme.textColor
                                 : themeManager.currentTheme.textMutedColor)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Open Settings"))
            .accessibilityIdentifier(style == .prominent
                                     ? "acceptance.deviceClock.prominent"
                                     : "acceptance.deviceClock.banner")

            Spacer(minLength: KitSpace.s)

            if let dismiss {
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .padding(KitSpace.xs)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(String(localized: "Close"))
                .accessibilityLabel("Close")
                .accessibilityIdentifier("acceptance.deviceClock.close")
            }
        }
        .padding(style == .prominent ? 12 : 10)
        .background(style == .prominent
                    ? themeManager.currentTheme.tintedBackgroundBase
                    : Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: KitRadius.small)
                .strokeBorder(Color.urAmber.opacity(style == .prominent ? 0.6 : 0.3), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: KitRadius.small))
    }
}

/// The connect drawer's quieter device clock banner: shows while connected and
/// the sdk says the clock is wrong (DeviceClockMessageStyle.banner).
struct DeviceClockConnectedBanner: View {

    @ObservedObject var message: DeviceClockMessage = .shared

    var body: some View {
        if message.state.style == .banner {
            DeviceClockMessageBanner(style: .banner, skewMillis: message.state.skewMillis)
        }
    }
}
