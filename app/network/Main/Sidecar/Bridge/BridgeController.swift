//
//  BridgeController.swift
//  URnetwork
//
//  The network's devices, what each offers, one endpoint and what would open
//  it (DESIGN-UI BR1 to BR4), as the sdk's controller has them
//  (sidecar_bridge_view_controller.go).
//

import Foundation
import URnetworkSdk

struct BridgeScreen: SidecarScreenValue {
    /// One thing on a device, as its row names it.
    struct Hold {
        /// an SdkSidecarBridgeHold*
        let kindId: String
        /// "" for an enclave and for the device's own harness
        let text: String
    }

    struct Device: SidecarRow {
        /// the device's sidecar id, or an enclave's own from its first second
        /// on. It is only handed back
        let id: String
        let version: Int64
        let name: String
        let privateName: String
        let address: String
        let whoseId: String
        /// an SdkSidecarBridgeStatus*
        let statusId: String
        let updatedAt: Date?
        /// it offers more than is listed
        let isTruncated: Bool
        let offerCount: Int64
        /// what is on it, the most used first, and how much more there is
        let holds: [Hold]
        let holdsMoreCount: Int
        /// the names of the Go apps that run on it
        let goApps: [String]
        let goAppsMoreCount: Int
        /// an SdkSidecarBridgeEnclave*, "" where it is no enclave of the
        /// person's
        let enclaveStateId: String
        let tierId: String
        let isTierOff: Bool
        /// whether its ports can have public names, an
        /// SdkSidecarBridgePublishName*, "" where nothing is said of it
        let publishNameId: String
    }

    /// A harness on the open device. Its words are other people's.
    struct Harness: Identifiable {
        let id: String
        /// "" for the device's own
        let name: String
        /// its session's name or its project
        let text: String
        /// an SdkSidecarHarness*, or SdkSidecarBridgeHarnessWaiting
        let statusId: String
        let sessionCount: Int
        let tierId: String
        /// what a tap opens, an SdkSidecarBridgeOpen*, "" for nothing
        let openId: String
        let harnessKey: String
        let agentId: String
        let runId: String
        let attachedRunId: String
        /// of a connected one that has more than one: each opens by itself
        var sessions: [Harness] = []
    }

    /// The enclave that the open device is.
    struct Enclave: Identifiable {
        let id: String
        /// what Stop and Delete name
        let version: Int64
        /// an SdkSidecarBridgeEnclave*
        let stateId: String
        let machine: String
        let sellerName: String
        let tierId: String
        let isTierOff: Bool
        let holderId: String
        /// 0 where it isn't known
        let hourNanoUsd: Int64
        let canStop: Bool
        /// an SdkSidecarBridgeStep*
        let stopStepId: String
        var canDelete = false
        /// the same, never while Stop has one
        var deleteStepId = ""
        /// its machine goes with it, and what is on that
        var deleteLosesWork = false
        /// why it is stopped or stopping, an SdkSidecarBridgeStop* value, ""
        /// where nothing says it
        var stopCause = ""
        /// nil where nothing is said of it
        var internet: Internet?
        /// nil for a person who has no key
        var providerKeys: ProviderKeys?

        /// A hold on the network's compute stopped it: nothing that the person
        /// does starts it.
        var isHeld: Bool { stopCause == SdkSidecarBridgeStopHold }
    }

    /// New enclave: what one tap would make, where one tap is enough.
    struct NewEnclave {
        /// what the tap names
        let version: Int64
        let isOneTap: Bool
        let machine: String
        let sellerName: String
        let tierId: String
        let holderId: String
        let hourNanoUsd: Int64
        /// a month that is set aside, 0 for none
        let monthNanoUsd: Int64
        let needsTiers: Bool
        /// an SdkSidecarBridgeMake*, "" while it is ready
        let stateId: String
        /// why its form opens, an SdkSidecarBridgeForm*, and how often it was
        /// asked for
        let whyFormId: String
        let formCount: Int64
        /// the row that the last tap made
        let madeId: String
    }

