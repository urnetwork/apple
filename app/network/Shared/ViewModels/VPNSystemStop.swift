//
//  VPNSystemStop.swift
//  URnetwork
//
//  SYSTEM STOP ALWAYS WINS (owner decision 2026-12-17; monitor alert 243,
//  support 10544; the same rule as android, sdk vpn_system_stop.go).
//
//  A system stop is iOS or macOS stopping the app's VPN from outside the app:
//  the VPN switch in Settings, the system's VPN control in Control Center, or
//  another VPN taking over. The packet tunnel extension records it as a
//  disconnect with the source "system" (PacketTunnelProvider
//  .recordSharedIntentForStop), and the app takes it when it adopts that
//  record (TunnelIntentAdoption.adoptPending). From then the VPN stays
//  stopped until the user connects again: neither the kill switch nor
//  provide keeps the tunnel wanted (sdk VpnServiceRequired, through
//  VPNDesiredState.shouldRun), the stop turns Connect On Demand off on the
//  profile even when the tunnel is already stopped (VPNManager), and the
//  connect screen says why (the sdk's system stop notice). Connect On Demand
//  comes back with the user's next connect, whose start applies it again.
//
//  The root cause before: a system stop only recorded the disconnect. Connect
//  On Demand stayed on, so iOS started the tunnel again under its connect-any
//  rule, and the tunnel came up with no destination: connected for iOS,
//  disconnected in the app, and with the kill switch on, no internet. A
//  stopped tunnel counted as stopped whatever its On Demand, so the app never
//  turned it off, and with the kill switch or provide on the app wanted the
//  tunnel again at once.
//
//  The stop the app keeps is the sdk's (VpnSystemStop: a connect clears it
//  only after the disconnect the stop made), persisted here so a relaunch
//  keeps it.
//

import Foundation
import URnetworkSdk

final class VPNSystemStop {

    static let shared = VPNSystemStop()

    /// Whether a system stop holds, as last persisted. App-private.
    static let stoppedKey = "network.ur.vpn-system-stop.stopped"

    /// Posted on the main queue when `stopped` changes.
    static let changedNotification = Notification.Name("network.ur.vpn-system-stop.changed")

    private let defaults: UserDefaults
    // the sdk's rule (vpn_system_stop.go); safe from any thread
    private let rule: SdkVpnSystemStop

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stopped = defaults.bool(forKey: Self.stoppedKey)
        self.rule = SdkNewVpnSystemStop(stopped) ?? SdkVpnSystemStop()
    }

    /// Whether a system stop holds: the VPN stays stopped until the user
    /// connects again.
    var stopped: Bool {
        rule.stopped()
    }

    /// The system stopped the VPN (a shared disconnect from the source
    /// "system", TunnelIntentAdoption).
    func systemStopped() {
        if rule.stop() {
            print("[VPNSystemStop] the system stopped the VPN: it stays stopped until the user connects")
            persist()
        }
    }

    /// The device's connect request, at each change the app reads: a connect
    /// after the stop's disconnect clears the stop. Returns `stopped`.
    @discardableResult
    func connectChanged(_ connectEnabled: Bool) -> Bool {
        if rule.connectChanged(connectEnabled) {
            print("[VPNSystemStop] the user connected: the system stop is over")
            persist()
        }
        return rule.stopped()
    }

    private func persist() {
        defaults.set(rule.stopped(), forKey: Self.stoppedKey)
        if Thread.isMainThread {
            NotificationCenter.default.post(name: Self.changedNotification, object: nil)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Self.changedNotification, object: nil)
            }
        }
    }
}
