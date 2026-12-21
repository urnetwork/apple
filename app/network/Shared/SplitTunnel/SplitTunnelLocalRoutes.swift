//
//  SplitTunnelLocalRoutes.swift
//  URnetwork
//
//  The sdk's local destinations (sdk tunnel_local_routes.go), the one list
//  every platform keeps off the tunnel. The packet tunnel installs it as its
//  excluded routes; the app hands it to the split tunnel system extension in
//  its configuration, since the extension links no sdk.
//

import Foundation
import URnetworkSdk

/// The sdk's local destinations, as "address/length" prefixes.
enum SplitTunnelLocalRoutes {
    static let ipv4: [String] = strings(SdkGetTunnelExcludedRoutesIpv4())
    static let ipv6: [String] = strings(SdkGetTunnelExcludedRoutesIpv6())

    private static func strings(_ list: SdkStringList?) -> [String] {
        guard let list else {
            return []
        }
        return (0..<list.len()).map { list.get($0) }
    }
}
