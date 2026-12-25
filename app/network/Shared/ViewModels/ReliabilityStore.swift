//
//  ReliabilityStore.swift
//  URnetwork
//
//  Created by Claude on 8/4/26.
//

import Foundation
import SwiftUI
import URnetworkSdk

/**
 * Counters snapshot: what provider failures have cost since the last reset.
 */
struct ReliabilityMetrics: Equatable {
    var flowsOpened: Int64 = 0
    var exitLossEvents: Int64 = 0
    var flowsLostToExit: Int64 = 0
    var maxFlowsLostInOneEvent: Int64 = 0
    var meanFlowsLostPerExitLoss: Double = 0
    var recoveryCount: Int64 = 0
    var recoveryMissed: Int64 = 0
    var recoveryMeanMillis: Int64 = 0
    var recoveryMaxMillis: Int64 = 0
    var recoveryPending: Int32 = 0
    var dialFailuresIntercepted: Int64 = 0
    var flowsReraced: Int64 = 0
    var flowsRebound: Int64 = 0
    var rebindsAccepted: Int64 = 0
    var rebindsRedialed: Int64 = 0
    var verdictsHeldUplinkStale: Int64 = 0
    var verdictsHeldTransportDown: Int64 = 0
    var removalsDeferred: Int64 = 0
    var probesSent: Int64 = 0
    var probesAnswered: Int64 = 0
    var providersQualified: Int64 = 0
    var busyProbesSent: Int64 = 0
    var busyProbesAcquitted: Int64 = 0
    var schedulerPausesDetected: Int64 = 0
    var groupsFollowed: Int64 = 0
    var groupsScattered: Int64 = 0

    init() {}

    init(_ metrics: SdkReliabilityMetrics) {
        flowsOpened = metrics.flowsOpened
        exitLossEvents = metrics.exitLossEvents
        flowsLostToExit = metrics.flowsLostToExit
        maxFlowsLostInOneEvent = metrics.maxFlowsLostInOneEvent
        meanFlowsLostPerExitLoss = metrics.meanFlowsLostPerExitLoss
        recoveryCount = metrics.recoveryCount
        recoveryMissed = metrics.recoveryMissed
        recoveryMeanMillis = metrics.recoveryMeanMillis
        recoveryMaxMillis = metrics.recoveryMaxMillis
        recoveryPending = metrics.recoveryPending
        dialFailuresIntercepted = metrics.dialFailuresIntercepted
        flowsReraced = metrics.flowsReraced
        flowsRebound = metrics.flowsRebound
        rebindsAccepted = metrics.rebindsAccepted
        rebindsRedialed = metrics.rebindsRedialed
        verdictsHeldUplinkStale = metrics.verdictsHeldUplinkStale
        verdictsHeldTransportDown = metrics.verdictsHeldTransportDown
        removalsDeferred = metrics.removalsDeferred
        probesSent = metrics.probesSent
        probesAnswered = metrics.probesAnswered
        providersQualified = metrics.providersQualified
        busyProbesSent = metrics.busyProbesSent
        busyProbesAcquitted = metrics.busyProbesAcquitted
        schedulerPausesDetected = metrics.schedulerPausesDetected
        groupsFollowed = metrics.groupsFollowed
        groupsScattered = metrics.groupsScattered
    }
}

/**
 * One provider channel, as shown in the developer screen exit readout.
 */
struct ReliabilityExit: Identifiable, Equatable {
    let id: String
    // "quality", "speed", or "" for auto
    let windowType: String
    let warning: Bool
    let quarantined: Bool
    // WHY the exit is warned, named by the go side. Rendered verbatim so
    // causes added later ("silent", ...) display without an app update
    let warningCause: String
    let done: Bool
    let p2pOnly: Bool
    let flowCount: Int32
    let dialFailureCount: Int32
    let tier: Int32
    let effectiveTier: Int32
    let proven: Bool
    // seconds since last proven; -1 is never
    let probeAgeSeconds: Int64
    // the provider's diagnostics have arrived; before them nothing is known
    // about its policy
    let providerDiagnosticsAvailable: Bool
    // the built-in security rules generation the provider enforces; 0 is
    // unknown (a provider from before the field, or a custom policy)
    let providerSecurityPolicyGeneration: Int64