    struct Entry: SidecarRow {
        let id: String
        /// a copy or an open names it
        let version: Int64
        let deviceId: String
        let deviceName: String
        /// an SdkSidecarBridgeSection*
        let sectionId: String
        let kindId: String
        let protoId: String
        /// 0 for none
        let port: Int64
        let address: String
        let privateName: String
        let name: String
        let description: String
        let destination: String
        let until: Date?
        /// an SdkSidecarBridgeAudience*
        let audienceId: String
        /// its address may be another device's
        let isAddressUncertain: Bool
        let badgeId: String
        let rule: String
        let canAskAccess: Bool
        let canCopy: Bool
        let canOpen: Bool
        let canSignIn: Bool
        /// the person may give this port a public name
        let canPublishName: Bool
    }

    struct Filter: Identifiable {
        /// SdkSidecarBridgeFilterBlocked, or an SdkSidecarBridgeSection*
        let id: String
        let count: Int64
    }

    /// Whether the list follows the network, and what is asked before it does.
    struct Live {
        /// an SdkSidecarBridgeLive*
        let stateId: String
        let text: DisclosureText?
        let canAcknowledge: Bool
        let isWorking: Bool
        /// the last act was refused, or its outcome isn't known
        let isFailed: Bool
    }

    /// What this device tells the others of itself.
    struct Local {
        struct Port: Identifiable {
            let id: String
            let protoId: String
            let port: Int64
            let isHidden: Bool
            /// the person's own, "" for none
            let label: String
            let description: String
        }

        let deviceId: String
        let isHidden: Bool
        /// it tells nothing until the person has confirmed the ports
        let isUnconfirmed: Bool
        let ports: [Port]
    }

    /// What would open a blocked endpoint, and whom else it lets in.
    struct Rule {
        let shown: KitShown
        /// "" where no single rule would
        let id: String
        let fix: String
        let unplannedId: String
        let text: String
        let ownCount: Int64
        let memberCount: Int64
        let taggedCount: Int64
        let canAdd: Bool
        /// an SdkSidecarBridgeStep* or an SdkSidecarBridgeRule*
        let stepId: String

        var isAdding: Bool { stepId == SdkSidecarBridgeStepWorking }
    }

    /// Asking for access to a blocked endpoint, where the person may not add
    /// the rule.
    struct Access {
        struct Decider: Identifiable {
            let id: String
            /// "" for not known
            let name: String
            let isMe: Bool
            /// an SdkSidecarBridgeAccessFor*, "" for one the rule names
            let forId: String
        }

        var shown: KitShown
        /// an SdkSidecarBridgeAccess* state, "" before the first answer
        var stateId = ""
        var deciders: [Decider] = []
        var deciderCount: Int64 = 0
        var roleIds: [String] = []
        /// how many of them have to approve
        var count: Int64 = 1
        var needsAdminToo = false
        /// empty where the rule allows less than an hour
        var hourChoices: [Int64] = []
        var hours: Int64 = 0
        var forMillis: Int64 = 0
        var askedAt: Date?
        var untilAt: Date?
        var againAt: Date?
        var canAsk = false
        var canCancel = false
        /// an SdkSidecarBridgeStep* or SdkSidecarBridgeAccess* step, "" before
        var stepId = ""

        var isSending: Bool { stepId == SdkSidecarBridgeStepWorking }
    }

    /// A copy or an open, which the sdk checks first.
    struct Use {
        let id: Int64
        let actId: String
        /// an SdkSidecarBridgeStep*
        let stateId: String
        /// once done, the address to copy or the link to open. Never printed
        let text: String
    }

    /// A change to what the others see.
    struct Change {
        let id: Int64
        /// an SdkSidecarBridgeAct*
        let actId: String
        /// the port, "" for the device
        let portId: String
        let isHide: Bool
        /// an SdkSidecarBridgeStep*
        let stateId: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var networkName = ""
    /// the network's own addresses, "" for not known
    var block = ""
    /// this device holds the lists of the person's own devices alone
    var isOwnOnly = false
    var isSubnetsIncomplete = false
    var live: Live?
    var endpointCount: Int64 = 0
    var hasDeviceSearch = false
    var hasEndpointSearch = false
    /// the search of the devices, which can stand beside the endpoints
    var devicesQuery = ""
    /// the search of the list that is open
    var query = ""
    var devices = SidecarRows<Device>()
    /// a device's endpoints are open, or everyone's
    var isEndpointsOpen = false
    /// "" for everyone's
    var endpointsDeviceId = ""
    /// "" for all
    var filterId = ""
    var filters: [Filter] = []
    var isEndpointsEmpty = false
    var endpoints = SidecarRows<Entry>()
    var device: Device?
    /// what is on the open device
    var harnesses: [Harness] = []
    var enclave: Enclave?
    /// nil where none can be made here
    var newEnclave: NewEnclave?
    var local: Local?
    var entry: Entry?
    var rule: Rule?
    var access: Access?
    var use: Use?
    var change: Change?

