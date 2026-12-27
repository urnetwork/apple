//
//  DeviceClockMessage.swift
//  URnetwork
//

import Foundation
import SwiftUI
import URnetworkSdk
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/**
 * The device clock message (owner 2026-12-18, "Server-clock offset + tell the
 * user"; sdk device_clock.go). connect measures the device's clock against
 * URnetwork's and judges signed deadlines on URnetwork's, so a device whose
 * clock is hours off still connects; other checks and other apps still fail
 * for it, so the app says so, and how to fix it. The sdk owns the state; the
 * app only draws it:
 *
 *   - on a stall: a window whose diagnosis turns to device-clock-wrong
 *     (SdkDeviceClockWrongOnStall, once per turn) shows the message
 *     prominently, where the "Can't reach URnetwork" prompt shows. The sdk
 *     raises no can't-reach prompt for that diagnosis (SdkCantReachOnStall is
 *     false for it), so the connection region picker never opens: no region
 *     helps a wrong clock;
 *   - while connected: WindowStatus.DeviceClockWrong shows the same message
 *     as a quieter banner in the connect drawer;
 *   - while a sidecar is open and has measured it, one line above every tab
 *     says it (DeviceClockBar), and Connect says nothing more.
 *
 * How far off is WindowStatus.DeviceClockSkewMillis, to the minute, positive
 * when the device is ahead.
 */

/// What the app reads of a window report (SdkWindowStatus): the diagnosis,
/// for the can't-reach and device clock rules, and the device clock measure.
struct WindowReport: Equatable {
    var stallReason = ""
    var deviceClockWrong = false
    var deviceClockSkewMillis: Int64 = 0

    init(stallReason: String = "", deviceClockWrong: Bool = false, deviceClockSkewMillis: Int64 = 0) {
        self.stallReason = stallReason
        self.deviceClockWrong = deviceClockWrong
        self.deviceClockSkewMillis = deviceClockSkewMillis
    }

    init(_ windowStatus: SdkWindowStatus?) {
        self.init(
            stallReason: windowStatus?.stallReason ?? "",
            deviceClockWrong: windowStatus?.deviceClockWrong ?? false,
            deviceClockSkewMillis: windowStatus?.deviceClockSkewMillis ?? 0
        )
    }
}

/// How the message shows.
enum DeviceClockMessageStyle: Equatable {
    /// in place of the "Can't reach URnetwork" prompt, at the top of the app
    case prominent
    /// the connect drawer's quieter banner, while connected
    case banner
}

/**
 * Whether and how the device clock message shows, from the window reports and
 * the connection, as the sdk gives them.
 *
 * The prominent message comes with a turn of the diagnosis to
 * device-clock-wrong and goes when the diagnosis turns to anything else
 * (which the end of the connection does too) or the user closes it, as the
 * can't-reach prompt that a diagnosis raised does (CantReachPromptState). The
 * banner shows while connected and the sdk says the clock is wrong.
 */
struct DeviceClockMessageState: Equatable {

    // raised by a turn to device-clock-wrong
    private(set) var prominent = false
    // the latest report's measure
    private(set) var deviceClockWrong = false
    private(set) var skewMillis: Int64 = 0
    private var connected = false
    // what the open sidecar measured, nil for a right clock and without one
    private(set) var sidecarSkewMillis: Int64?

    /// What the open sidecar measured, nil for a right clock or none.
    mutating func noteSidecar(skewMillis: Int64?) {
        sidecarSkewMillis = skewMillis
    }

    /// A window report, with the diagnosis the report before it had.
    mutating func noteWindow(previousStallReason: String, report: WindowReport) {
        deviceClockWrong = report.deviceClockWrong
        skewMillis = report.deviceClockSkewMillis
        if SdkDeviceClockWrongOnStall(previousStallReason, report.stallReason) {
            prominent = true
        } else if prominent && !SdkDeviceClockWrongOnStall("", report.stallReason) {
            // the diagnosis turned away: no turn to it from nothing
            prominent = false
        }
    }

    /// The connection, as it is now.
    mutating func noteConnection(connected: Bool) {
        self.connected = connected
    }

    /// The user closed the prominent message.
    mutating func dismiss() {
        prominent = false
    }

    /// How the message shows now; nil when it does not.
    var style: DeviceClockMessageStyle? {
        guard sidecarSkewMillis == nil else {
            // the line above every tab says it
            return nil
        }
        if prominent {
            return .prominent
        }
        if connected && deviceClockWrong {
            return .banner
        }
        return nil
    }
}

