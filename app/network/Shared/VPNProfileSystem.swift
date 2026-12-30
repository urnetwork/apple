// SPDX-License-Identifier: MPL-2.0

import Foundation
import NetworkExtension

struct VPNProfileSystemAccessError: LocalizedError {
    var errorDescription: String? {
        "VPN profile system access is disabled for this process"
    }
}

/// The only source-level gateway to NetworkExtension profile persistence and
/// tunnel start/stop APIs. The hardware lane preserves ordinary DeviceManager
/// startup while omitting VPNManager construction, and this lower boundary
/// independently refuses every system profile operation if a future caller
/// reaches it by mistake.
enum VPNProfileSystem {
    static func accessAllowed(mode: AppStartupMode) -> Bool {
        mode.allowsVPNProfileSystemAccess
    }

    @discardableResult
    static func performIfAllowed(
        mode: AppStartupMode,
        operation: () -> Void
    ) -> Bool {
        guard accessAllowed(mode: mode) else {
            return false
        }
        operation()
        return true
    }

    static func loadAllFromPreferences(
        completionHandler: @escaping ([NETunnelProviderManager]?, Error?) -> Void
    ) {
        guard accessAllowed(mode: HardwareNoVPNLaunchContract.current) else {
            completionHandler(nil, VPNProfileSystemAccessError())
            return
        }
        NETunnelProviderManager.loadAllFromPreferences(
            completionHandler: completionHandler
        )
    }

    static func loadAllFromPreferences() async throws -> [NETunnelProviderManager] {
        guard accessAllowed(mode: HardwareNoVPNLaunchContract.current) else {
            throw VPNProfileSystemAccessError()
        }
        return try await NETunnelProviderManager.loadAllFromPreferences()
    }

    static func makeManager() throws -> NETunnelProviderManager {
        guard accessAllowed(mode: HardwareNoVPNLaunchContract.current) else {
            throw VPNProfileSystemAccessError()
        }
        return NETunnelProviderManager()
    }

    #if os(macOS)
    /// Transparent proxies have their own preference collection; they share
    /// the same process access policy as packet tunnels.
    static func loadAllTransparentProxyManagers(
        completionHandler: @escaping ([NETransparentProxyManager]?, Error?) -> Void
    ) {
        guard accessAllowed(mode: HardwareNoVPNLaunchContract.current) else {
            completionHandler(nil, VPNProfileSystemAccessError())
            return
        }
        NETransparentProxyManager.loadAllFromPreferences(
            completionHandler: completionHandler
        )
    }

    static func makeTransparentProxyManager() throws -> NETransparentProxyManager {
        guard accessAllowed(mode: HardwareNoVPNLaunchContract.current) else {
            throw VPNProfileSystemAccessError()
        }
        return NETransparentProxyManager()
    }

    /// The proxy reads its saved configuration and has no packet-tunnel
    /// start-intent options.
    static func startTransparentProxy(_ manager: NETransparentProxyManager) throws {
        guard accessAllowed(mode: HardwareNoVPNLaunchContract.current) else {
            throw VPNProfileSystemAccessError()
        }
        try manager.connection.startVPNTunnel(options: nil)
    }
    #endif

    static func saveToPreferences(
        _ manager: NEVPNManager,
        completionHandler: @escaping (Error?) -> Void
    ) {
        guard accessAllowed(mode: HardwareNoVPNLaunchContract.current) else {
            completionHandler(VPNProfileSystemAccessError())
            return
        }
        manager.saveToPreferences(completionHandler: completionHandler)
    }

    static func loadFromPreferences(
        _ manager: NEVPNManager,
        completionHandler: @escaping (Error?) -> Void
    ) {
        guard accessAllowed(mode: HardwareNoVPNLaunchContract.current) else {
            completionHandler(VPNProfileSystemAccessError())
            return
        }
        manager.loadFromPreferences(completionHandler: completionHandler)
    }

    static func removeFromPreferences(
        _ manager: NEVPNManager,
        completionHandler: @escaping (Error?) -> Void
    ) {
        guard accessAllowed(mode: HardwareNoVPNLaunchContract.current) else {
            completionHandler(VPNProfileSystemAccessError())
            return
        }
        manager.removeFromPreferences(completionHandler: completionHandler)
    }

    /// Starts a stopped tunnel (VPNManager waits for a running one to stop
    /// first, vpnTunnelNeedsStopBeforeConfiguration), which ends the mark of
    /// an earlier stop (TunnelIntentStore.endAppInitiatedStop).
    ///
    /// `handover`: options the tunnel reads at this start only, which
    /// NetworkExtension does not keep with the profile (the direct-download
    /// app's secrets, TunnelProfileSecrets.startOptions).
    static func startVPNTunnel(
        _ manager: NETunnelProviderManager,
        handover: [String: NSObject] = [:]
    ) throws {
        guard accessAllowed(mode: HardwareNoVPNLaunchContract.current) else {
            throw VPNProfileSystemAccessError()
        }
        // the app names itself, so the extension's log tells its starts from
        // the system's (TunnelIntentStore.startSource)
        let options = TunnelIntentStore.startOptions(source: TunnelIntentStore.sourceApp)
            .merging(handover) { source, _ in source }
        TunnelIntentStore.endAppInitiatedStop()
        try manager.connection.startVPNTunnel(options: options)
    }

    @discardableResult
    static func stopVPNTunnel(_ manager: NEVPNManager) -> Bool {
        performIfAllowed(mode: HardwareNoVPNLaunchContract.current) {
            manager.connection.stopVPNTunnel()
        }
    }
}
