//
//  BlockActionsStore.swift
//  URnetwork
//
//  Created by Brien Colwell on 7/8/26.
//

import Foundation
import SwiftUI
import URnetworkSdk

private class BlockActionsListener: NSObject, SdkBlockActionsListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func blockActionsChanged() {
        callback()
    }
}

private class BlockActionStatsListener: NSObject, SdkBlockActionStatsListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func blockActionStatsChanged() {
        callback()
    }
}

/**
 * Publishes the live block action window and the block stats. The split
 * rules are the sdk's split rules view controller's (SplitRulesStore).
 */
@MainActor
class BlockActionsStore: ObservableObject {

    /**
     * newest first
     */
    @Published private(set) var blockActions: [BlockActionItem] = []
    @Published private(set) var allowedCount: Int = 0
    @Published private(set) var blockedCount: Int = 0

    private var device: SdkDeviceRemote?
    private var blockActionViewController: SdkBlockActionViewController?

    private var blockActionsSub: SdkSubProtocol?
    private var blockActionStatsSub: SdkSubProtocol?

    /**
     * the live destination->exit attribution, joined onto each cluster's ips
     * in `updateBlockActions`: destination ip -> short client ids of the
     * exits CURRENTLY carrying flows to it, after any re-race or rebind
     */
    private var exitsByIp: [String: Set<String>] = [:]
    private var actionProjection = BlockActionsProjection()

    // the exit-attribution re-poll: flows re-race and rebind between
    // block-action events, so the join is refreshed on a slow tick as well,
    // active only while a consuming view is visible AND the app is
    // presenting it -- a row growing a second exit chip mid-session is
    // exactly the observation this feature exists for
    private var exitAttributionTimer: Timer?
    // the consuming view is mounted
    private var exitAttributionVisible = false
    // the app is backgrounded, or its window is hidden/occluded
    private var exitAttributionSuspended = false
    // one refresh is in flight; `wanted` records a request that arrived
    // while it was, so the coalescer has a trailing edge and the last
    // request is never dropped
    private var exitAttributionRefreshing = false
    private var exitAttributionWanted = false
    // when the last rpc actually went out, for the rate floor in
    // refreshExitAttribution. Cleared with the rest of the attribution state
    // so a new device starts fresh rather than inheriting a cooldown.
    private var exitAttributionLastFetch: Date?

    // bumped on every setup/reset so a refresh that started against an old
    // device (or before a reset) can never publish over newer state, and a
    // report from a retired listener changes nothing
    private var generation = 0

    // the device's subs and the controller close here, off the main actor
    // (DeviceStores)
    private let deviceWorkQueue: DispatchQueue

    private static let exitAttributionInterval: TimeInterval = 5.0

    private var exitAttributionActive: Bool {
        exitAttributionVisible && !exitAttributionSuspended
    }

    init(deviceWorkQueue: DispatchQueue = newDeviceWorkQueue()) {
        self.deviceWorkQueue = deviceWorkQueue
    }

    deinit {
        exitAttributionTimer?.invalidate()
    }