    var isUsing: Bool { use?.stateId == SdkSidecarBridgeStepWorking }

    /// Names what is open beside or over the devices, nil for nothing.
    var endpointsId: String? {
        isEndpointsOpen ? "device:" + endpointsDeviceId : nil
    }
}

/// Deleting an enclave, for the sdk's controller to do. The person approves the
/// request that comes of it by its card, as every other.
protocol BridgeDeleting: AnyObject {
    func deleteEnclave(_ id: String?, version: Int64)
    func confirmDeleteEnclave(_ id: String?)
    func cancelDeleteEnclave(_ id: String?)
}

extension SdkSidecarBridgeViewController: BridgeDeleting {}

/// What the page asks of it, for the enclave as it is shown.
struct BridgeEnclaveDeletion {
    let calls: BridgeDeleting

    func ask(_ enclave: BridgeScreen.Enclave) { calls.deleteEnclave(enclave.id, version: enclave.version) }
    func confirm(_ enclave: BridgeScreen.Enclave) { calls.confirmDeleteEnclave(enclave.id) }
    func cancel(_ enclave: BridgeScreen.Enclave) { calls.cancelDeleteEnclave(enclave.id) }
}

final class BridgeController: SidecarScreenController {
    private let bridge: SdkSidecarBridgeViewController

    /// the last copy or open that this app has done. The page's alone
    private var takenUseId: Int64?
    /// the form that opened last, and the last row that a tap made and that
    /// was brought into view
    private var takenFormCount: Int64 = 0
    private var takenMadeId = ""

    init?(_ source: SidecarSource) {
        guard let bridge = source.sidecar.openBridgeViewController(source.api) else { return nil }
        self.bridge = bridge
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = bridge.add(BridgeChanges(changed))
        return { sub?.close() }
    }

    func start() { bridge.start() }
    func stop() { bridge.stop() }
    func close() { bridge.close() }