    /**
     * nil for an exit with no client id. The go side always populates one, so
     * this is latent -- but substituting a fresh uuid would mint a new ForEach
     * identity on every 5s poll, rebuilding the row.
     */
    init?(_ exit: SdkExit) {
        guard let clientId = exit.clientId?.idStr, !clientId.isEmpty else {
            return nil
        }
        id = clientId
        windowType = exit.windowType
        warning = exit.warning
        quarantined = exit.quarantined
        warningCause = exit.warningCause
        done = exit.done
        p2pOnly = exit.p2pOnly
        flowCount = exit.flowCount
        dialFailureCount = exit.dialFailureCount
        tier = exit.tier
        effectiveTier = exit.effectiveTier
        proven = exit.proven
        probeAgeSeconds = exit.probeAgeSeconds
        providerDiagnosticsAvailable = exit.providerDiagnosticsAvailable
        providerSecurityPolicyGeneration = exit.providerSecurityPolicyGeneration
    }

    /**
     * A short label that actually distinguishes one exit from another. Client
     * ids are ULIDs: the leading characters encode creation time, and the
     * channels in a window are opened within milliseconds of each other, so a
     * leading substring renders every row identical. The entropy is in the
     * tail.
     */
    var label: String {
        String(id.suffix(8))
    }

    /**
     * The one-line state summary: window type, tier (with the effective-tier
     * demotion when selection has demoted the exit), the warning state by
     * name, and the lifecycle chips. Every word comes from the string catalog
     * (the dev_state_* keys the Windows and Linux pages use), except the
     * tokens the sdk names: the window type and the warning cause pass through
     * verbatim, so new ones display without an app update.
     */
    var stateLine: String {
        // the sdk's window type token; an exit with none reads as the sdk's
        // auto window type
        var parts: [String] = [windowType.isEmpty ? SdkWindowTypeAuto : windowType]

        // the platform's rank for this provider. only the best rank present is
        // raced until it is at the flow cap, so a tier above the minimum with
        // 0 flows is a spare, not a failure. effectiveTier is the rank
        // selection actually uses (tier plus live demerits); when it differs
        // the exit is demoted and "N→M" makes that visible
        var tierValue = "\(tier)"
        if tier < effectiveTier {
            tierValue += "→\(effectiveTier)"
        }
        parts.append(String(localized: "tier \(tierValue)"))

        // benched is a quarantine (a soft verdict held against a loaded exit:
        // it stops taking new placements while its flows keep running, and
        // receive progress acquits it); otherwise the resize pass's cause
        // string, verbatim
        if quarantined {
            parts.append(String(localized: "benched"))
        } else if warning {
            parts.append(warningCause.isEmpty ? String(localized: "warned") : warningCause)
        }
        if done {
            parts.append(String(localized: "done"))
        }
        if p2pOnly {
            parts.append(String(localized: "p2p"))
        }
        // a probe pass (or the exit's own traffic) proved this provider dials
        // real destinations within the qualification window. Absence of the
        // chip is "not yet proven", never "bad"
        if proven {
            parts.append(String(localized: "proven"))
        }
        return parts.joined(separator: " · ")
    }

    /**
     * The policy line under the state line: the built-in security rules
     * generation the exit's provider enforces (connect
     * SecurityPolicyRulesGeneration). Connect raises the number with every
     * reviewed rules change, so an exit with a lower number than the others
     * runs a provider with older rules, which can drop flows this device's
     * rules admit. "unknown" is a provider that reports its policy without a
     * generation (it predates the field or runs a custom policy); nil is no
     * diagnostics from the provider yet. The sdk never sends a negative
     * generation.
     */
    var policyGenerationLine: String? {
        guard providerDiagnosticsAvailable else {
            return nil
        }
        guard 0 < providerSecurityPolicyGeneration else {
            return String(localized: "policy generation unknown")
        }
        return String(localized: "policy generation \(providerSecurityPolicyGeneration)")
    }
}

private func mapExits(_ list: SdkExitList?) -> [ReliabilityExit] {
    guard let list = list else {
        return []
    }
    var exits: [ReliabilityExit] = []
    exits.reserveCapacity(list.len())
    for i in 0..<list.len() {
        if let exit = list.get(i), let row = ReliabilityExit(exit) {
            exits.append(row)
        }
    }
    return exits
}

