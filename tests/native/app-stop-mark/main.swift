// SPDX-License-Identifier: MPL-2.0
//
// Driver of test-app-stop-mark_test.go: the app's mark of its own stops
// (TunnelIntentStore) over the production start (VPNProfileSystem), with a
// synthetic NetworkExtension. No profile, tunnel or App Group is touched.
import Foundation
import NetworkExtension

var checks = 0
var failures: [String] = []

func expect(_ condition: Bool, _ what: String) {
    checks += 1
    if !condition {
        failures.append(what)
    }
}

let suite = DiagnosticsLogContract.appGroupIdentifier
guard let defaults = TunnelIntentStore.defaults else {
    print("app stop mark: no store")
    exit(1)
}
defaults.removePersistentDomain(forName: suite)

let start = Date(timeIntervalSince1970: 1_700_000_000)
let manager = NETunnelProviderManager()

// a running tunnel the app stops: the extension takes the mark, once
TunnelIntentStore.markAppInitiatedStop(at: start)
expect(TunnelIntentStore.consumeAppInitiatedStop(now: start.addingTimeInterval(1)),
       "the app's stop of a running tunnel is its own")
expect(!TunnelIntentStore.consumeAppInitiatedStop(now: start.addingTimeInterval(2)),
       "a mark covers one stop")

// The app's stop with no tunnel running (its first reconcile while
// disconnected) marks a stop no extension takes. The user connects 5 s later
// and stops the VPN in Settings 10 s after that: that stop is the user's.
TunnelIntentStore.markAppInitiatedStop(at: start)
do {
    try VPNProfileSystem.startVPNTunnel(manager)
} catch {
    failures.append("the start failed: \(error)")
}
expect(ProfileCalls.events.last == "start", "the tunnel was asked to start")
expect(!TunnelIntentStore.consumeAppInitiatedStop(now: start.addingTimeInterval(15)),
       "a stop made outside the app after a start is not the app's")

// the app's own stop of the tunnel it started is still its own
TunnelIntentStore.markAppInitiatedStop(at: start.addingTimeInterval(20))
expect(TunnelIntentStore.consumeAppInitiatedStop(now: start.addingTimeInterval(21)),
       "the app's stop after its start is its own")

// a start this process may not make changes nothing
TunnelIntentStore.markAppInitiatedStop(at: start)
HardwareNoVPNLaunchContract.current = .hardwareNoVPN
expect((try? VPNProfileSystem.startVPNTunnel(manager)) == nil, "a refused start throws")
expect(TunnelIntentStore.consumeAppInitiatedStop(now: start.addingTimeInterval(1)),
       "a refused start leaves the mark")

defaults.removePersistentDomain(forName: suite)
if failures.isEmpty {
    print("app stop mark: \(checks) checks passed")
    exit(0)
}
print("app stop mark: failed: \(failures.joined(separator: "; "))")
exit(1)
