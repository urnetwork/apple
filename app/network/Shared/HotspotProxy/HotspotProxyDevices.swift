//
//  HotspotProxyDevices.swift
//  URnetwork
//
//  What the hotspot proxy screen shows of the devices using the proxy, like a
//  phone's hotspot screen (sdk PROXY-DEVICES.md, "What the UI shows"; owner
//  request 2026-12-05): the connected devices with their count, a row each
//  with its address, how long it has been connected, its data and its rate
//  while it moves data; the session's data usage; the blocked devices; and
//  the notify switch. A row opens the device's sheet, where Rename names it
//  and Disconnect asks first.
//
//  The sdk's ProxyViewController decides what the devices are and does every
//  action (proxy_view_controller.go); HotspotProxyStore copies its getters
//  into these values and HotspotProxyView draws them. What is left to decide
//  here is what shows when, which is the same on iPhone, iPad and Mac.
//
//  Pure Swift (Foundation and RateFormatUtils.swift), so
//  test-hotspot-proxy-devices_test.go compiles it with a driver.
//

import Foundation

/// A device using the proxy (sdk HotspotProxyDevice), copied out of the sdk.
struct HotspotProxyDeviceModel: Equatable, Identifiable {
    /// the sdk's DeviceId: opaque, passed back to the actions
    let id: String
    /// the owner's label, else the host name, else the address
    var displayName: String = ""
    /// "" for none
    var label: String = ""
    /// "" when the hotspot's leases do not name it
    var hostName: String = ""
    /// e.g. 192.168.43.20
    var address: String = ""
    /// unix milliseconds of the first connection of its current join; 0 for none
    var firstSeenTime: Int64 = 0
    /// since it joined
    var bytesUp: Int64 = 0
    var bytesDown: Int64 = 0
    /// bytes per second over the last second
    var rateUp: Int64 = 0
    var rateDown: Int64 = 0
}

/// A blocked address (sdk HotspotProxyBlockedDevice).
struct HotspotProxyBlockedDeviceModel: Equatable, Identifiable {
    /// the sdk's DeviceId, for AllowDevice
    let id: String
    var displayName: String = ""
    var address: String = ""
}

/// One read of the controller's device getters.
struct HotspotProxyDevicesModel: Equatable {
    /// in the order they joined
    var connected: [HotspotProxyDeviceModel] = []
    /// oldest block first
    var blocked: [HotspotProxyBlockedDeviceModel] = []
    var deviceCount: Int = 0
    /// the most devices at once; 0 before the controller answers
    var maxDeviceCount: Int = 0
    /// since the proxy was turned on, every device that joined
    var totalBytesUp: Int64 = 0
    var totalBytesDown: Int64 = 0
    /// the owner's notify when a device joins, off by default
    var notifyOnJoin: Bool = false
    /// the device a join notification's link named, shown first and marked
    /// until seen; "" for none
    var focusDeviceId: String = ""
    /// the notify setting is on and the system blocks the app's notifications
    /// (the controller's answer)
    var notificationsBlocked: Bool = false
}

/// The proxy's state that the device sections follow.
struct HotspotProxyScreenProxy: Equatable {
    /// the device process runs a proxy
    var available: Bool = false
    /// the proxy switch as it shows
    var enabled: Bool = false
    /// the process that runs the proxy cannot be reached
    /// (HotspotProxyErrorNotRunning: on apple, the VPN is off)
    var notRunning: Bool = false
}

/// Beside the "Connected devices" heading.
enum HotspotProxyDeviceCount: Equatable {
    /// the plain count
    case count(Int)
    /// "N of M devices", while the list is full
    case full(count: Int, max: Int)

    init(count: Int, max: Int) {
        if 0 < max && max <= count {
            self = .full(count: count, max: max)
        } else {
            self = .count(count)
        }
    }
}

/// What the device sections show.
struct HotspotProxyDevicesScreen: Equatable {
    let proxy: HotspotProxyScreenProxy
    let devices: HotspotProxyDevicesModel

    /// Connected devices, Data usage, Blocked devices and the notify switch
    /// show only while the proxy is on: off, it runs nothing, so there are no
    /// devices and no usage, as the connection details hide while it is off.
    var sectionsShown: Bool {
        proxy.enabled
    }

    var count: HotspotProxyDeviceCount {
        HotspotProxyDeviceCount(count: devices.deviceCount, max: devices.maxDeviceCount)
    }