/**
 * Publishes the live reliability surface for the developer screen: the
 * counters and the per-exit readout. Read-only: the app overrides none of the
 * connection's reliability settings.
 *
 * Every DeviceRemote call here is a synchronous rpc round trip to the packet
 * tunnel extension, so they all run off the main actor, serialized on one
 * queue (see `bridgeQueue`). The screen's 5s poll runs only while the screen
 * is visible (`setActive`) and a device is set; everything tolerates
 * `device == nil` (tunnel down) and a replaced device object (extension
 * restart) mid-flight.
 *
 * `connected` is false whenever the extension has no multi client -- which on
 * iOS is NOT the same as "no device": the DeviceRemote is created at login and
 * outlives every tunnel session, so a non-nil device says nothing about
 * whether there is anything to measure.
 */
@MainActor
class ReliabilityStore: ObservableObject {

    /**
     * how often the developer screen re-reads the reliability surface while
     * open. The counters move on their own -- a stalled exit takes seconds to
     * be detected -- and without polling a stale zero reads as "no provider
     * failures" rather than "nothing measured yet"
     */
    static let pollInterval: TimeInterval = 5

    /**
     * There is a multi client behind the bridge: the device answers its
     * effective settings, and nil while the tunnel is down, when the screen
     * shows a connect hint. This is the ONLY honest connected signal on iOS:
     * the device itself is created at login and exists whether or not the
     * tunnel is up.
     */
    @Published private(set) var connected = false
    @Published private(set) var metrics: ReliabilityMetrics? = nil
    @Published private(set) var exits: [ReliabilityExit] = []

    private var device: SdkDeviceRemote?

    /**
     * Every DeviceRemote call runs here: off the main thread, and serialized,
     * so a read never overlaps the reset of the counters.
     */
    private let bridgeQueue = DispatchQueue(label: "com.urnetwork.ReliabilityStore.bridge")

    // true while the developer screen is visible
    private var active = false
    private var pollTimer: Timer?

    // bumped on every setup/reset so a refresh that started against an old
    // device (or before a reset) can never publish over newer state
    private var generation = 0

    deinit {
        pollTimer?.invalidate()
    }

    func setup(_ device: SdkDeviceRemote) {
        reset()

        self.device = device
        refresh()
        if active {
            startPolling()
        }
    }

    func reset() {
        generation += 1
        stopPolling()
        device = nil

        connected = false
        metrics = nil
        exits = []
    }

    /**
     * the developer screen reports its visibility; the poll runs only while
     * visible and is cancelled the moment the screen goes away
     */
    func setActive(_ nextActive: Bool) {
        guard active != nextActive else {
            return
        }
        active = nextActive
        if active {
            refresh()
            startPolling()
        } else {
            stopPolling()
        }
    }

    private func startPolling() {
        guard active, device != nil, pollTimer == nil else {
            return
        }
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        // .common: the default mode is suspended while the form is being
        // scrolled, which is exactly when the counters are being watched
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    func refresh() {
        guard let device = self.device else {
            return
        }
        let generation = self.generation
        bridgeQueue.async { [weak self] in
            // each getter is a synchronous rpc round trip; never on the main
            // actor. The settings are nil with no multi client behind the
            // bridge; metrics and the exit list honestly degrade to zeros and
            // empty
            let connected = device.getReliabilitySettings() != nil
            let metrics = device.getReliabilityMetrics().map { ReliabilityMetrics($0) }
            let exits = mapExits(device.getExits())
            Task { @MainActor [weak self] in
                self?.publish(
                    connected: connected,
                    metrics: metrics,
                    exits: exits,
                    generation: generation
                )
            }
        }
    }

    private func publish(
        connected: Bool,
        metrics: ReliabilityMetrics?,
        exits: [ReliabilityExit],
        generation: Int
    ) {
        guard generation == self.generation else {
            return
        }
        if connected != self.connected {
            self.connected = connected
        }
        if metrics != self.metrics {
            self.metrics = metrics
        }
        if exits != self.exits {
            self.exits = exits
        }
    }

    /**
     * Zeroes the counters, so a run starts clean. It changes nothing about
     * the connection.
     */
    func resetMetrics() {
        guard let device = self.device else {
            return
        }
        bridgeQueue.async { [weak self] in
            _ = device.resetReliabilityMetrics()
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }
}