/// The app-wide device clock message. ConnectViewModel reports the device's
/// window reports and the connection; the views draw `state`.
@MainActor
final class DeviceClockMessage: ObservableObject {

    static let shared = DeviceClockMessage()

    @Published private(set) var state = DeviceClockMessageState()

    /// A window report, with the diagnosis the report before it had. Returns
    /// whether it raised the prominent message (a turn to device-clock-wrong).
    @discardableResult
    func report(previousStallReason: String, _ report: WindowReport) -> Bool {
        update { $0.noteWindow(previousStallReason: previousStallReason, report: report) }
        return SdkDeviceClockWrongOnStall(previousStallReason, report.stallReason)
    }

    /// The connection, as it is now.
    func noteConnection(connected: Bool) {
        update { $0.noteConnection(connected: connected) }
    }

    /// What the open sidecar measured, nil for a right clock or none.
    func noteSidecar(skewMillis: Int64?) {
        update { $0.noteSidecar(skewMillis: skewMillis) }
    }

    /// The user closed the prominent message.
    func dismiss() {
        update { $0.dismiss() }
    }

    // publishes only a change
    private func update(_ change: (inout DeviceClockMessageState) -> Void) {
        var next = state
        change(&next)
        if next != state {
            state = next
        }
    }
}

/// The message's words: localizations keys device_clock_ahead and
/// device_clock_behind, with {duration} in the platform's own words.
enum DeviceClockMessageText {

    /// The language the app's words are in, so the duration reads in the
    /// sentence's language (a device language the app has no words for
    /// shows the English sentence, and an English duration with it).
    static var messageLocale: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
    }

    /// |skewMillis| by DateComponentsFormatter in full words, at most its two
    /// largest units that are not zero ("8 hours", "1 hour, 12 minutes",
    /// "55 years, 11 months", "2 days, 3 minutes"; owner 2026-12-19, "Two
    /// largest units"). The sdk rounds the skew to the minute, so there are
    /// no seconds.
    static func duration(skewMillis: Int64, locale: Locale = DeviceClockMessageText.messageLocale) -> String {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        // whole days and hours, whatever daylight saving does in between
        calendar.timeZone = TimeZone(identifier: "UTC") ?? calendar.timeZone
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.year, .month, .day, .hour, .minute]
        formatter.maximumUnitCount = 2
        let seconds = TimeInterval(skewMillis.magnitude) / 1000
        // the formatter rounds the last unit it shows (55 years, 11 months and
        // 16 days read "55 years, 12 months", and 1 day, 23 hours and 45
        // minutes "1 day, 24 hours"), so the units under the two largest go
        // first and the two show as they are
        let now = Date()
        var components = calendar.dateComponents(Set(durationUnits), from: now, to: now.addingTimeInterval(seconds))
        var shown = 0
        for unit in durationUnits {
            guard let value = components.value(for: unit), value != 0 else {
                continue
            }
            if shown < 2 {
                shown += 1
            } else {
                components.setValue(0, for: unit)
            }
        }
        if let text = formatter.string(from: components), !text.isEmpty {
            return text
        }
        return formatter.string(from: seconds) ?? ""
    }

    /// The duration's units, largest first.
    private static let durationUnits: [Calendar.Component] = [.year, .month, .day, .hour, .minute]

    /// The message: "ahead" when the skew is positive (the device's clock is
    /// ahead of URnetwork's), "behind" when negative.
    static func message(skewMillis: Int64, locale: Locale = DeviceClockMessageText.messageLocale) -> String {
        let duration = Self.duration(skewMillis: skewMillis, locale: locale)
        if skewMillis < 0 {
            // device_clock_behind
            return String(localized: "This device's clock is \(duration) behind. Turn on setting the date and time automatically, then connect again.")
        }
        // device_clock_ahead
        return String(localized: "This device's clock is \(duration) ahead. Turn on setting the date and time automatically, then connect again.")
    }
}

/// Where tapping the message goes.
enum DeviceClockSettings {

    /// macOS: System Settings > General > Date & Time. iOS has no public link
    /// to Settings > General > Date & Time, only to the app's own page in
    /// Settings (UIApplication.openSettingsURLString), so that is where the
    /// tap goes; Date & Time is under General, a step back from it.
    @MainActor
    static func open() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #elseif os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.Date-Time-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}
