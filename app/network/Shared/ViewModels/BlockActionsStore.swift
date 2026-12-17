//
//  BlockActionsStore.swift
//  URnetwork
//
//  Created by Brien Colwell on 7/8/26.
//

import Foundation
import SwiftUI
import URnetworkSdk

/**
 * What a site split rule does with the matching cluster's traffic.
 *
 * EXCLUDED routes the cluster locally, bypassing the tunnel; INCLUDED routes
 * it through the tunnel with no pin. PINNED is not routing at all, and for a
 * SITE rule it is narrower than the app pinning android also offers: the
 * cluster keeps its ordinary per-domain grouping and gains only a longer
 * tolerance for a benched or quarantined exit before its flows are re-raced
 * off it (sdk `RouteOverride.Pin` -- the affinity-group consolidation that
 * makes an app's api and cdns share one egress ip is gated on an app id,
 * which iOS has no way to supply). The site-rule effect is fewer mid-session
 * exit changes for that site, not one shared egress ip.
 */
enum SplitRuleMode {
    case excluded
    case included
    case pinned

    func toSdkRouteOverride() -> SdkRouteOverride? {
        let route = SdkRouteOverride()
        switch self {
        case .excluded:
            route.local = true
        case .included:
            route.local = false
        case .pinned:
            route.local = false
            route.pin = true
        }
        return route
    }

    static func of(local: Bool, pin: Bool) -> SplitRuleMode {
        if local {
            return .excluded
        }
        if pin {
            return .pinned
        }
        return .included
    }
}

/**
 * A block action override ("split rule")
 */
struct SplitRuleItem: Identifiable, Equatable {
    let id: String
    // the raw host values (host names and ips mixed), for the editor
    let hosts: [String]
    // the rule's host names exactly as they match (SDK CollapseHostNames: an exact
    // host as itself, "*." only for a wildcard the user typed), and its exact ip
    // values — both rendered as green chips in the row
    let hostBaseNames: [String]
    let ipValues: [String]
    let mode: SplitRuleMode
}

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

private class BlockActionOverridesListener: NSObject, SdkBlockActionOverridesChangeListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func blockActionOverridesChanged(_ blockActionOverrides: SdkBlockActionOverrideList?) {
        callback()
    }
}

private class OverridesRemoteListener: NSObject, SdkRemoteChangeListenerProtocol {
    private let callback: (Bool) -> Void
    init(callback: @escaping (Bool) -> Void) {
        self.callback = callback
    }
    func remoteChanged(_ remoteConnected: Bool) {
        callback(remoteConnected)
    }
}

/**
 * Publishes the live block action window, block stats, and the
 * block action overrides ("split rules")
 */
@MainActor
class BlockActionsStore: ObservableObject {

    /**
     * newest first
     */
    @Published private(set) var blockActions: [BlockActionItem] = []
    /// the site rules (overrides with hosts)
    @Published private(set) var splitRules: [SplitRuleItem] = []
    /// the app rules (overrides with app ids): the macOS split tunnel's
    /// excluded apps, stored with the site rules; see `SplitTunnelAppRules`
    @Published private(set) var appRules: [SplitTunnelAppRule] = []
    /// The apps the rules take out of the tunnel, published only from a list
    /// this process can vouch for as the whole list -- the same reads the
    /// mirror is written from (see `updateOverrides`). nil until there is
    /// one; SplitTunnelProxyController never acts on less.
    @Published private(set) var authoritativeExcludedApps: [String]? = nil
    /// A rule may be created from here only once this process has a list it
    /// can vouch for -- see `createRule`.
    @Published private(set) var canCreateRule: Bool = false
    @Published private(set) var allowedCount: Int = 0
    @Published private(set) var blockedCount: Int = 0

    private var device: SdkDeviceRemote?
    // the app's own store, which the split rules are mirrored into; the
    // extension keeps its copy in a container this process cannot read
    private var localState: SdkLocalState?
    private var blockActionViewController: SdkBlockActionViewController?

    private var blockActionsSub: SdkSubProtocol?
    private var blockActionStatsSub: SdkSubProtocol?
    private var overridesSub: SdkSubProtocol?
    private var remoteSub: SdkSubProtocol?

    /**
     * the sdk override objects backing `splitRules`, used to rebuild
     * the full list on update
     */
    private var sdkOverrides: [SdkBlockActionOverride] = []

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
    // the rules' re-reads on the device work queue, and whether one applies
    private var overrideReads = DeviceReads()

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