    /// "No devices connected"
    var emptyShown: Bool {
        sectionsShown && devices.connected.isEmpty
    }

    /// Blocked devices and its note, only with a block to allow
    var blockedShown: Bool {
        sectionsShown && !devices.blocked.isEmpty
    }

    /// A row opens its sheet, and Rename, Disconnect and Allow work, only with
    /// a running proxy: the device remote drops them while the device process
    /// cannot be reached, since only a running proxy can apply them.
    var actionsAvailable: Bool {
        proxy.available && !proxy.notRunning
    }

    /// The device remote queues the setting while the device process is away,
    /// so the switch needs only a proxy.
    var notifySwitchEnabled: Bool {
        proxy.available
    }

    /// The session's total, "↑ 1.20 MiB ↓ 34.5 MiB".
    var dataUsage: String {
        HotspotProxyDeviceRow.upDown(devices.totalBytesUp, devices.totalBytesDown)
    }

    /// The connected devices as their rows show them: the device a link named
    /// first, then the others in the order they joined.
    var connectedRows: [HotspotProxyDeviceModel] {
        focusedFirst(devices.connected)
    }

    /// The blocked devices the same way: a link can name one of them.
    var blockedRows: [HotspotProxyBlockedDeviceModel] {
        focusedFirst(devices.blocked)
    }

    /// The row a link named is marked until it has been seen.
    func isFocused(_ id: String) -> Bool {
        !devices.focusDeviceId.isEmpty && id == devices.focusDeviceId
    }

    /// The line under the notify switch and its Open Settings: the
    /// controller's answer (the setting on, and the system blocking the
    /// app's notifications), while the switch shows on.
    func notificationsBlockedShown(notifyOn: Bool) -> Bool {
        sectionsShown && notifyOn && devices.notificationsBlocked
    }

    private func focusedFirst<Row: Identifiable>(_ rows: [Row]) -> [Row] where Row.ID == String {
        guard let index = rows.firstIndex(where: { isFocused($0.id) }) else {
            return rows
        }
        var ordered = rows
        ordered.insert(ordered.remove(at: index), at: 0)
        return ordered
    }

    /// How long a marked row stays marked while the screen shows it, in
    /// seconds: then it has been seen, and the mark goes.
    static let focusSeenSeconds: Double = 4
}

/// A connected device's row.
struct HotspotProxyDeviceRow: Equatable {
    let title: String
    /// the address, and how long it has been connected
    let subtitle: String
    /// its data since it joined, "↑ 1.20 MiB ↓ 34.5 MiB"
    let usage: String
    /// its rate, on the right, only while it moves data
    let rate: Rate?

    struct Rate: Equatable {
        /// "↑ 1.20 KiB/s"
        let up: String
        /// "↓ 3.40 MiB/s"
        let down: String
    }

    init(_ device: HotspotProxyDeviceModel, nowMillis: Int64) {
        title = device.displayName.isEmpty ? device.address : device.displayName
        subtitle = [device.address, Self.connectedFor(firstSeenMillis: device.firstSeenTime, nowMillis: nowMillis) ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        usage = Self.upDown(device.bytesUp, device.bytesDown)
        if 0 < device.rateUp || 0 < device.rateDown {
            rate = Rate(
                up: "↑ " + formatByteRate(max(0, device.rateUp)),
                down: "↓ " + formatByteRate(max(0, device.rateDown))
            )
        } else {
            rate = nil
        }
    }

    static func upDown(_ up: Int64, _ down: Int64) -> String {
        "↑ \(formatByteCountCompact(max(0, up))) ↓ \(formatByteCountCompact(max(0, down)))"
    }

    /// How long a device has been connected, as the provider rows say it:
    /// "42s" under a minute, "24m" under an hour, then "3h 24m". Nil without
    /// a join time; a join time ahead of the clock reads as just now.
    static func connectedFor(firstSeenMillis: Int64, nowMillis: Int64) -> String? {
        guard 0 < firstSeenMillis else {
            return nil
        }
        let elapsedSeconds = max(0, nowMillis - firstSeenMillis) / 1000
        let hours = elapsedSeconds / 3600
        let minutes = (elapsedSeconds % 3600) / 60
        if 0 < hours {
            return String(format: String(localized: "%1$lldh %2$lldm"), hours, minutes)
        }
        if 0 < minutes {
            return String(format: String(localized: "%lldm"), minutes)
        }
        return String(format: String(localized: "%llds"), elapsedSeconds)
    }
}

/**
 * A connected device's sheet and its Disconnect confirmation.
 *
 * A row opens the sheet only while the actions are available. Rename writes
 * the field's text as the device's label and closes the sheet. Disconnect on
 * the sheet only asks: the confirmation names the device as the sheet opened
 * on it, its Cancel goes back to the sheet, and only its Disconnect
 * disconnects, once, with the device's id. The sheet closes when its device
 * leaves the connected list, its confirmation with it.
 */
struct HotspotProxyDeviceSheet: Equatable {
    /// the device as the sheet opened on it; nil while closed
    private(set) var device: HotspotProxyDeviceModel? = nil
    /// the Disconnect confirmation shows
    private(set) var confirming: Bool = false

