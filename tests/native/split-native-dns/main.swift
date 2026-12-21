// Drives the real SplitTunnelDialName: an excluded app's flow opened by a DNS
// name is dialed by that name on the physical interface, so it gets the
// native network's answer (owner 2026-12-21: bypassed apps use native DNS).
// Synthetic names and documentation addresses only.
import Foundation

private var failures: [String] = []

private func expect(_ remoteHostname: String?, _ want: String?) {
    let got = SplitTunnelDialName.name(remoteHostname: remoteHostname)
    if got != want {
        failures.append("name(\(remoteHostname ?? "nil")) = \(got ?? "nil"), want \(want ?? "nil")")
    }
}

// a connect-by-name flow dials its name
expect("www.example.com", "www.example.com")
expect("WWW.Example.COM.", "www.example.com")
expect(" cdn.example.net ", "cdn.example.net")
// a flow opened to an address keeps its address
expect(nil, nil)
expect("", nil)
expect("192.0.2.10", nil)
expect("2001:db8::10", nil)
expect("fe80::1%en0", nil)
// a local name resolves on the link
expect("printer.local", nil)
expect("localhost", nil)
// not a DNS name
expect("bad name.example", nil)
expect("a..example", nil)
expect(String(repeating: "a", count: 64) + ".example", nil)

if failures.isEmpty {
    print("PASS split native dns")
    exit(0)
}
for message in failures {
    print("FAIL split native dns: \(message)")
}
exit(1)
