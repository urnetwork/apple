//
//  HotspotProxyJoinNotifier.swift
//  URnetwork
//
//  The hotspot proxy's join notification on the Mac (HotspotProxyJoinNotice):
//  the app posts it, from its device remote's device events, for the device's
//  whole life, window shown or not (NetworkApp follows the device with it).
//  On iPhone and iPad the tunnel extension posts it instead
//  (TunnelHotspotProxyJoinNotifier), so this is the Mac's alone: exactly one
//  process posts each join.
//
//  The listener is added and removed on a device work queue of its own, since
//  both take the device remote's state lock, which a connect command holds
//  through its rpc (DeviceStores). The events arrive on the remote's report
//  dispatcher, which must not block: a post only hands the request to the
//  notification center.
//

#if os(macOS)

import Foundation
import UserNotifications
import URnetworkSdk

@MainActor
final class HotspotProxyJoinNotifier {

    private let deviceWorkQueue: DispatchQueue
    private let follower: HotspotProxyJoinFollower<SdkDeviceRemote>

    init(deviceWorkQueue: DispatchQueue = newDeviceWorkQueue()) {
        self.deviceWorkQueue = deviceWorkQueue
        follower = HotspotProxyJoinFollower(
            listen: { device, deliver in
                let listening = HotspotProxyJoinListening(device: device, deliver: deliver)
                deviceWorkQueue.async {
                    listening.start()
                }
                return {
                    deviceWorkQueue.async {
                        listening.stop()
                    }
                }
            },
            post: HotspotProxyJoinNotifier.post
        )
    }

    /// The signed-in device changed: its joins are posted from now on, and the
    /// previous device's no longer.
    func follow(_ device: SdkDeviceRemote?) {
        follower.follow(device)
    }

    /// Posts the notification while notifications are allowed. A device that
    /// joins again replaces its notification (the notice's identifier).
    nonisolated static func post(_ notice: HotspotProxyJoinNotice) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                let content = UNMutableNotificationContent()
                content.title = String(localized: "Device joined your proxy")
                content.body = String(format: String(localized: "%@ is using your hotspot proxy."), notice.deviceName)
                content.threadIdentifier = HotspotProxyJoinNotice.threadIdentifier
        // the devices screen on the device, which a tap opens
        content.userInfo = notice.userInfo
                content.sound = .default
                let request = UNNotificationRequest(identifier: notice.identifier, content: content, trigger: nil)
                UNUserNotificationCenter.current().add(request) { error in
                    if let error {
                        print("[HotspotProxyJoinNotifier]post failed: \(error.localizedDescription)")
                    }
                }
            default:
                break
            }
        }
    }
}

/// One device's listener, started and stopped on the device work queue, in
/// that order. Unchecked: the device and the sub are gomobile proxies that may
/// be called from any thread, and `sub` is touched only on the serial queue.
private final class HotspotProxyJoinListening: @unchecked Sendable {
    private let device: SdkDeviceRemote
    private let deliver: (HotspotProxyJoinNotice) -> Void
    private var sub: SdkSubProtocol?
    private var stopped = false

    init(device: SdkDeviceRemote, deliver: @escaping (HotspotProxyJoinNotice) -> Void) {
        self.device = device
        self.deliver = deliver
    }

    func start() {
        guard !stopped else {
            return
        }
        let deliver = self.deliver
        // `AddHotspotProxyDeviceEventListener` binds as `add(_:)`: the
        // selector names the listener type, which swift strips
        sub = device.add(HotspotProxyDeviceEventListener { event in
            if let notice = HotspotProxyJoinNotice(event) {
                deliver(notice)
            }
        })
    }

    func stop() {
        stopped = true
        sub?.close()
        sub = nil
    }
}

private class HotspotProxyDeviceEventListener: NSObject, SdkHotspotProxyDeviceEventListenerProtocol {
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
