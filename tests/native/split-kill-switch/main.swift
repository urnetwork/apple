// Drives the real SplitTunnelProxyPlan: with the kill switch on and the VPN
// disconnected, the packet tunnel still captures, so the excluded apps' proxy
// must run for them to get out (owner 2026-12-21: the kill switch lets
// excluded apps out). Synthetic identifiers only.
import Foundation

private var failures: [String] = []

private func expect(_ value: Bool, _ message: String) {
    if !value {
        failures.append(message)
    }
}

private let apps = ["example.synthetic.excluded"]

private func installed(running: Bool) -> SplitTunnelProxyObserved {
    SplitTunnelProxyObserved(
        configuration: SplitTunnelProxyConfiguration(excludedApps: apps),
        isInstalled: true,
        isEnabled: true,
        isRunning: running
    )
}

private func inputs(connect: Bool, killSwitch: Bool, running: Bool) -> SplitTunnelProxyInputs {
    SplitTunnelProxyInputs(
        wantedApps: apps,
        connectEnabled: connect,
        killSwitchOn: killSwitch,
        extensionState: .activated(willCompleteAfterReboot: false),
        observed: installed(running: running)
    )
}

expect(
    SplitTunnelProxyPlan.nextStep(inputs(connect: false, killSwitch: true, running: false)) == .start,
    "kill switch on, disconnected: the proxy does not start, so the excluded apps are blocked"
)
expect(
    SplitTunnelProxyPlan.nextStep(inputs(connect: false, killSwitch: true, running: true)) == .none,
    "kill switch on, disconnected: the running proxy is stopped"
)
expect(
    SplitTunnelProxyPlan.status(inputs(connect: false, killSwitch: true, running: true), failed: false) == .active,
    "kill switch on, disconnected: the Apps section does not show the proxy active"
)
expect(
    SplitTunnelProxyPlan.nextStep(inputs(connect: false, killSwitch: false, running: true)) == .stop,
    "kill switch off, disconnected: the proxy keeps running with nothing captured"
)
expect(
    SplitTunnelProxyPlan.nextStep(inputs(connect: true, killSwitch: false, running: false)) == .start,
    "connected: the proxy does not start"
)

if failures.isEmpty {
    print("PASS split kill switch")
    exit(0)
}
for message in failures {
    print("FAIL split kill switch: \(message)")
}
exit(1)