    func setup(_ device: SdkDeviceRemote) {
        reset()

        self.device = device

        guard let blockActionViewController = device.openBlockActionViewController() else {
            return
        }
        self.blockActionViewController = blockActionViewController

        let generation = self.generation
        self.blockActionsSub = blockActionViewController.add(BlockActionsListener { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else {
                    return
                }
                self.updateBlockActions()
                // new flows race and bind as routing decisions land, so the
                // attribution join re-pulls with the burst too
                self.refreshExitAttribution()
            }
        })
        self.blockActionStatsSub = blockActionViewController.add(BlockActionStatsListener { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else {
                    return
                }
                self.updateBlockStats()
            }
        })
        updateBlockActions()
        updateBlockStats()
        // the view's visibility survives a device swap; pick the poll back up
        applyExitAttributionActive()
    }

    /// Makes no call on the device: its subs and the controller's close,
    /// which removes the controller's listeners from the device, take the
    /// device's state lock and run on the device work queue (DeviceStores).
    func reset() {
        generation += 1
        stopExitAttributionTimer()
        // the flag belongs to the generation that is ending: an rpc still in
        // flight can no longer publish, so leaving it set would wedge every
        // later refresh
        exitAttributionRefreshing = false
        exitAttributionWanted = false
        exitAttributionLastFetch = nil

        // the controller's own listeners
        blockActionsSub?.close()
        blockActionsSub = nil
        blockActionStatsSub?.close()
        blockActionStatsSub = nil
        let device = self.device
        let blockActionViewController = self.blockActionViewController
        closeOnDeviceWorkQueue(deviceWorkQueue, []) {
            if let blockActionViewController {
                if let device {
                    device.close(blockActionViewController)
                } else {
                    blockActionViewController.close()
                }
            }
        }
        self.blockActionViewController = nil
        self.device = nil

        blockActions = []
        allowedCount = 0
        blockedCount = 0
        exitsByIp = [:]
        actionProjection.clear()
    }

    /**
     * the consuming view reports its visibility; the join is a pull into the
     * extension, so there is no reason to keep it fresh with nothing
     * rendering it
     */
    func setExitAttributionActive(_ nextVisible: Bool) {
        guard exitAttributionVisible != nextVisible else {
            return
        }
        exitAttributionVisible = nextVisible
        applyExitAttributionActive()
    }

    /**
     * the app stopped presenting the view (backgrounded on iOS; window
     * hidden, miniaturized or occluded on macOS). A mounted view is not a
     * presented one -- SwiftUI does not unmount a sheet to background the
     * app, so without this the poll would keep hitting the extension from
     * behind a hidden window (android suspends the same job on the process
     * lifecycle's STOP)
     */
    func setExitAttributionSuspended(_ nextSuspended: Bool) {
        guard exitAttributionSuspended != nextSuspended else {
            return
        }
        exitAttributionSuspended = nextSuspended
        applyExitAttributionActive()
    }

    private func applyExitAttributionActive() {
        if exitAttributionActive {
            refreshExitAttribution()
            startExitAttributionTimer()
        } else {
            stopExitAttributionTimer()
        }
    }

    private func startExitAttributionTimer() {
        guard exitAttributionActive, device != nil, exitAttributionTimer == nil else {
            return
        }
        let timer = Timer(
            timeInterval: Self.exitAttributionInterval,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickExitAttribution()
            }
        }
        // .common: the default mode is suspended while the activity list is
        // being scrolled, which is exactly when these chips are watched
        RunLoop.main.add(timer, forMode: .common)
        exitAttributionTimer = timer
    }

    private func stopExitAttributionTimer() {
        exitAttributionTimer?.invalidate()
        exitAttributionTimer = nil
    }

    /**
     * the 5s tick. With no rows on screen there is nothing to attribute, so
     * the tick costs no rpc (android skips the same way)
     */
    private func tickExitAttribution() {
        guard !blockActions.isEmpty else {
            return
        }
        refreshExitAttribution()
    }

    /**
     * Re-pulls the destination->exit join and rebuilds the rows when it
     * moved. The readout is an rpc into the extension, so it runs off the
     * main thread; at most one is in flight, and a request that arrives
     * while one is running fires again when it lands
     */
    private func refreshExitAttribution() {
        guard exitAttributionActive, let device = self.device else {
            return
        }
        guard !exitAttributionRefreshing else {
            exitAttributionWanted = true
            return
        }
        // rate floor. Block actions flush on connect's 1s event epoch, so the
        // event-driven path alone would fire this ~5x the designed rate while
        // browsing -- and each call walks the whole live-flow table under the
        // datapath lock on the far side. The periodic tick is already running
        // at exactly the freshness this feature promises, so a too-soon
        // request is dropped rather than queued: the next tick, at most
        // exitAttributionInterval away, does the work.
        if let last = exitAttributionLastFetch,
            Date().timeIntervalSince(last) < Self.exitAttributionInterval
        {
            return
        }
        exitAttributionLastFetch = Date()
        exitAttributionRefreshing = true
        let generation = self.generation
        Task { [weak self] in
            // fetchExitsByIp is nonisolated: the synchronous rpc round trip
            // never runs on the main actor
            let exitsByIp = await Self.fetchExitsByIp(device)
            self?.publishExitAttribution(exitsByIp, generation: generation)
        }
    }

    private func publishExitAttribution(_ exitsByIp: [String: Set<String>], generation: Int) {
        guard generation == self.generation else {
            // a setup/reset landed while the rpc was in flight; that reset
            // already cleared the in-flight flag for the new generation
            return
        }
        exitAttributionRefreshing = false
        if self.exitsByIp != exitsByIp {
            self.exitsByIp = exitsByIp
            // Rebind the live chips without fetching/collapsing unchanged rows.
            publishBlockActions(actionProjection.refreshExits(exitsByIp))
        }
        if exitAttributionWanted {
            // the trailing edge: the join moved again while this call was out
            exitAttributionWanted = false
            refreshExitAttribution()
        }
    }

    /**
     * destination ip -> short client ids of the exits currently carrying
     * flows to it. nonisolated so the rpc runs off the main actor
     */
    private nonisolated static func fetchExitsByIp(_ device: SdkDeviceRemote) async -> [String: Set<String>] {
        var exitsByIp: [String: Set<String>] = [:]
        if let destinationExits = device.getDestinationExits() {
            for i in 0..<destinationExits.len() {
                guard let destinationExit = destinationExits.get(i),
                      let idStr = destinationExit.clientId?.idStr else {
                    continue
                }
                exitsByIp[destinationExit.destinationIp, default: []].insert(String(idStr.prefix(8)))
            }
        }
        return exitsByIp
    }

    private func updateBlockActions() {
        guard let vc = blockActionViewController else {
            return
        }
        var items: [BlockActionItem] = []
        if let list = vc.getBlockActions() {
            items.reserveCapacity(list.len())
            for i in 0..<list.len() {
                guard let action = list.get(i) else {
                    continue
                }
                let unmatchedHosts = stringListToArray(action.hosts)
                let ips = stringListToArray(action.ips)
                let matchedIps = stringListToArray(action.matchedIps)
                items.append(
                    BlockActionItem(
                        id: action.blockActionId?.idStr ?? UUID().uuidString,
                        time: Date(timeIntervalSince1970: TimeInterval(action.time) / 1000.0),
                        hosts: unmatchedHosts,
                        ips: ips,
                        matchedHosts: stringListToArray(action.matchedHosts),
                        matchedIps: matchedIps,
                        hostBaseNames: [],
                        block: action.block,
                        local: action.local,
                        overrideId: action.overrideId?.idStr,
                        hasBlockOverride: action.blockOverride != nil,
                        hasRouteOverride: action.routeOverride != nil,
                        packetCount: action.packetCount,
                        byteCount: action.byteCount,
                        exitShortIds: [],
                        reason: action.reason,
                        // the sdk controller's reading of the row: no rule here
                        safetyRule: action.safetyRule,
                        offersRouteLocal: action.offersRouteLocal
                    )
                )
            }
        }
        // newest first; only publish when the list actually changed (the SDK
        // re-emits per routing decision, storming observers otherwise)
        let newActions = actionProjection.refreshRows(
            Array(items.reversed()), exitsByIp: exitsByIp, collapseHosts: collapseHosts
        )
        publishBlockActions(newActions)
    }

    private func publishBlockActions(_ newActions: [BlockActionItem]) {
        if newActions != blockActions {
            blockActions = newActions
        }
    }

    private func updateBlockStats() {
        guard let vc = blockActionViewController else {
            return
        }
        let stats = vc.getBlockStats()
        let newAllowed = stats?.allowedCount ?? 0
        let newBlocked = stats?.blockedCount ?? 0
        if newAllowed != allowedCount {
            allowedCount = newAllowed
        }
        if newBlocked != blockedCount {
            blockedCount = newBlocked
        }
    }

    private func stringListToArray(_ list: SdkStringList?) -> [String] {
        guard let list = list else {
            return []
        }
        var values: [String] = []
        values.reserveCapacity(list.len())
        for i in 0..<list.len() {
            values.append(list.get(i))
        }
        return values
    }

    private func arrayToStringList(_ values: [String]) -> SdkStringList? {
        let list = SdkStringList()
        for value in values {
            list?.add(value)
        }
        return list
    }

    /**
     * the display form of host names through the shared SDK logic
     * (SdkCollapseHostNames), so every platform shows them identically: exact
     * hosts as themselves, "*." only for a wildcard the user typed
     */
    private func collapseHosts(_ hosts: [String]) -> [String] {
        if hosts.isEmpty {
            return []
        }
        return stringListToArray(SdkCollapseHostNamesList(arrayToStringList(hosts)))
    }
}