    func setup(_ device: SdkDeviceRemote, localState: SdkLocalState?) {
        reset()

        self.device = device
        // above the guard below: a device whose block action window will not
        // open still has split rules to mirror
        self.localState = localState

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
        self.overridesSub = device.add(BlockActionOverridesListener { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else {
                    return
                }
                self.updateOverrides()
            }
        })
        // the override change the extension replays on connect arrives over
        // the reverse sync, which runs before the remote publishes its
        // service, so that read still comes out of the remote's own memory.
        // Re-read once the rpc is up so the mirror is written from the
        // extension's list rather than from this process's guess at it
        self.remoteSub = device.add(OverridesRemoteListener { [weak self] remoteConnected in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else {
                    return
                }
                if remoteConnected {
                    self.updateOverrides()
                }
            }
        })

        updateBlockActions()
        updateBlockStats()
        updateOverrides()
        // the view's visibility survives a device swap; pick the poll back up
        applyExitAttributionActive()
    }

    /// Makes no call on the device: its subs and the controller's close,
    /// which removes the controller's listeners from the device, take the
    /// device's state lock and run on the device work queue (DeviceStores).
    func reset() {
        generation += 1
        overrideReads.reset()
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
        closeOnDeviceWorkQueue(deviceWorkQueue, [overridesSub, remoteSub]) {
            if let blockActionViewController {
                if let device {
                    device.close(blockActionViewController)
                } else {
                    blockActionViewController.close()
                }
            }
        }
        overridesSub = nil
        remoteSub = nil
        self.blockActionViewController = nil
        self.device = nil
        // nothing is persisted from here: reset runs on every backgrounding
        // and the mirror is already current by then
        localState = nil

        blockActions = []
        splitRules = []
        appRules = []
        authoritativeExcludedApps = nil
        sdkOverrides = []
        canCreateRule = false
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

    /**
     * Re-reads the rules from the device and, when the read is one this
     * process can vouch for as the WHOLE list, mirrors it.
     *
     * Only two reads qualify: one taken off a connected device, which is the
     * extension's own list, and one taken right after an edit made here,
     * which is that list plus the edit. With the rpc down and nothing seeded
     * the device answers out of its own empty memory instead, and mirroring
     * that would replace the app's only durable copy with a list it never
     * read -- which the next connect would apply to the extension as a wipe.
     *
     * The read runs on the device work queue, never on the main actor: the
     * getters take the device's state lock, which a connect or disconnect
     * command holds through its rpc, up to the sdk's 60 s rpc timeout, and
     * every report re-read on the main actor froze it for as long. It applies
     * on the main actor only while the generation and the revision are the
     * ones it was queued at (DeviceReads): a read from before an edit, or
     * from a retired listener, neither shows nor mirrors.
     */
    private func updateOverrides(afterEdit: Bool = false) {
        guard let device = self.device, let read = overrideReads.request(afterEdit: afterEdit) else {
            return
        }
        let generation = self.generation
        let work = BlockActionOverridesReadWork(device: device)
        readOnDeviceWorkQueue(deviceWorkQueue, work.run) { [weak self] answer in
            guard let self, self.generation == generation else {
                return
            }
            let landed = self.overrideReads.landed(read)
            if landed.applies {
                self.applyOverrides(answer, afterEdit: read.afterEdit)
            }
            if landed.again {
                self.updateOverrides()
            }
        }
    }

    private func applyOverrides(_ answer: BlockActionOverridesRead, afterEdit: Bool) {
        var overrides: [SdkBlockActionOverride] = []
        if let list = answer.overrides {
            for i in 0..<list.len() {
                if let override = list.get(i) {
                    overrides.append(override)
                }
            }
        }
        publishOverrides(overrides)
        if afterEdit || answer.connected {
            persistOverrides()
            let excludedApps = SplitTunnelAppRules.excludedApps(appRules)
            if excludedApps != authoritativeExcludedApps {
                authoritativeExcludedApps = excludedApps
            }
        }
        // Latched here rather than in `setup` because the change listeners are
        // registered before the first read, so a connect landing in between
        // cannot be missed. Monotonic: a disconnect clears the remote's
        // service but never its last known list, so a base that was real stays
        // real for this device's life. The local state is optional -- a build
        // with no app group has none -- and that degrades correctly, to
        // "connected only", which is the safe half of the test.
        if !canCreateRule, answer.connected || localState?.getBlockActionOverrides() != nil {
            canCreateRule = true
        }
    }

    /// Shows `overrides`, the whole list (an override with no id is not a
    /// rule): read from the device, or an edit's list until its read-back.
    private func publishOverrides(_ overrides: [SdkBlockActionOverride]) {
        var rules: [SdkBlockActionOverride] = []
        var items: [SplitRuleItem] = []
        var appItems: [SplitTunnelAppRule] = []
        for override in overrides {
            guard let overrideId = override.overrideId else {
                continue
            }
            rules.append(override)
            if let appRule = Self.appRule(override) {
                // an app rule has no hosts; it is not a site rule
                appItems.append(appRule)
                continue
            }
            let ruleHosts = stringListToArray(override.hosts)
            let ruleHostNames = ruleHosts.filter { !isIpAddressValue($0) }
            let ruleIps = ruleHosts.filter { isIpAddressValue($0) }
            items.append(
                SplitRuleItem(
                    id: overrideId.idStr,
                    hosts: ruleHosts,
                    hostBaseNames: collapseHosts(ruleHostNames),
                    ipValues: ruleIps,
                    // excluded when the route override is local, pinned
                    // when it carries a pin, else included
                    mode: SplitRuleMode.of(
                        local: override.routeOverride?.local ?? false,
                        pin: override.routeOverride?.pin ?? false
                    )
                )
            )
        }
        sdkOverrides = rules
        if items != splitRules {
            splitRules = items
        }
        if appItems != appRules {
            appRules = appItems
        }
    }

    /**
     * Writes the rules to the app's own local state.
     *
     * The extension persists its own copy, but into a container this process
     * cannot read, so this mirror is what `DeviceManager.initDevice` seeds
     * the next device from -- both so the rules render with the tunnel down,
     * and so an edit made then is queued against the whole list instead of
     * an empty one.
     *
     * An empty list is written as an empty list and never as nil: nil takes
     * the store's delete branch, and a deleted store reads back as "never
     * edited", which would leave the extension's rules in place after the
     * user removed the last one.
     */
    private func persistOverrides() {
        guard let localState = self.localState, let list = SdkBlockActionOverrideList() else {
            return
        }
        for sdkOverride in sdkOverrides {
            list.add(sdkOverride)
        }
        do {
            try localState.setBlockActionOverrides(list)
        } catch {
            print("[BlockActionsStore]failed to persist split rules: \(error.localizedDescription)")
        }
    }

    /**
     * the split rule matching a block action's applied override, if it still exists
     */
    func splitRule(overrideId: String?) -> SplitRuleItem? {
        guard let overrideId = overrideId else {
            return nil
        }
        return splitRules.first { $0.id == overrideId }
    }

    /**
     * creates a split rule applying `mode` to the selected host values;
     * see `SplitRuleMode`
     */
    /// Refuses to create until this process has seen the whole list, because
    /// creating against a list it has not seen would DELETE the rest.
    ///
    /// With the rpc down the remote builds the full list it will push on the
    /// next connect out of whatever base it can see, and an unseeded base is
    /// empty -- so a rule created then would replace the extension's saved
    /// rules rather than join them (see `DeviceManager.initDevice`). The base
    /// is real once either the mirror exists or the device has connected, and
    /// tapping an activity row could never reach this state because the
    /// activity list is empty with no rpc. A hand-written rule can, so the
    /// check has to live here and not only on the affordance.
    ///
    /// From the "Route locally" offer, a rule still routed locally is the
    /// sdk's (SdkNewRouteLocallyOverride): the hosts routed locally and
    /// allowed, so a safety drop the kill switch blocked leaves from this
    /// device's address (owner 2026-12-08: "User's choice wins"). Any other
    /// rule un-blocks nothing.
    func createRule(hosts: [String], mode: SplitRuleMode, routeLocally: Bool = false) {
        guard let device = self.device, !hosts.isEmpty, canCreateRule else {
            return
        }
        let override: SdkBlockActionOverride
        if routeLocally && mode == .excluded {
            guard let rule = SdkNewRouteLocallyOverride(SdkNewId(), arrayToStringList(hosts)) else {
                return
            }
            override = rule
        } else {
            override = SdkBlockActionOverride()
            override.overrideId = SdkNewId()
            override.hosts = arrayToStringList(hosts)
            override.routeOverride = mode.toSdkRouteOverride()
        }
        edit(sdkOverrides + [override], BlockActionOverridesEditWork(device: device, edit: .add(override)))
    }

    /**
     * replaces the host values and mode of an existing split rule
     */
    func updateRule(id: String, hosts: [String], mode: SplitRuleMode) {
        guard let device = self.device else {
            return
        }
        guard let override = sdkOverrides.first(where: { $0.overrideId?.idStr == id }) else {
            return
        }
        if hosts.isEmpty {
            removeRule(id: id)
            return
        }
        // a new object, not the shown one changed in place: the setter reads
        // the list off the main actor. The sdk decides what a new route does to
        // the rule (a "Route locally" rule's allow goes with its local route)
        guard let edited = SdkBlockActionOverrideWithRoute(override, mode.toSdkRouteOverride()) else {
            return
        }
        edited.hosts = arrayToStringList(hosts)
        let overrides = sdkOverrides.map { $0 === override ? edited : $0 }
        let list = SdkBlockActionOverrideList()
        for sdkOverride in overrides {
            list?.add(sdkOverride)
        }
        edit(overrides, BlockActionOverridesEditWork(device: device, edit: .set(list)))
    }

    func removeRule(id: String) {
        guard let device = self.device else {
            return
        }
        guard let override = sdkOverrides.first(where: { $0.overrideId?.idStr == id }) else {
            return
        }
        edit(
            sdkOverrides.filter { $0 !== override },
            BlockActionOverridesEditWork(device: device, edit: .remove(override.overrideId))
        )
    }

    /**
     * Applies an edit: `overrides`, the whole list with the edit, shows at
     * once, and `work`, the device's setter, runs on the device work queue,
     * after the work queued so far, never on the main actor. The setters take
     * the device's state lock, which a held connect or disconnect command
     * keeps through its rpc, and a rule saved or removed then froze the main
     * actor until the command returned.
     *
     * The device confirms the edit: its read-back, queued right after the
     * setter, applies and is mirrored (`updateOverrides`), and so do its
     * listener's reports. A read queued before the edit is dropped
     * (DeviceReads), so the list the edit replaced never shows again.
     */
    private func edit(_ overrides: [SdkBlockActionOverride], _ work: BlockActionOverridesEditWork) {
        overrideReads.edited()
        publishOverrides(overrides)
        deviceWorkQueue.async {
            work.run()
        }
        updateOverrides(afterEdit: true)
    }

    /**
     * Takes an app out of the tunnel (the macOS split tunnel): an app rule
     * routing the app's signing identifier locally, stored with the site
     * rules. Gated like `createRule`, for the same reason. Removing it is
     * `removeRule`.
     */
    func addAppRule(identifier: String) {
        guard let device = self.device,
              canCreateRule,
              SplitTunnelProxyConfiguration.isValidIdentifier(identifier),
              !SplitTunnelAppRules.isExcluded(identifier, in: appRules) else {
            return
        }
        let override = SdkBlockActionOverride()
        override.overrideId = SdkNewId()
        override.appIds = arrayToStringList([identifier])
        override.routeOverride = SplitRuleMode.excluded.toSdkRouteOverride()
        edit(sdkOverrides + [override], BlockActionOverridesEditWork(device: device, edit: .add(override)))
    }

    /**
     * the app rule an override is, when it names apps (android stores its
     * app split rules the same way, with package names)
     */
    nonisolated static func appRule(_ override: SdkBlockActionOverride) -> SplitTunnelAppRule? {
        guard let overrideId = override.overrideId, let list = override.appIds, 0 < list.len() else {
            return nil
        }
        var appIds: [String] = []
        appIds.reserveCapacity(list.len())
        for i in 0..<list.len() {
            appIds.append(list.get(i))
        }
        return SplitTunnelAppRule(
            id: overrideId.idStr,
            appIds: appIds,
            local: override.routeOverride?.local ?? false,
            pin: override.routeOverride?.pin ?? false
        )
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

    /**
     * the "*.<base>" wildcards a rule editor opened from activity offers next
     * to the activity's exact values (SdkHostWildcardChoices), so covering a
     * site's future subdomains is an explicit choice
     */
    func wildcardChoices(_ hostValues: [String]) -> [String] {
        if hostValues.isEmpty {
            return []
        }
        return stringListToArray(SdkHostWildcardChoicesList(arrayToStringList(hostValues)))
    }
}

/// The device's split rules and its rpc, read on the device work queue.
/// Unchecked: the device is a gomobile proxy that may be called from any
/// thread, and nothing here changes after the hand off.
///
/// `getConnected()` is GetRemoteConnected; swift's importer strips the
/// redundant "Remote".
private struct BlockActionOverridesReadWork: @unchecked Sendable {
    let device: SdkDeviceRemote

    func run() -> BlockActionOverridesRead {
        let overrides = device.getBlockActionOverrides()
        return BlockActionOverridesRead(overrides: overrides, connected: device.getConnected())
    }
}

private struct BlockActionOverridesRead {
    let overrides: SdkBlockActionOverrideList?
    let connected: Bool
}

/// An edit's setter, run on the device work queue. Unchecked, as
/// BlockActionOverridesReadWork: the edit's sdk objects are its own or the
/// shown list's, which nothing changes after the hand off.
private struct BlockActionOverridesEditWork: @unchecked Sendable {
    enum Edit {
        case add(SdkBlockActionOverride)
        case set(SdkBlockActionOverrideList?)
        case remove(SdkId?)
    }

    let device: SdkDeviceRemote
    let edit: Edit

    func run() {
        switch edit {
        case .add(let override):
            device.add(override)
        case .set(let overrides):
            device.setBlockActionOverrides(overrides)
        case .remove(let overrideId):
            device.removeBlockActionOverride(overrideId)
        }
    }
}
