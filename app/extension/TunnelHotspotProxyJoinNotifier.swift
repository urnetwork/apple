//
//  TunnelHotspotProxyJoinNotifier.swift
//  URnetworkVPN
//
//  The hotspot proxy's join notification on iPhone and iPad
//  (HotspotProxyJoinNotice): this process runs the device and the proxy and
//  keeps running while the app is suspended, so it posts each join, from its
//  device's events, and the app posts none. On the Mac the app posts it
//  instead (HotspotProxyJoinNotifier).
//
//  One per device: PacketTunnelProvider starts it as it makes the device,
//  before the proxy starts, so no join is missed, and closes it with the
//  device (startupCleanup). The events arrive on the proxy's goroutines,
//  which must not block: a post only hands the request to the notification
//  center. The words are the app's catalog keys, which the system localizes
//  when the notification shows, as the reminders' are.
//

#if os(iOS)

import Foundation
import OSLog
import UserNotifications
import URnetworkExtensionSdk

final class TunnelHotspotProxyJoinNotifier {

    private static let logger = Logger(subsystem: "network.ur.extension", category: "HotspotProxy")

    private let device: SdkDeviceLocal
    private let stateLock = NSLock()
    private var sub: SdkSubProtocol?
    private var closed = false

    init(device: SdkDeviceLocal) {
        self.device = device
    }

    func start() {
        // `AddHotspotProxyDeviceEventListener` binds as `add(_:)`: the
        // selector names the listener type, which swift strips
        let sub = device.add(TunnelHotspotProxyDeviceEventListener { event in
            if let notice = HotspotProxyJoinNotice(event) {
                Self.post(notice)
            }
        })
        let keep = withStateLock {
            guard !closed else {
                return false
            }
            self.sub = sub
            return true
        }
        if !keep {
            sub?.close()
        }
    }

    func close() {
        let sub = withStateLock {
            closed = true
            let sub = self.sub
            self.sub = nil
            return sub
        }
        sub?.close()
    }

    /// A device that joins again replaces its notification (the notice's
    /// identifier). Without the app's notification permission the center
    /// refuses it, and the refusal is only logged.
    static func post(_ notice: HotspotProxyJoinNotice) {
        let content = UNMutableNotificationContent()
        content.title = NSString.localizedUserNotificationString(forKey: "Device joined your proxy", arguments: nil)
        content.body = NSString.localizedUserNotificationString(
            forKey: "%@ is using your hotspot proxy.",
            arguments: [notice.deviceName]
        )
        content.threadIdentifier = HotspotProxyJoinNotice.threadIdentifier
        // the devices screen on the device, which a tap opens
        content.userInfo = notice.userInfo
        content.sound = .default
        let request = UNNotificationRequest(identifier: notice.identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error = error as NSError? {
                // UNError.notificationsNotAllowed (1): notifications are off
                // for the app
                Self.logger.info("[hotspot proxy]join notification refused \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            }
        }
    }

    private func withStateLock<T>(_ body: () -> T) -> T {
        stateLock.lock()
        defer {
            stateLock.unlock()
        }
        return body()
    }
}

private class TunnelHotspotProxyDeviceEventListener: NSObject, SdkHotspotProxyDeviceEventListenerProtocol {
    private let callback: (SdkHotspotProxyDeviceEvent?) -> Void
    init(callback: @escaping (SdkHotspotProxyDeviceEvent?) -> Void) {
        self.callback = callback
    }
    func hotspotProxyDeviceEvent(_ event: SdkHotspotProxyDeviceEvent?) {
        callback(event)
    }
}

extension HotspotProxyJoinNotice {
    /// The notice for the sdk's event: a join (SdkHotspotProxyDeviceEventJoined)
    /// whose Notify is true, the sdk's answer for this join (the setting, and
    /// no rejoin), with its tag and its link.
    init?(_ event: SdkHotspotProxyDeviceEvent?) {
        guard let event else {
            return nil
        }
        self.init(
            joined: event.eventType == SdkHotspotProxyDeviceEventJoined,
            notify: event.notify,
            tag: event.notificationTag,
            link: event.link,
            deviceId: event.device?.deviceId ?? "",
            displayName: event.device?.displayName ?? ""
        )
    }
}

#endif