    func read(after held: BridgeScreen?) -> BridgeScreen? {
        sidecarRead(after: held, from: BridgeScreen(), since: bridge.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.networkName = snapshot.networkName
            next.block = snapshot.block
            next.isOwnOnly = snapshot.ownListsOnly
            next.isSubnetsIncomplete = snapshot.subnetsIncomplete
            next.live = snapshot.live.map { BridgeScreen.Live($0, after: next.live) }
            next.endpointCount = snapshot.endpointCount
            next.hasDeviceSearch = snapshot.devicesSizeId != SdkSidecarSizeSmall
            next.hasEndpointSearch = snapshot.endpointsSizeId != SdkSidecarSizeSmall
            next.devicesQuery = snapshot.devicesQuery
            next.query = snapshot.query
            next.isEndpointsOpen = snapshot.endpointsOpen
            next.endpointsDeviceId = snapshot.endpointsDeviceId
            next.filterId = snapshot.filterId
            next.filters = sidecarValues(snapshot.filters?.len(), { snapshot.filters?.get($0) }) {
                .init(id: $0.id_, count: $0.count)
            }
            next.isEndpointsEmpty = snapshot.endpointsEmpty
            next.device = snapshot.device.map(BridgeScreen.Device.init)
            next.harnesses = sidecarValues(snapshot.harnesses?.len(), { snapshot.harnesses?.get($0) }) {
                BridgeScreen.Harness($0)
            }
            next.enclave = snapshot.enclave.map(BridgeScreen.Enclave.init)
            next.newEnclave = snapshot.newEnclave.map(BridgeScreen.NewEnclave.init)
            next.local = snapshot.local.map(BridgeScreen.Local.init)
            next.entry = snapshot.entry.map(BridgeScreen.Entry.init)
            next.rule = snapshot.rule.map(BridgeScreen.Rule.init)
            next.access = snapshot.access.map(BridgeScreen.Access.init)
            next.use = snapshot.use.map {
                .init(id: $0.id_, actId: $0.actId, stateId: $0.stateId, text: $0.text)
            }
            next.change = snapshot.change.map {
                .init(id: $0.id_, actId: $0.actId, portId: $0.portKey, isHide: $0.hide, stateId: $0.stateId)
            }
            let hasDevices = next.devices.apply(snapshot.devices) { index in
                snapshot.deviceRows?.get(index).map(BridgeScreen.Device.init)
            }
            let hasEndpoints = next.endpoints.apply(snapshot.endpoints) { index in
                snapshot.endpointRows?.get(index).map(BridgeScreen.Entry.init)
            }
            return hasDevices && hasEndpoints
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { bridge.refresh() }
    func loadMoreDevices() { bridge.loadMoreDevices() }
    func loadEarlierDevices() { bridge.loadEarlierDevices() }
    func loadMoreEndpoints() { bridge.loadMoreEndpoints() }
    func loadEarlierEndpoints() { bridge.loadEarlierEndpoints() }
    func setAtStart(devices: Bool = true, endpoints: Bool = true) {
        bridge.setAtStart(devices, endpoints: endpoints)
    }

    func searchDevices(_ query: String) { bridge.setDevicesQuery(query) }
    /// While a device's endpoints are open, or everyone's.
    func searchEndpoints(_ query: String) { bridge.setQuery(query) }

    func open(_ device: BridgeScreen.Device) { bridge.openDevice(device.id) }
    func openEveryone(filterId: String = "") { bridge.openEndpoints(filterId) }
    func closeEndpoints() { bridge.closeEndpoints() }
    func open(_ entry: BridgeScreen.Entry) { bridge.openEntry(entry.id) }
    func closeEntry() { bridge.closeEntry() }

    func openWhole(_ text: DisclosureText) { bridge.openDisclosure(text.version) }
    func acknowledge(_ text: DisclosureText) { bridge.acknowledgeDisclosure(text.version) }

    func copy(_ entry: BridgeScreen.Entry) {
        bridge.useEntry(entry.id, version: entry.version, actId: SdkSidecarBridgeUseCopy)
    }

    func openLink(of entry: BridgeScreen.Entry) {
        bridge.useEntry(entry.id, version: entry.version, actId: SdkSidecarBridgeUseOpen)
    }

    func close(_ use: BridgeScreen.Use) { bridge.closeUse(use.id) }

    /// Whether `use` is still to be done: the list and what is over it both
    /// see it.
    @MainActor
    func take(_ use: BridgeScreen.Use) -> Bool {
        guard use.id != takenUseId else { return false }
        takenUseId = use.id
        return true
    }

    /// Makes what stood there. The core checks all of it again, and either makes
    /// it or asks for the form.
    func make(_ new: BridgeScreen.NewEnclave) { bridge.makeEnclave(new.version) }
    /// Gives up one that waits: for the tiers' page, or for another device's
    /// approval.
    func cancelEnclave() { bridge.cancelEnclave() }
    /// It asks first: what isn't pushed is lost with it.
    func stop(_ enclave: BridgeScreen.Enclave) { bridge.stopEnclave(enclave.id, version: enclave.version) }
    func confirmStop(_ enclave: BridgeScreen.Enclave) { bridge.confirmStopEnclave(enclave.id) }
    func cancelStop(_ enclave: BridgeScreen.Enclave) { bridge.cancelStopEnclave(enclave.id) }
    /// It asks first as well, a failed one's too.
    var deletion: BridgeEnclaveDeletion { BridgeEnclaveDeletion(calls: bridge) }
    /// It asks first, and then for the person's approval.
    var internet: BridgeInternetChange { BridgeInternetChange(calls: bridge) }
    /// On asks first, off doesn't.
    var providerKeys: BridgeProviderKeysChange { BridgeProviderKeysChange(calls: bridge) }

    /// Whether the form is still to open: a page that comes back doesn't open
    /// it again.
    @MainActor
    func takesForm(_ new: BridgeScreen.NewEnclave) -> Bool {
        guard takenFormCount < new.formCount else { return false }
        takenFormCount = new.formCount
        return true
    }

    /// Whether the row that a tap made is still to be brought into view.
    @MainActor
    func takesMade(_ id: String) -> Bool {
        guard id != takenMadeId else { return false }
        takenMadeId = id
        return true
    }

    func setDevice(isHidden: Bool) { bridge.setDeviceHidden(isHidden) }
    func confirmPorts() { bridge.confirmDevice() }

    func set(_ port: BridgeScreen.Local.Port, isHidden: Bool) {
        bridge.setPortHidden(port.id, hide: isHidden)
    }

    func label(_ port: BridgeScreen.Local.Port, text: String, serviceType: String) {
        bridge.setPortLabel(port.id, text: text, serviceType: serviceType)
    }

    func confirm(_ change: BridgeScreen.Change) { bridge.confirmChange(change.id) }
    func close(_ change: BridgeScreen.Change) { bridge.closeChange(change.id) }

    func add(_ rule: BridgeScreen.Rule) { bridge.addRule(rule.id) }
    func retryRule() { bridge.retryRule() }
    func setAccessHours(_ hours: Int64) { bridge.setAccessHours(hours) }
    func askAccess(reason: String) { bridge.askAccess(reason) }
    func cancelAccess() { bridge.cancelAccess() }
}

/// The controller's listener, on an sdk thread.
private final class BridgeChanges: NSObject, SdkSidecarBridgeViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func bridgeChanged() {
        changed()
    }
}

private extension BridgeScreen.Live {
    init(_ live: SdkSidecarBridgeLive, after held: BridgeScreen.Live?) {
        stateId = live.stateId
        // it is read again only when it changed: it can be long
        text = live.disclosure.map { text in
            if let held = held?.text, held.version == text.version {
                return held
            }
            return DisclosureText(text)
        }
        canAcknowledge = live.canAcknowledge
        isWorking = live.working
        isFailed = live.failed
    }
}

private extension BridgeScreen.Device {
    init(_ row: SdkSidecarBridgeDeviceRow) {
        id = row.key
        version = row.version
        name = row.name
        privateName = row.privateName
        address = row.address
        whoseId = row.whoseId
        statusId = row.statusId
        updatedAt = sidecarDate(millis: row.updatedMillis)
        isTruncated = row.truncated
        offerCount = row.publicCount + row.portCount + row.subnetCount + row.lanDeviceCount
        holds = sidecarValues(row.holds?.len(), { row.holds?.get($0) }) { .init(kindId: $0.kindId, text: $0.text) }
        holdsMoreCount = Int(row.holdsMoreCount)
        goApps = row.goApps.map(sidecarStrings) ?? []
        goAppsMoreCount = Int(row.goAppsMoreCount)
        enclaveStateId = row.enclaveStateId
        tierId = row.tierId
        isTierOff = row.tierOff
        publishNameId = row.publishNameId
    }
}

private extension BridgeScreen.Harness {
    init(_ row: SdkSidecarBridgeHarness) {
        id = row.key
        name = row.name
        text = row.text
        statusId = row.statusId
        sessionCount = Int(row.agentCount)
        tierId = row.tierId
        openId = row.openId
        harnessKey = row.harnessKey
        agentId = row.agentId
        runId = row.runId
        attachedRunId = row.attachedRunId
        sessions = sidecarValues(row.sessions?.len(), { row.sessions?.get($0) }) { .init($0) }
    }
}

private extension BridgeScreen.Enclave {
    init(_ enclave: SdkSidecarBridgeEnclave) {
        id = enclave.id_
        version = enclave.version
        stateId = enclave.stateId
        machine = enclave.machine
        sellerName = enclave.sellerName
        tierId = enclave.tierId
        isTierOff = enclave.tierOff
        holderId = enclave.holderId
        hourNanoUsd = enclave.hourNanoUsd
        canStop = enclave.canStop
        stopStepId = enclave.stopStepId
        canDelete = enclave.canDelete
        deleteStepId = enclave.deleteStepId
        deleteLosesWork = enclave.deleteLosesWork
        stopCause = enclave.stopCause
        internet = enclave.internet.map(BridgeScreen.Internet.init)
        providerKeys = enclave.providerKeys.map {
            .init(isOn: $0.isOn, canChange: $0.canChange, stepId: $0.stepId, warningId: $0.warningId)
        }
    }
}

private extension BridgeScreen.Internet {
    init(_ internet: SdkSidecarBridgeInternet) {
        stateId = internet.stateId
        modeId = internet.modeId
        modeName = internet.modeName
        chosenId = internet.chosenId
        chosenName = internet.chosenName
        reasonId = internet.reasonId
        canChange = internet.canChange
        choices = sidecarValues(internet.choices?.len(), { internet.choices?.get($0) }) {
            Choice(
                id: $0.key, modeId: $0.modeId, name: $0.name, isChosen: $0.isChosen, isAvailable: $0.isAvailable,
                whyNotId: $0.whyNotId
            )
        }
        stepId = internet.stepId
        askedId = internet.askedId
        askedName = internet.askedName
        warningId = internet.warningId
    }
}

private extension BridgeScreen.NewEnclave {
    init(_ new: SdkSidecarBridgeNewEnclave) {
        version = new.version
        isOneTap = new.oneTap
        machine = new.machine
        sellerName = new.sellerName
        tierId = new.tierId
        holderId = new.holderId
        hourNanoUsd = new.hourNanoUsd
        monthNanoUsd = new.monthNanoUsd
        needsTiers = new.needsTiers
        stateId = new.stateId
        whyFormId = new.whyFormId
        formCount = new.openForm
        madeId = new.madeKey
    }
}

private extension BridgeScreen.Entry {
    init(_ row: SdkSidecarBridgeEntryRow) {
        id = row.key
        version = row.version
        deviceId = row.deviceId
        deviceName = row.deviceName
        sectionId = row.sectionId
        kindId = row.kindId
        protoId = row.protoId
        port = row.port
        address = row.address
        privateName = row.privateName
        name = row.name
        description = row.description
        destination = row.destination
        until = sidecarDate(millis: row.untilMillis)
        audienceId = row.audienceId
        isAddressUncertain = row.addressUncertain
        badgeId = row.badgeId
        rule = row.rule
        canAskAccess = row.canAskAccess
        canCopy = row.canCopy
        canOpen = row.canOpen
        canSignIn = row.canSignIn
        canPublishName = row.canPublishName
    }
}

private extension BridgeScreen.Local {
    init(_ local: SdkSidecarBridgeLocal) {
        deviceId = local.deviceId
        isHidden = local.hidden
        isUnconfirmed = local.unconfirmed
        ports = sidecarValues(local.ports?.len(), { local.ports?.get($0) }) {
            .init(
                id: $0.key,
                protoId: $0.protoId,
                port: $0.port,
                isHidden: $0.hidden,
                label: $0.label,
                description: $0.description
            )
        }
    }
}

private extension BridgeScreen.Rule {
    init(_ rule: SdkSidecarBridgeRule) {
        shown = KitShown(rule.read)
        id = rule.id_
        fix = rule.fix
        unplannedId = rule.unplannedId
        text = rule.rule
        ownCount = rule.ownCount
        memberCount = rule.memberCount
        taggedCount = rule.taggedCount
        canAdd = rule.canAdd
        stepId = rule.stepId
    }
}

private extension BridgeScreen.Access {
    init(_ access: SdkSidecarBridgeAccess) {
        self.init(shown: KitShown(access.read))
        stateId = access.stateId
        deciders = sidecarValues(access.deciders?.len(), { access.deciders?.get($0) }) {
            Decider(id: $0.memberId, name: $0.name, isMe: $0.you, forId: $0.forId)
        }
        deciderCount = access.deciderCount
        roleIds = access.roleIds.map(sidecarStrings) ?? []
        count = access.count
        needsAdminToo = access.adminToo
        hourChoices = sidecarNumbers(access.hourChoices)
        hours = access.hours
        forMillis = access.forMillis
        askedAt = sidecarDate(millis: access.askedMillis)
        untilAt = sidecarDate(millis: access.untilMillis)
        againAt = sidecarDate(millis: access.againMillis)
        canAsk = access.canAsk
        canCancel = access.canCancel
        stepId = access.stepId
    }
}
