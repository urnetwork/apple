// Runs the real provider host and provide power store against the synthetic
// NetworkExtension. Barriers are explicit load completions and turns of the
// main queue, never timing.
//
// What the 2026.12.3 crashes came from: the host observed every connection
// object in the process and, on every notification, loaded the profiles and,
// for a connected one, messaged the tunnel. A load's new connection objects
// post their status, so each load started the next, while the tunnel was
// sent a message per notification. The store messaged the tunnel on every
// connected notification of any connection object.
import Foundation
import NetworkExtension
import URnetworkSdk

struct FixtureError: Error {}

let connectDate = Date(timeIntervalSince1970: 1_800_000_000)
let reconnectDate = Date(timeIntervalSince1970: 1_800_000_600)
let identityMessage = "client-identity"
let powerMessage = "provide-power-mode:"

/// Lets everything queued on the main queue run, as far as it goes.
@MainActor func drain() async {
    for _ in 0..<8 {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}

/// Completes the loads in flight one at a time, with the main queue drained
/// after each, until none is left or `limit` completed. A load that makes the
/// next one keeps this going to the limit.
@MainActor func completeLoads(limit: Int) async -> Int {
    var completed = 0
    while completed < limit, TunnelCalls.completeLoad() {
        completed += 1
        await drain()
    }
    return completed
}

/// Status notifications of connection objects that are not the owner's: a
/// load of the same profile elsewhere in the app, and the split tunnel's
/// transparent proxy.
@MainActor func otherConnectionsStorm(_ profile: FakeProfile, count: Int) async {
    let others = (0..<count / 2).map { _ in profile.otherConnection() }
    for other in others {
        NotificationCenter.default.post(name: .NEVPNStatusDidChange, object: other)
    }
    let splitTunnel = NETunnelProviderSession()
    splitTunnel.status = .connected
    splitTunnel.connectedDate = reconnectDate
    for _ in 0..<(count - others.count) {
        NotificationCenter.default.post(name: .NEVPNStatusDidChange, object: splitTunnel)
    }
    await drain()
    withExtendedLifetime(others) {}
}

/// The profile's status, read again `count` times by every live connection
/// object of the profile, each posting it.
@MainActor func ownStatusRepeats(_ profile: FakeProfile, _ status: NEVPNStatus, _ date: Date?, count: Int) async {
    for _ in 0..<count {
        profile.set(status: status, connectedDate: date)
    }
    await drain()
}

/// The owner's start, its storms, a reconnect and its reloads. `messagePrefix`
/// is the message the owner sends a tunnel that connected.
@MainActor func checkOwner(_ name: String, messagePrefix: String, start: () -> AnyObject?) async {
    TunnelCalls.reset()
    let profile = FakeProfile(
        providerBundleIdentifier: TunnelProviderIdentity.bundleIdentifier,
        status: .connected,
        connectedDate: connectDate
    )
    TunnelCalls.profiles = [profile]
    let owner = start()
    Checks.expect(owner != nil, "\(name) did not start")
    Checks.expect(TunnelCalls.loadsStarted == 1, "\(name) started \(TunnelCalls.loadsStarted) loads, want one")

    // the start's load completes, and its connection object posts the status
    // it read: that does not start another load
    let startCompleted = await completeLoads(limit: 50)
    Checks.expect(startCompleted == 1,
                  "\(name): the start's load fed more loads: \(startCompleted) completed, \(TunnelCalls.loadsInFlight) in flight")
    Checks.expect(TunnelCalls.messageCount(messagePrefix) == 1,
                  "\(name) sent the running tunnel \(TunnelCalls.messageCount(messagePrefix)) messages at start, want one")
    if name == "provider host" {
        Checks.expect(SdkAppProvider.last?.tunnelStatuses.last == SdkAppProviderTunnelStatusConnected,
                      "provider host reported \(SdkAppProvider.last?.tunnelStatuses.last ?? "nothing"), want connected")
    }
    // drop the leftovers of a run that loads on every notification, so each
    // part below counts its own
    while TunnelCalls.completeLoad() {}
    await drain()

    // a storm of status notifications from connection objects not its own
    var loads = TunnelCalls.loadsStarted
    var messages = TunnelCalls.messages.count
    await otherConnectionsStorm(profile, count: 1000)
    Checks.expect(TunnelCalls.loadsStarted == loads,
                  "\(name): 1000 notifications of other connections started \(TunnelCalls.loadsStarted - loads) loads")
    Checks.expect(TunnelCalls.messages.count == messages,
                  "\(name): 1000 notifications of other connections sent \(TunnelCalls.messages.count - messages) messages")
    while TunnelCalls.completeLoad() {}
    await drain()

    // its own connection reports the same connect again and again
    loads = TunnelCalls.loadsStarted
    messages = TunnelCalls.messages.count
    let maxInFlightBefore = TunnelCalls.maxLoadsInFlight
    await ownStatusRepeats(profile, .connected, connectDate, count: 1000)
    Checks.expect(TunnelCalls.loadsStarted == loads,
                  "\(name): 1000 repeats of its own status started \(TunnelCalls.loadsStarted - loads) loads")
    Checks.expect(TunnelCalls.loadsInFlight <= 1,
                  "\(name): 1000 repeats of its own status left \(TunnelCalls.loadsInFlight) loads in flight")
    Checks.expect(TunnelCalls.messages.count == messages,
                  "\(name): 1000 repeats of the connect sent \(TunnelCalls.messages.count - messages) messages, want none")
    while TunnelCalls.completeLoad() {}
    await drain()

    // a disconnect and a new connect, reported many times: one message
    messages = TunnelCalls.messageCount(messagePrefix)
    await ownStatusRepeats(profile, .disconnected, nil, count: 1)
    await ownStatusRepeats(profile, .connecting, nil, count: 1)
    await ownStatusRepeats(profile, .connected, reconnectDate, count: 1000)
    Checks.expect(TunnelCalls.messageCount(messagePrefix) == messages + 1,
                  "\(name): a reconnect reported 1000 times sent \(TunnelCalls.messageCount(messagePrefix) - messages) messages, want one")
    if name == "provider host" {
        let statuses = SdkAppProvider.last?.tunnelStatuses ?? []
        Checks.expect(statuses.contains(SdkAppProviderTunnelStatusDisconnected) && statuses.last == SdkAppProviderTunnelStatusConnected,
                      "provider host did not follow its own connection: \(statuses.suffix(3))")
    }
    while TunnelCalls.completeLoad() {}
    await drain()

    // a storm of configuration changes: one load in flight, one queued
    loads = TunnelCalls.loadsStarted
    messages = TunnelCalls.messages.count
    for _ in 0..<1000 {
        NotificationCenter.default.post(name: .NEVPNConfigurationChange, object: nil)
    }
    await drain()
    Checks.expect(TunnelCalls.loadsInFlight == 1,
                  "\(name): 1000 configuration changes put \(TunnelCalls.loadsInFlight) loads in flight, want one")
    let changeCompleted = await completeLoads(limit: 50)
    Checks.expect(changeCompleted == 2,
                  "\(name): 1000 configuration changes made \(changeCompleted) loads, want the running one and one queued")
    Checks.expect(TunnelCalls.messages.count == messages,
                  "\(name): reloads of the connected profile sent \(TunnelCalls.messages.count - messages) messages, want none")
    Checks.expect(TunnelCalls.maxLoadsInFlight <= max(1, maxInFlightBefore),
                  "\(name) had \(TunnelCalls.maxLoadsInFlight) loads in flight at once")
    while TunnelCalls.completeLoad() {}
    await drain()

    // a reload whose new connection object has not read the status when the
    // load completes, then reads it: the same connect, no message
    TunnelCalls.statusReadAtLoad = false
    messages = TunnelCalls.messages.count
    NotificationCenter.default.post(name: .NEVPNConfigurationChange, object: nil)
    await drain()
    let unreadCompleted = await completeLoads(limit: 50)
    Checks.expect(unreadCompleted == 1, "\(name): a reload read late made \(unreadCompleted) loads, want one")
    Checks.expect(TunnelCalls.messages.count == messages,
                  "\(name): a reload read late sent \(TunnelCalls.messages.count - messages) messages, want none")
    TunnelCalls.statusReadAtLoad = true
    while TunnelCalls.completeLoad() {}
    await drain()

    withExtendedLifetime(owner) {}
}

/// A load that fails is not retried per notification, and the connections
/// from before stay observed. Last for an owner: the retry after the backoff
/// must not land in a later check, so the owner closes right after.
@MainActor func checkFailedLoad(_ name: String) async {
    let profile = TunnelCalls.profiles[0]
    TunnelCalls.loadError = FixtureError()
    NotificationCenter.default.post(name: .NEVPNConfigurationChange, object: nil)
    await drain()
    let failedCompleted = await completeLoads(limit: 50)
    Checks.expect(failedCompleted == 1, "\(name): a failed load made \(failedCompleted) loads, want one")
    if name == "provider host" {
        Checks.expect(SdkAppProvider.last?.tunnelStatuses.last == SdkAppProviderTunnelStatusUnknown,
                      "provider host reported \(SdkAppProvider.last?.tunnelStatuses.last ?? "nothing") for a failed load, want unknown")
    }
    let loads = TunnelCalls.loadsStarted
    let messages = TunnelCalls.messages.count
    await ownStatusRepeats(profile, .connected, reconnectDate, count: 1000)
    await otherConnectionsStorm(profile, count: 1000)
    Checks.expect(TunnelCalls.loadsStarted == loads,
                  "\(name): after a failed load, 2000 notifications started \(TunnelCalls.loadsStarted - loads) loads")
    Checks.expect(TunnelCalls.messages.count == messages,
                  "\(name): after a failed load, 2000 notifications sent \(TunnelCalls.messages.count - messages) messages")
    if name == "provider host" {
        Checks.expect(SdkAppProvider.last?.tunnelStatuses.last == SdkAppProviderTunnelStatusConnected,
                      "provider host stopped following its connection after a failed load")
    }
    TunnelCalls.loadError = nil
    while TunnelCalls.completeLoad() {}
    await drain()
}

/// The macOS provider host: its start, the storms, a reconnect and the
/// reloads, a failed load, and its close.
@MainActor func providerHostScenario() async {
    var host: AppProviderHost?
    await checkOwner("provider host", messagePrefix: identityMessage) {
        host = AppProviderHost()
        return host
    }
    await checkFailedLoad("provider host")
    // closed, it neither loads nor messages
    let profile = TunnelCalls.profiles[0]
    let loads = TunnelCalls.loadsStarted
    let messages = TunnelCalls.messages.count
    host?.close()
    host = nil
    await ownStatusRepeats(profile, .connected, Date(timeIntervalSince1970: 1_800_001_200), count: 10)
    NotificationCenter.default.post(name: .NEVPNConfigurationChange, object: nil)
    await drain()
    Checks.expect(TunnelCalls.loadsStarted == loads && TunnelCalls.messages.count == messages,
                  "a closed provider host loaded or messaged")
}

/// The provide power store (iOS and macOS): its start, the storms, a
/// reconnect and the reloads, the foreground, and a failed load.
@MainActor func providePowerStoreScenario() async {
    var store: ProvidePowerStore?
    await checkOwner("provide power store", messagePrefix: powerMessage) {
        store = ProvidePowerStore()
        return store
    }
    // the foreground hands the running tunnel the mode without a load
    let foregroundLoads = TunnelCalls.loadsStarted
    let foregroundMessages = TunnelCalls.messageCount(powerMessage)
    store?.applicationDidBecomeActive()
    await drain()
    Checks.expect(TunnelCalls.loadsStarted == foregroundLoads,
                  "the foreground started \(TunnelCalls.loadsStarted - foregroundLoads) loads, want none")
    Checks.expect(TunnelCalls.messageCount(powerMessage) == foregroundMessages + 1,
                  "the foreground sent \(TunnelCalls.messageCount(powerMessage) - foregroundMessages) mode messages, want one")
    await checkFailedLoad("provide power store")
    store = nil
}

/// Both, as the macOS app runs them: one load each at start, and neither
/// one's loads make the other load.
@MainActor func hostAndStoreScenario() async {
    TunnelCalls.reset()
    let shared = FakeProfile(
        providerBundleIdentifier: TunnelProviderIdentity.bundleIdentifier,
        status: .connected,
        connectedDate: connectDate
    )
    TunnelCalls.profiles = [shared]
    let bothHost = AppProviderHost()
    let bothStore = ProvidePowerStore()
    let bothCompleted = await completeLoads(limit: 50)
    Checks.expect(bothCompleted == 2,
                  "the host and the store made \(bothCompleted) loads between them, want one each")
    Checks.expect(TunnelCalls.messageCount(identityMessage) == 1 && TunnelCalls.messageCount(powerMessage) == 1,
                  "the host and the store sent \(TunnelCalls.messageCount(identityMessage)) identity and \(TunnelCalls.messageCount(powerMessage)) mode messages at start, want one each")
    withExtendedLifetime((bothHost, bothStore)) {}
    bothHost?.close()
}

/// The iOS loop of TestFlight 2026.12.13: the extension died as it started,
/// and the app started it again every few seconds. Each start saves the
/// profile twice (Connect On Demand off, then the new configuration), each a
/// configuration change, and the status runs connecting, then disconnected.
/// The store reads the profiles again on the changes, as it must to see a
/// profile come or go, but the real NetworkExtension never lets a connection
/// object go, so those reads must make none: the app's live connection
/// objects grew from 429 to 738 in 12 minutes of restarts.
@MainActor func restartLoopScenario() async {
    TunnelCalls.reset()
    let profile = FakeProfile(
        providerBundleIdentifier: TunnelProviderIdentity.bundleIdentifier,
        status: .disconnected,
        connectedDate: nil
    )
    TunnelCalls.profiles = [profile]
    let store = ProvidePowerStore()
    _ = await completeLoads(limit: 50)
    let startConnections = TunnelCalls.connectionsMade
    Checks.expect(startConnections == 1,
                  "the store's start made \(startConnections) connection objects, want one")

    let restarts = 88
    let loads = TunnelCalls.loadsStarted
    for _ in 0..<restarts {
        NotificationCenter.default.post(name: .NEVPNConfigurationChange, object: nil)
        NotificationCenter.default.post(name: .NEVPNConfigurationChange, object: nil)
        await ownStatusRepeats(profile, .connecting, nil, count: 1)
        _ = await completeLoads(limit: 50)
        await ownStatusRepeats(profile, .disconnected, nil, count: 1)
    }
    while TunnelCalls.completeLoad() {}
    await drain()
    Checks.expect(TunnelCalls.connectionsMade == startConnections,
                  "\(restarts) restarts made \(TunnelCalls.connectionsMade - startConnections) connection objects, want none")
    Checks.expect(TunnelCalls.wholeLoadsStarted == 1,
                  "\(restarts) restarts read the profiles whole \(TunnelCalls.wholeLoadsStarted) times, want once, at the start")
    Checks.expect(restarts <= TunnelCalls.loadsStarted - loads,
                  "\(restarts) restarts read the profiles \(TunnelCalls.loadsStarted - loads) times: the store stopped following configuration changes")
    withExtendedLifetime(store) {}
}

/// One scenario per process, named by the only argument, so each starts from
/// a fresh process and the Go tests report each on its own.
@main struct TunnelStatusObservers {
    @MainActor static func main() async {
        HardwareNoVPNLaunchContract.current = .production
        let scenario = CommandLine.arguments.count == 2 ? CommandLine.arguments[1] : ""
        switch scenario {
        case "provider-host":
            await providerHostScenario()
        case "provide-power-store":
            await providePowerStoreScenario()
        case "host-and-store":
            await hostAndStoreScenario()
        case "restart-loop":
            await restartLoopScenario()
        default:
            fputs("usage: tunnel-status provider-host|provide-power-store|host-and-store|restart-loop\n", stderr)
            exit(2)
        }
        Checks.finish("tunnel status observers, \(scenario)")
    }
}