    /// A row was tapped.
    mutating func open(_ device: HotspotProxyDeviceModel, actionsAvailable: Bool) {
        guard actionsAvailable else {
            return
        }
        self.device = device
        confirming = false
    }

    /// Disconnect on the sheet: the confirmation, nothing written.
    mutating func requestDisconnect() {
        guard device != nil else {
            return
        }
        confirming = true
    }

    /// Cancel on the confirmation, or the confirmation dismissed: back to the
    /// sheet, nothing written.
    mutating func cancelDisconnect() {
        confirming = false
    }

    /// Disconnect on the confirmation of `presented`: its id to disconnect,
    /// once, and the sheet closes. Nil for a sheet already closed (its device
    /// left, or the confirm was taken) or open on another device. The
    /// confirmation is presented from the device it names, so the answer holds
    /// whether its dismissal reached the sheet before its action or after.
    mutating func confirmDisconnect(_ presented: HotspotProxyDeviceModel) -> String? {
        guard let device, device.id == presented.id else {
            return nil
        }
        close()
        return device.id
    }

    /// Rename on the sheet: the device's id and the label to set, and the
    /// sheet closes. The sdk trims the label and cuts it; an empty one removes
    /// the device's name.
    mutating func rename(_ label: String) -> (deviceId: String, label: String)? {
        guard let device else {
            return nil
        }
        close()
        return (device.id, label)
    }

    /// Cancel on the sheet, or the sheet dismissed: closed, nothing written.
    mutating func dismiss() {
        close()
    }

    /// The connected devices changed: a sheet whose device left closes.
    mutating func connectedChanged(_ connected: [HotspotProxyDeviceModel]) {
        guard let device, !connected.contains(where: { $0.id == device.id }) else {
            return
        }
        close()
    }

    private mutating func close() {
        device = nil
        confirming = false
    }
}

/**
 * A switch the controller answers a moment after a tap: the proxy switch and
 * the notify switch. An answer can be older than the tap, read before the
 * controller ran the action (the usage pushes read the getters about once a
 * second), so a tap shows at once and is held until an answer agrees, as
 * AlwaysUseExtendersToggle holds its switch.
 */
struct HotspotProxySwitch: Equatable {
    /// what the switch shows
    private(set) var on: Bool = false
    /// a tap no answer has agreed with yet
    private(set) var held: Bool? = nil

    mutating func tapped(_ value: Bool) {
        on = value
        held = value
    }

    /// One read of the controller.
    mutating func answered(_ value: Bool) {
        if let held, held != value {
            return
        }
        on = value
        held = nil
    }

    mutating func reset() {
        on = false
        held = nil
    }
}

/// What the app reports to the controller of the system's notification
/// permission (ProxyViewController.SetSystemNotificationsAllowed), from which
/// the controller answers whether the line under the notify switch shows: as
/// the screen opens, as the app comes back to the front, and as the switch
/// turns on.
enum HotspotProxySystemNotifications: Equatable {
    /// ask for the permission first, then report the answer
    case ask
    /// report whether the system lets the app post notifications
    case report(allowed: Bool)

    /// The system's permission, as the app reads it.
    enum Authorization: Equatable {
        case notDetermined
        case denied
        case allowed
    }

    /// With the notify switch on and the user not asked yet, ask: the
    /// notifications need the permission. With it off, a permission not asked
    /// for blocks nothing yet: the switch asks when it turns on.
    init(notifyOn: Bool, authorization: Authorization) {
        switch authorization {
        case .notDetermined:
            self = notifyOn ? .ask : .report(allowed: true)
        case .denied:
            self = .report(allowed: false)
        case .allowed:
            self = .report(allowed: true)
        }
    }
}
