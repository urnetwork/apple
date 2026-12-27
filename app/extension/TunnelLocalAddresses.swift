//
//  TunnelLocalAddresses.swift
//  URnetworkVPN
//
//  What a Mac has and uses outside the tunnel, which the routes to the
//  network's own devices (TunnelBridgeRoutes) leave out.
//

#if os(macOS)
import Foundation
import SystemConfiguration

/// The addresses that this Mac has or uses outside the tunnel: its interfaces',
/// the gateways' and the DNS servers'. With them the network's routes are its
/// whole block with these cut out, without them one address a device. An
/// iPhone doesn't tell its gateway, so nothing is given there.
enum TunnelLocalAddresses {
    /// One network service of the system's store.
    struct Service: Equatable {
        var interface = ""
        var routers: [String] = []
        var dnsServers: [String] = []
    }

    /// Nil unless all three are known.
    static func all(interfaces: [(name: String, address: String)], services: [Service]) -> [String]? {
        let outside = interfaces.filter { !isTunnel($0.name) }.map(\.address)
        let physical = services.filter { !$0.interface.isEmpty && !isTunnel($0.interface) }
        let routers = physical.flatMap(\.routers)
        let dnsServers = physical.flatMap(\.dnsServers)
        guard !outside.isEmpty, !routers.isEmpty, !dnsServers.isEmpty else { return nil }
        var seen: Set<String> = []
        // the sdk reads an address without its zone
        return (outside + routers + dnsServers)
            .map { $0.split(separator: "%", maxSplits: 1).first.map(String.init) ?? "" }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private static func isTunnel(_ name: String) -> Bool {
        tunnelNonLocalInterfacePrefixes.contains { name.hasPrefix($0) }
    }

    /// The services by the system's store: `values` is by keys such as
    /// State:/Network/Service/<id>/IPv4.
    static func services(_ values: [String: [String: Any]]) -> [Service] {
        var services: [String: Service] = [:]
        for (key, value) in values {
            let parts = key.split(separator: "/").map(String.init)
            guard 2 <= parts.count, let kind = parts.last else { continue }
            let id = parts[parts.count - 2]
            var service = services[id] ?? Service()
            if let interface = value["InterfaceName"] as? String {
                service.interface = interface
            }
            switch kind {
            case "IPv4", "IPv6":
                if let router = value["Router"] as? String {
                    service.routers.append(router)
                }
            case "DNS":
                service.dnsServers += value["ServerAddresses"] as? [String] ?? []
            default:
                break
            }
            services[id] = service
        }
        return Array(services.values)
    }

    static func now() -> [String]? {
        let store = SCDynamicStoreCreate(nil, "network.ur.tunnel" as CFString, nil, nil)
        let patterns = ["IPv4", "IPv6", "DNS"].map { "State:/Network/Service/[^/]+/\($0)" }
        guard let store,
              let values = SCDynamicStoreCopyMultiple(store, nil, patterns as CFArray) as? [String: [String: Any]] else {
            return nil
        }
        return all(interfaces: interfaces(), services: services(values))
    }

    private static func interfaces() -> [(name: String, address: String)] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }
        return sequence(first: first, next: { $0.pointee.ifa_next }).compactMap { entry in
            guard let address = entry.pointee.ifa_addr,
                  [AF_INET, AF_INET6].contains(Int32(address.pointee.sa_family)) else {
                return nil
            }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(
                address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST
            ) == 0 else {
                return nil
            }
            return (String(cString: entry.pointee.ifa_name), String(cString: text))
        }
    }
}
#endif
