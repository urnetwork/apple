//
//  ConnectStartHoldTests.swift
//  networkTests
//
//  The user's traffic is captured as soon as possible after Connect (owner
//  2026-12-18, "Fix all closable"; connect CODESTYLE.md, "Capture starts at
//  Connect"). Before this:
//  - the macOS extension applied its early capture only after it had taken
//    the client lease from the app's provider, up to 20 s;
//  - a start with no saved capture addresses (the process never captured), or
//    whose saved subnet was local now, captured nothing until its device was
//    up: sign-in and the platform dial, a second or two;
//  - while the sdk's start gate read a stale balance (up to 5 s), nothing
//    started and nothing held the traffic;
//  - with Provide on (iOS) the capture waited on the sdk's connect round
//    trips to the extension.
//  These pin the new order and decisions. The extension's sources are read
//  where Swift that needs NetworkExtension cannot run here.
//

import Foundation
import Testing
@testable import URnetwork

@MainActor
@Suite(.serialized)
struct ConnectStartHoldTests {

    // MARK: early capture addresses

    nonisolated private static let standIns = ["65.49.70.65", "2001:db8::65:49:70:65"]

    @Test func withNoSavedAddressesTheStartCapturesWithTheSdksDefaults() {
        let inputs = tunnelEarlyCaptureInputs(
            saved: nil,
            localIpv4Networks: ["192.168.1.20/24", "172.16.0.3/16"],
            ipv6PrefixLength: 64,
            defaultDnsServers: Self.standIns
        )
        #expect(inputs == TunnelEarlyCaptureInputs(
            ipv4Address: "10.0.0.150",
            ipv6Address: "fd00:7572:6e65::2",
            ipv6PrefixLength: 64,
            dnsServers: Self.standIns
        ))
    }

    /// connect tun.go TunnelLocalIpv4: host 150 of the smallest 10.a.b.0/24
    /// that overlaps no local network.
    @Test func theDefaultAddressFollowsConnectsRule() {
        #expect(tunnelDefaultIpv4Address(localNetworks: []) == "10.0.0.150")
        #expect(tunnelDefaultIpv4Address(localNetworks: ["10.0.0.7/24"]) == "10.0.1.150")
        #expect(tunnelDefaultIpv4Address(localNetworks: ["10.0.0.7/24", "10.0.1.9/24"]) == "10.0.2.150")
        #expect(tunnelDefaultIpv4Address(localNetworks: ["10.0.0.7/23"]) == "10.0.2.150")
        #expect(tunnelDefaultIpv4Address(localNetworks: ["10.0.9.1/16"]) == "10.1.0.150")
        // tunnels and loopback are never local networks (the caller leaves
        // them out); malformed entries are skipped
        #expect(tunnelDefaultIpv4Address(localNetworks: ["junk", "192.168.0.2/24"]) == "10.0.0.150")
        // every /24 of 10/8 local: connect's fallback
        #expect(tunnelDefaultIpv4Address(localNetworks: ["10.1.2.3/8"]) == "10.0.0.150")
    }

    @Test func savedAddressesAreKeptUnlessTheirSubnetIsLocalNow() {
        let saved = TunnelEarlyCaptureInputs(
            ipv4Address: "10.0.1.150", ipv6Address: "fd00:7572:6e65::2",
            ipv6PrefixLength: 64, dnsServers: ["192.0.2.53"]
        )
        let kept = tunnelEarlyCaptureInputs(
            saved: saved, localIpv4Networks: ["192.168.1.20/24"],
            ipv6PrefixLength: 64, defaultDnsServers: Self.standIns
        )
        #expect(kept == saved)

        // the device moved onto the saved subnet: the address moves by the
        // same rule, the rest is kept
        let moved = tunnelEarlyCaptureInputs(
            saved: saved, localIpv4Networks: ["10.0.0.3/24", "10.0.1.44/24"],
            ipv6PrefixLength: 64, defaultDnsServers: Self.standIns
        )
        var expected = saved
        expected.ipv4Address = "10.0.2.150"
        #expect(moved == expected)

        // a saved plan with no DNS takes the stand-ins: no query leaves on
        // the local network's resolver while the start holds
        var noDns = saved
        noDns.dnsServers = []
        let filled = tunnelEarlyCaptureInputs(
            saved: noDns, localIpv4Networks: [],
            ipv6PrefixLength: 64, defaultDnsServers: Self.standIns
        )
        #expect(filled.dnsServers == Self.standIns)
        #expect(filled.ipv4Address == saved.ipv4Address)
    }

    /// The early capture no longer waits for a saved plan: a connect's start
    /// always captures before its device, except over settings already
    /// applied (an in-place session restart).
    @Test func addressesAreAppliedWhenNoneAreSaved() throws {
        #expect(tunnelEarlyCaptureApplies(connectIntended: true, settingsAlreadyApplied: false))
        let provider = try Self.source("extension/PacketTunnelProvider.swift")
        let early = try Self.section(provider, from: "private func applyEarlyCaptureIfIntended(", to: "private static func localIpv4Networks(")
        // nothing returns for a missing plan any more
        #expect(!early.contains("let inputs else"))
        #expect(!early.contains("inputs: inputs"))
        try Self.expectInOrder(early, [
            "guard tunnelEarlyCaptureApplies(",
            "connectIntended: connectIntended,",
            "settingsAlreadyApplied: settingsAlreadyApplied",
            "let inputs = earlyCaptureInputs()",
            "let plan = makeEarlyCaptureSettingsPlan(inputs)",
            "self?.applyToNetworkExtension(plan)",
        ])
    }

    // MARK: macOS: early capture before the client lease

    @Test func earlyCaptureComesBeforeTheLeaseWait() throws {
        let provider = try Self.source("extension/PacketTunnelProvider.swift")
        let session = try Self.section(provider, from: "private func startSession(", to: "private func startTunnelHoldingClientLease(")
        try Self.expectInOrder(session, [
            "applyEarlyCaptureIfIntended(providerConfiguration: providerConfiguration)",
            "#if os(macOS)",
            "TunnelClientLeases.lease(instanceId: leaseInstanceId)",
            "lease.acquire(TunnelClientLeases.acquireTimeoutMilliseconds)",
            "self.startTunnelHoldingClientLease(",
        ])
        // the capture reads what the start was handed, nothing the lease
        // guards: no device, local state or client
        let early = try Self.section(provider, from: "private func applyEarlyCaptureIfIntended(", to: "private func earlyCaptureInputs(")
        for guarded in ["device", "localState", "SdkNewNetworkSpaceManager", "lease", "sessionProviderConfiguration"] {
            let code = early.split(separator: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("*") && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("/**") }
                .joined(separator: "\n")
            #expect(!code.contains(guarded), "the early capture reads \(guarded)")
        }
        #expect(early.contains("TunnelIntentOwner.fromProviderConfiguration(providerConfiguration)"))
        #expect(early.contains("TunnelIntentStore.load(fromProviderConfiguration: providerConfiguration)"))
    }

    // MARK: the hold start (the gate reads a stale balance, no tunnel up)

    @Test func theHoldStartsOptionIsRead() {
        #expect(TunnelIntentStore.startHoldsForConnect(options: TunnelIntentStore.connectHoldStartOptions()))
        let merged = TunnelIntentStore.startOptions(source: TunnelIntentStore.sourceApp)
            .merging(TunnelIntentStore.connectHoldStartOptions()) { current, _ in current }
        #expect(TunnelIntentStore.startHoldsForConnect(options: merged))
        // the app's own start of a session, and every system start, never hold
        #expect(!TunnelIntentStore.startHoldsForConnect(options: TunnelIntentStore.startOptions(source: TunnelIntentStore.sourceApp)))
        #expect(!TunnelIntentStore.startHoldsForConnect(options: nil))
        #expect(!TunnelIntentStore.startHoldsForConnect(options: [TunnelIntentStore.connectHoldOptionKey: NSNumber(value: false)]))
    }

    @Test func theHoldStartCapturesWithNoDevice() throws {
        let provider = try Self.source("extension/PacketTunnelProvider.swift")
        let start = try Self.section(provider, from: "override func startTunnel(", to: "private func startHeldForConnect(")
        try Self.expectInOrder(start, [
            "TunnelIntentStore.systemStopHoldsStart(",
            "TunnelIntentStore.startHoldsForConnect(options: options)",
            "startHeldForConnect(completionHandler: completionHandler)",
            "return",
            "startSession(",
        ])
        let held = try Self.section(provider, from: "private func startHeldForConnect(", to: "private var startIsHeldForConnect: Bool {")
        try Self.expectInOrder(held, [
            "heldForConnect = true",
            "let plan = makeEarlyCaptureSettingsPlan(earlyCaptureInputs())",
            "tunnelConnectHoldLimit",
            "self.applyToNetworkExtension(plan)",
        ])
        for never in ["startSession(", "lease", "SdkNewNetworkSpaceManager", "setConnectLocation", "TunnelIntentStore.record("] {
            #expect(!held.contains(never), "the hold start reaches \(never)")
        }
        // an admitted connect starts the session in place over it, holding
        // until the connect's destination is in the device
        let restart = try Self.section(provider, from: "private func restartSessionInPlace(", to: "private func serveRpcSessionInPlace(")
        try Self.expectInOrder(restart, [
            "let convertsConnectHold = startIsHeldForConnect",
            "scheduleConnectHoldExpiry(connectHold.begin())",
            "startSession(",
            "self.endHeldForConnect()",
            "reply(.restarted)",
        ])
    }

    /// While the gate waits with no tunnel up, the app starts the hold start;
    /// once admitted its session starts in place, never an adoption of a
    /// tunnel that runs none; refused, the tunnel stops (shouldRun false).
    @Test func theGatesWaitHoldsAndItsAnswerConvertsOrStops() {
        var state = VPNDesiredState()
        #expect(!state.shouldRun)
        state.connectHold = true
        #expect(state.shouldRun)
        #expect(state.holdOnly)
        #expect(state.capturesTraffic)
        // refused: back to the state before the tap
        state.connectHold = false
        #expect(!state.shouldRun)
        #expect(!state.capturesTraffic)

        // the kill switch keeps a session up already, which holds in place
        var killSwitch = VPNDesiredState(routeLocal: false)
        killSwitch.connectHold = true
        #expect(!killSwitch.holdOnly)
        #expect(killSwitch.shouldRun)
        #expect(!vpnRunningSessionNeedsConnectHold(
            deviceShouldRun: killSwitch.deviceShouldRun,
            deviceCapturesTraffic: killSwitch.deviceCapturesTraffic,
            connectionState: .connected
        ))

        let identity = Self.identity()
        let held: [(connectionState: VPNTunnelConnectionState, identity: VPNTunnelConfigurationIdentity?)] = [
            (connectionState: .connected, identity: identity),
        ]
        // while the gate decides: kept, not adopted, not stopped
        #expect(vpnRunningTunnelDecision(
            reset: false, syncRejected: false, capturesTraffic: true, connectEnabled: false,
            heldStart: true, holdOnly: true, candidates: held, desiredIdentity: identity
        ) == .keepHold(0))
        // admitted: the session starts in place over it, even though its
        // profile matches (an adoption would watch no session)
        #expect(vpnRunningTunnelDecision(
            reset: false, syncRejected: false, capturesTraffic: true, connectEnabled: true,
            heldStart: true, holdOnly: false, candidates: held, desiredIdentity: identity
        ) == .restartSessionInPlace(0))
        // its own start still in flight: kept until it is up
        #expect(vpnRunningTunnelDecision(
            reset: false, syncRejected: false, capturesTraffic: true, connectEnabled: true,
            heldStart: true, holdOnly: false,
            candidates: [(connectionState: .connecting, identity: identity)], desiredIdentity: identity
        ) == .keepHold(0))
        // the same running profile that is no hold start is adopted, as before
        #expect(vpnRunningTunnelDecision(
            reset: false, syncRejected: false, capturesTraffic: true, connectEnabled: true,
            candidates: held, desiredIdentity: identity
        ) == .adopt(0))
        // no tunnel up: the hold start starts
        #expect(vpnRunningTunnelDecision(
            reset: false, syncRejected: false, capturesTraffic: true, connectEnabled: false,
            heldStart: false, holdOnly: true,
            candidates: [(connectionState: .disconnected, identity: identity)], desiredIdentity: identity
        ) == .restart)
    }

    /// A refused connect stops the hold start by the app's own stop path (not
    /// the user's Disconnect: no intent recorded, the kill switch untouched),
    /// with Connect On Demand off as it started, so nothing restarts it.
    @Test func blockedRestoresThePreConnectState() throws {
        let manager = try Self.source("network/Shared/ViewModels/VPNManager.swift")
        let gate = try Self.section(manager, from: "func connectGateHold(_ event: ConnectGateHoldEvent) {", to: "private func holdRunningSession() -> Bool {")
        try Self.expectInOrder(gate, [
            "case .waiting:",
            "desiredState.connectHold = true",
            "holdRunningSession()",
            "requestVpnServiceUpdate(",
            "case .answered(let admitted):",
            "if admitted && !desiredState.connectEnabled {",
            "scheduleConnectHoldGrace()",
            "endConnectHold()",
        ])
        let end = try Self.section(manager, from: "private func endConnectHold(reconcile: Bool = true) -> Bool {", to: "#if os(iOS)\n    func scheduleBackgroundUpdate() {")
        try Self.expectInOrder(end, [
            "desiredState.connectHold = false",
            "if !desiredState.connectEnabled {",
            "TunnelConnectHoldRequest(hold: false)",
            "requestVpnServiceUpdate(force: force, coalesceBurst: false)",
        ])
        for never in ["TunnelIntentAdoption", "TunnelIntentStore.record(", "routeLocal", "setRouteLocal", "disconnect("] {
            #expect(!gate.contains(never), "the gate's hold reaches \(never)")
            #expect(!end.contains(never), "the hold's end reaches \(never)")
        }
        // the hold start's profile: enabled, Connect On Demand off
        let policy = try Self.section(manager, from: "private static func applyHoldStartPolicy(", to: "var connectOnDemandIsOn: Bool {")
        try Self.expectInOrder(policy, ["manager.isEnabled = true", "manager.isOnDemandEnabled = false", "manager.onDemandRules = nil"])
        let start = try Self.section(manager, from: "private func startHoldStart(", to: "/// Adopts the running tunnel of")
        try Self.expectInOrder(start, [
            "TunnelIntentStore.connectHoldStartOptions()",
            "holdStartRunning = true",
            "completion?(nil)",
        ])
        for never in ["startBackoff", "applyRpcSession", "finishAcceptedTunnelTransition"] {
            #expect(!start.contains(never), "the hold start reaches \(never)")
        }
        // no profile installed yet: no hold start (saving one asks the user)
        let install = try Self.section(manager, from: "case .keepHold(let heldIndex):", to: "let tunnelManager: NETunnelProviderManager")
        try Self.expectInOrder(install, ["if holdStart && index >= n {", "completion?(nil)", "return"])
    }

    // MARK: a session up only to provide (iOS)

    @Test func aSessionUpOnlyToProvideIsAskedToHold() {
        #expect(vpnRunningSessionNeedsConnectHold(deviceShouldRun: true, deviceCapturesTraffic: false, connectionState: .connected))
        #expect(vpnRunningSessionNeedsConnectHold(deviceShouldRun: true, deviceCapturesTraffic: false, connectionState: .reasserting))
        // one that captures holds already; one not up has nothing to hold in
        #expect(!vpnRunningSessionNeedsConnectHold(deviceShouldRun: true, deviceCapturesTraffic: true, connectionState: .connected))
        #expect(!vpnRunningSessionNeedsConnectHold(deviceShouldRun: true, deviceCapturesTraffic: false, connectionState: .connecting))
        #expect(!vpnRunningSessionNeedsConnectHold(deviceShouldRun: false, deviceCapturesTraffic: false, connectionState: .connected))
        #expect(!vpnRunningSessionNeedsConnectHold(deviceShouldRun: true, deviceCapturesTraffic: false, connectionState: nil))

        let request = TunnelConnectHoldRequest(hold: true)
        #expect(TunnelConnectHoldRequest.decode(request.encode()) == request)
        #expect(TunnelConnectHoldRequest.decode(TunnelConnectHoldRequest(hold: false).encode())?.hold == false)
        #expect(TunnelConnectHoldRequest.decode(TunnelReconnectRequest(rpcUnreachable: true).encode()) == nil)
        #expect(TunnelInPlaceReply.decode(TunnelInPlaceReply.held.encode()) == .held)
        #expect(TunnelInPlaceReply.decode(TunnelInPlaceReply.released.encode()) == .released)

        #expect(tunnelConnectHoldStep(hold: true, sessionStarted: true, destinationPresent: false) == .begin)
        #expect(tunnelConnectHoldStep(hold: true, sessionStarted: true, destinationPresent: true) == .destinationPresent)
        #expect(tunnelConnectHoldStep(hold: false, sessionStarted: true, destinationPresent: false) == .end)
        #expect(tunnelConnectHoldStep(hold: false, sessionStarted: true, destinationPresent: true) == .end)
        #expect(tunnelConnectHoldStep(hold: true, sessionStarted: false, destinationPresent: false) == .noSession)
    }

    @Test func aHeldSessionCapturesWithTheStandInsAndDropsItsPackets() throws {
        let device = ["192.0.2.53"]
        #expect(tunnelPlanDnsServers(capture: true, connectHeld: true, deviceServers: [], standIns: Self.standIns) == Self.standIns)
        #expect(tunnelPlanDnsServers(capture: true, connectHeld: true, deviceServers: device, standIns: Self.standIns) == device)
        #expect(tunnelPlanDnsServers(capture: true, connectHeld: false, deviceServers: [], standIns: Self.standIns).isEmpty)
        #expect(tunnelPlanDnsServers(capture: false, connectHeld: true, deviceServers: device, standIns: Self.standIns).isEmpty)

        let provider = try Self.source("extension/PacketTunnelProvider.swift")
        let plan = try Self.section(provider, from: "private func makeTunnelNetworkSettingsPlan(", to: "let build = tunnelNetworkSettings(")
        try Self.expectInOrder(plan, [
            "let connectHeld = connectHold.isHolding",
            "let capture = device.tunnelCapturesTraffic(connectIntended) || connectHeld",
            "tunnelPlanDnsServers(",
        ])
        // dropped before the device, which would send them out its local nat
        let reads = try Self.section(provider, from: "private func readToDevice(", to: "private final class TunnelJwtRefreshListener")
        try Self.expectInOrder(reads, [
            "if self.connectHold.isHolding {",
            "self.readToDevice(origin)",
            "return",
            "origin.withActiveDevice(self.packetReads)",
        ])
        // the hold ends once the connect's destination is in the device, before
        // the readiness plans
        try Self.expectInOrder(provider, [
            "let destinationPresent = device.getConnectLocation() != nil",
            "if destinationPresent && self.connectHold.end() {",
            "let next = tunnelReadiness(",
            "self.applyTunnelNetworkSettings(device: device, providerTicket: providerTicket)",
        ])
        let hold = try Self.section(provider, from: "private func connectHoldInPlace(", to: "private func scheduleConnectHoldExpiry(")
        try Self.expectInOrder(hold, [
            "if startIsHeldForConnect {",
            "switch tunnelConnectHoldStep(",
            "case .begin:",
            "connectHold.begin()",
            "scheduleConnectHoldExpiry(generation)",
            "reapplySessionSettings()",
            "case .end:",
            "if connectHold.end() {",
            "reapplySessionSettings()",
        ])
    }

    @Test func aConnectHoldEndsOnceAndItsExpiryOnlyEndsItsOwn() {
        let hold = TunnelConnectHold()
        #expect(!hold.isHolding)
        let first = hold.begin()
        #expect(hold.isHolding)
        let renewed = hold.begin()
        // a renewed hold outlives the first one's expiry
        #expect(!hold.expire(first))
        #expect(hold.isHolding)
        #expect(hold.expire(renewed))
        #expect(!hold.isHolding)
        #expect(!hold.end())

        let again = hold.begin()
        #expect(hold.end())
        #expect(!hold.end())
        // ended (the destination, a release): its expiry does nothing
        #expect(!hold.expire(again))
        #expect(!hold.isHolding)
        #expect(tunnelConnectHoldLimit == 120)
    }

    // MARK: the connect view model tells the vpn manager

    /// The start gate as the view model asks it: answers with `immediate`, or
    /// waits until the test answers.
    final class ScriptedGate: StartGate {
        let immediate: String
        private(set) var pending: ((String) -> Void)?

        init(_ immediate: String) {
            self.immediate = immediate
        }

        func admitConnect(_ gesture: String, onAnswer: @escaping (String) -> Void) -> String {
            if immediate == StartGateValues.waiting {
                pending = onAnswer
            }
            return immediate
        }

        func cancelStartWait() {
            answer(StartGateValues.ended)
        }

        func tell(insufficientBalance: Bool, pro: Bool, confirmingPurchase: Bool, balance: WidgetBalanceSnapshot?, now: Date) {}

        func answer(_ answer: String) {
            let onAnswer = pending
            pending = nil
            onAnswer?(answer)
        }
    }

    /// What the vpn manager hears, and how many connect commands had run by
    /// then. Safe for concurrent use.
    final class Recorder: @unchecked Sendable {
        private let stateLock = NSLock()
        private var eventValues: [ConnectGateHoldEvent] = []
        private var commandsAtEventValues: [Int] = []
        private var commandValues: [ConnectCommand] = []

        func event(_ event: ConnectGateHoldEvent) {
            stateLock.withLock {
                eventValues.append(event)
                commandsAtEventValues.append(commandValues.count)
            }
        }

        func command(_ command: ConnectCommand) {
            stateLock.withLock { commandValues.append(command) }
        }

        var events: [ConnectGateHoldEvent] { stateLock.withLock { eventValues } }
        var commandsAtEvents: [Int] { stateLock.withLock { commandsAtEventValues } }
        var commands: [ConnectCommand] { stateLock.withLock { commandValues } }
    }

    private static func model(_ gate: ScriptedGate, _ recorder: Recorder) -> ConnectViewModel {
        let model = ConnectViewModel()
        model.now = { Date(timeIntervalSince1970: 1_000_000) }
        model.loadCachedBalance = { nil }
        model.startGate = { gate }
        model.performConnectCommand = { command, _, _ in
            recorder.command(command)
        }
        model.readConnectionStatus = { ConnectionStatus.disconnected.rawValue }
        model.connectGateHold = { event in recorder.event(event) }
        model.updateInsufficientBalanceGuards(plan: .none, isPollingSubscriptionBalance: false)
        model.updateConnectionStatus()
        return model
    }

    @Test func anAdmittedConnectIsToldBeforeItsCommand() async {
        let recorder = Recorder()
        let model = Self.model(ScriptedGate(StartGateValues.admitted), recorder)
        model.connect()
        await model.connectCommandsSettled()
        #expect(recorder.events == [.admittedAtOnce])
        #expect(recorder.commandsAtEvents == [0])
        #expect(recorder.commands == [.connectBestAvailable])
    }

    @Test func theGatesWaitIsHeldAndAnAdmissionEndsIt() async {
        let recorder = Recorder()
        let gate = ScriptedGate(StartGateValues.waiting)
        let model = Self.model(gate, recorder)
        model.connect()
        // the hold begins before the answer, and nothing connects meanwhile
        #expect(recorder.events == [.waiting])
        #expect(model.startConnectTask != nil)
        gate.answer(StartGateValues.admitted)
        await model.startConnectTask?.value
        await model.connectCommandsSettled()
        #expect(recorder.events == [.waiting, .answered(admitted: true)])
        // told before the connect command ran
        #expect(recorder.commandsAtEvents == [0, 0])
        #expect(recorder.commands == [.connectBestAvailable])
    }

    @Test func aBlockedWaitEndsTheHoldAndConnectsNothing() async {
        let recorder = Recorder()
        let gate = ScriptedGate(StartGateValues.waiting)
        let model = Self.model(gate, recorder)
        model.connect()
        #expect(recorder.events == [.waiting])
        gate.answer(StartGateValues.blocked)
        await model.startConnectTask?.value
        await model.connectCommandsSettled()
        #expect(recorder.events == [.waiting, .answered(admitted: false)])
        #expect(recorder.commands.isEmpty)
        // the upgrade prompt opens, as before
        #expect(model.upgradeOpenedByStartConnectBlock)
    }

    @Test func aDisconnectDuringTheWaitEndsTheHoldOnce() async {
        let recorder = Recorder()
        let gate = ScriptedGate(StartGateValues.waiting)
        let model = Self.model(gate, recorder)
        model.connect()
        let task = model.startConnectTask
        model.disconnect()
        await task?.value
        await model.connectCommandsSettled()
        // the cancel's own ENDED answer does not end it twice
        #expect(recorder.events == [.waiting, .answered(admitted: false)])
        #expect(recorder.commands == [.disconnect])
    }

    @Test func anImmediateBlockHoldsNothing() async {
        let recorder = Recorder()
        let model = Self.model(ScriptedGate(StartGateValues.blocked), recorder)
        model.connect()
        await model.connectCommandsSettled()
        #expect(recorder.events.isEmpty)
        #expect(recorder.commands.isEmpty)
    }

    // MARK: helpers

    nonisolated private static func identity() -> VPNTunnelConfigurationIdentity {
        VPNTunnelConfigurationIdentity(
            rpcListenHostPort: "127.0.0.1:12000",
            rpcServerPemSha256: "server",
            rpcClientPem: "client",
            networkSpaceJson: "{}",
            instanceId: "instance"
        )
    }

    private static func source(_ relative: String) throws -> String {
        let appRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: appRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    private struct MissingSource: Error, CustomStringConvertible {
        let description: String
    }

    private static func section(_ source: String, from: String, to: String) throws -> String {
        guard let start = source.range(of: from),
              let end = source.range(of: to, range: start.upperBound..<source.endIndex) else {
            throw MissingSource(description: "no \(from) … \(to)")
        }
        return String(source[start.lowerBound..<end.lowerBound])
    }

    private static func expectInOrder(_ source: String, _ needles: [String]) throws {
        var from = source.startIndex
        for needle in needles {
            let range = source.range(of: needle, range: from..<source.endIndex)
            #expect(range != nil, "missing, or out of order: \(needle)")
            if let range { from = range.upperBound }
        }
    }
}
