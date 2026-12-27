//
//  TunnelBridgeRoutes.swift
//  URnetworkVPN
//
//  The addresses of the network's own devices, which the tunnel takes although
//  it leaves private addresses out (the sdk's device_bridge_routes.go).
//

import Foundation
import URnetworkExtensionSdk

/// Told on an sdk thread, at most every 2 seconds, and never in a network
/// without a Sidecar.
final class TunnelBridgeRoutesListener: NSObject, SdkBridgeRoutesChangeListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func bridgeRoutesChanged(_ routes: SdkBridgeRouteList?) { changed() }
}

/// Each an "address/length" of either family.
func tunnelBridgeRoutes(_ list: SdkBridgeRouteList?) -> [String] {
    guard let list else { return [] }
    return (0..<list.len()).compactMap { list.get($0)?.prefix }
}
