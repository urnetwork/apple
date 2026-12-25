// Drives the real SplitTunnelDestination and SplitTunnelProxyConfiguration:
// the split tunnel proxy leaves the sdk's local destinations to the routing
// table, from the list the app sends, and keeps no copy of its own.
// Documentation addresses only.
import Foundation

private var failures: [String] = []

private func expect(_ value: Bool, _ message: String) {
    if !value {
        failures.append(message)
    }
}

let arguments = CommandLine.arguments
let ipv4 = arguments[1].split(separator: ",").map(String.init)
let ipv6 = arguments[2].split(separator: ",").map(String.init)

let sent = SplitTunnelProxyConfiguration(
    excludedApps: ["example.synthetic.excluded"],
    localRoutesIpv4: ipv4,
    localRoutesIpv6: ipv6
)
// the configuration carries the list both ways
let read = SplitTunnelProxyConfiguration(providerConfiguration: sent.providerConfiguration)
expect(read == sent, "the provider configuration does not carry the local routes")
expect(SplitTunnelProxyConfiguration(messageData: sent.messageData) == sent, "the provider message does not carry the local routes")
expect(sent.localRoutesIpv4 == ipv4 && sent.localRoutesIpv6 == ipv6, "the local routes are not kept in the sdk's order")

let destination = sent.destination
for host in ["10.1.2.3", "172.16.0.1", "192.168.1.10", "100.64.0.1", "169.254.10.20", "224.0.0.251", "255.255.255.255",
             "fe80::1", "fd12:3456:789a::1", "ff02::fb", "::ffff:192.168.1.1", "127.0.0.1", "0.0.0.0", "::1", "::"] {
    expect(!destination.isTunneled(host: host), "\(host) is sent out of the physical interface")
}
for host in ["192.0.2.1", "198.51.100.7", "203.0.113.46", "2001:db8::1", "::ffff:203.0.113.1", "172.32.0.0", "100.128.0.0"] {
    expect(destination.isTunneled(host: host), "\(host) is not relayed")
}
// another list moves the classification with it: nothing here is fixed
let other = SplitTunnelDestination(localRoutesIpv4: ["192.0.2.0/24"], localRoutesIpv6: ["2001:db8::/32"])
expect(!other.isTunneled(host: "192.0.2.1"), "the classification does not follow the sent list (ipv4)")
expect(!other.isTunneled(host: "2001:db8::1"), "the classification does not follow the sent list (ipv6)")
expect(other.isTunneled(host: "10.1.2.3"), "a range outside the sent list is local")

// a configuration from an older app carries no routes
let old = SplitTunnelProxyConfiguration(providerConfiguration: ["version": 1, "excluded_apps": ["example.synthetic.excluded"]])
expect(old?.destination.isEmpty == true, "a version 1 configuration reads local routes")

if failures.isEmpty {
    print("PASS split local routes")
    exit(0)
}
for message in failures {
    print("FAIL split local routes: \(message)")
}
exit(1)
