//
//  HotspotProxyJoinNotice.swift
//  URnetwork
//
//  The hotspot proxy's join notification (sdk PROXY-DEVICES.md, "The
//  notification setting"): one per device that starts using the proxy while
//  the owner's "Notify when a device joins" is on. The sdk decides the
//  setting and carries it on each join (the event's Notify); one process per
//  platform posts it:
//  - iPhone and iPad: the packet tunnel extension, which runs the device and
//    the proxy and keeps running while the app is suspended
//    (TunnelHotspotProxyJoinNotifier). The app posts none.
//  - Mac: the app, through its device remote (HotspotProxyJoinNotifier). The
//    tunnel never outlives the app there (a quit closes the device and
//    removes the VPN profiles), and the direct build's tunnel is a system
//    extension running as root, outside the user's session, where no user
//    notification can be posted. The extension posts none.
//  A notification is tagged with the device's id, so a device that leaves
//  and joins again replaces its notification rather than adding a second.
//
//  Compiled into the app and into the tunnel extension (URnetworkVPN). Pure
//  Swift (Foundation), so test-hotspot-proxy-devices_test.go compiles it.
//

import Foundation

struct HotspotProxyJoinNotice: Equatable {
    /// every join notification's identifier; the rest is the device's id
    static let identifierPrefix = "network.ur.hotspot-proxy-device-joined."
    /// the join notifications group under it in the notification list
    static let threadIdentifier = "network.ur.hotspot-proxy-device-joined"

    let identifier: String
    /// the body's argument: the device's name as the screen shows it (its
    /// label, else its host name, else its address)
    let deviceName: String

    /// The notice for one device event: a join with the setting on. Nil for a
    /// leave, a join with the setting off, and an event without a device.
    init?(joined: Bool, notify: Bool, deviceId: String, displayName: String) {
        guard joined, notify, !deviceId.isEmpty else {
            return nil
        }
        identifier = Self.identifierPrefix + deviceId
        deviceName = displayName.isEmpty ? deviceId : displayName
    }

    /// A join notification, which shows while the app is in front too: it
    /// fires once, as the device joins.
    static func isNotice(identifier: String) -> Bool {
        identifier.hasPrefix(identifierPrefix)
    }
}

/**
 * Follows one device at a time for the join notification, as the Mac app
 * follows its signed-in device: one listener at a time, the current device's.
 * A device replaced by the next (a sign-in, a new device remote) is stopped
 * first, and a notice its listener still delivers after that posts nothing,
 * so one join never posts twice. Following the same device again changes
 * nothing.
 *
 * Safe for concurrent use: `follow` comes from the main actor and a listener
 * delivers on an sdk thread. `listen` and `post` are called outside the lock.
 */
final class HotspotProxyJoinFollower<Device: AnyObject> {
    /// Starts listening to a device's join notices; answers what stops it.
    typealias Listen = (_ device: Device, _ deliver: @escaping (HotspotProxyJoinNotice) -> Void) -> () -> Void

    private let listen: Listen
    private let post: (HotspotProxyJoinNotice) -> Void

    private let stateLock = NSLock()
    private var device: Device?
    private var stop: (() -> Void)?
    // advanced by each change of device: a listener of an older one delivers
    // nothing
    private var generation = 0

    init(listen: @escaping Listen, post: @escaping (HotspotProxyJoinNotice) -> Void) {
        self.listen = listen
        self.post = post
    }

    func follow(_ next: Device?) {
        let (previousStop, generation): ((() -> Void)?, Int?) = withStateLock {
            guard next !== device else {
                return (nil, nil)
            }
            self.generation += 1
            let previousStop = stop
            stop = nil
            device = next
            return (previousStop, self.generation)
        }
        guard let generation else {
            return
        }
        previousStop?()
        guard let next else {
            return
        }
        let nextStop = listen(next) { [weak self] notice in
            self?.deliver(notice, generation: generation)
        }
        let current = withStateLock {
            guard self.generation == generation else {
                return false
            }
            stop = nextStop
            return true
        }
        if !current {
            // followed another device while this one's listener started
            nextStop()
        }
    }

    private func deliver(_ notice: HotspotProxyJoinNotice, generation: Int) {
        let current = withStateLock {
            self.generation == generation
        }
        if current {
            post(notice)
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
