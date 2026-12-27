//
//  BridgeView.swift
//  URnetwork
//
//  The Bridge (DESIGN-UI BR1 to BR5): the network's devices, what one of them
//  or everyone offers, and one endpoint.
//

import SwiftUI
import URnetworkSdk

struct BridgeView: View {
    let onHarness: (BridgeScreen.Harness, BridgeScreen.Device?) -> Void
    /// the shares with other networks, beginning one with the row of that key
    let onNetworkShares: (_ targetKey: String) -> Void
    /// the public names of a computer's ports, beginning one for that port, 0
    /// for none
    let onPublicNames: (_ deviceId: String, _ port: Int64) -> Void
    /// a message to Support, for a computer that a hold stopped
    let onSupport: () -> Void

    var body: some View {
        SidecarDetailScreen(
            open: BridgeController.init,
            detailId: { $0.endpointsId },
            onCloseDetail: { $0.closeEndpoints() },
            innerId: { $0.entry?.id },
            onCloseInner: { $0.closeEntry() }
        ) { screen, controller in
            FileLinksPage { links in
                BridgeDevicesPage(
                    screen: screen ?? BridgeScreen(), controller: controller, links: links,
                    onNetworkShares: { onNetworkShares("") }
                )
            }
        } detail: { screen, controller in
            BridgeEndpointsPage(
                screen: screen, controller: controller, onHarness: { onHarness($0, screen.device) },
                onShare: { onNetworkShares($0) },
                onPublicNames: { onPublicNames($0, 0) },
                onSupport: onSupport
            )
                .bridgeActs(screen: screen, controller: controller, isShown: screen.entry == nil)
        } inner: { screen, controller in
            if let entry = screen.entry {
                BridgeEntryPage(
                    screen: screen, entry: entry, controller: controller,
                    onShare: { onNetworkShares(entry.id) },
                    onPublicName: { onPublicNames(entry.deviceId, entry.port) }
                )
                    .bridgeActs(screen: screen, controller: controller, isShown: true)
            }
        }
    }
}

/// BR1: the network, each of its devices with what is on it, the files shared
/// by link, and a new enclave under them.
private struct BridgeDevicesPage: View {
    @Environment(\.sidecarBesideId) private var besideId
    /// T3, where one tap isn't enough for a new enclave
    @Environment(\.computePlans) private var plans

    let screen: BridgeScreen
    let controller: BridgeController?
    let links: FileLinksGroup
    let onNetworkShares: () -> Void

    @State private var query = ""
    /// the row that a tap made, which is brought into view once
    @State private var made: KitWindowGoal?

    private var newEnclave: BridgeScreen.NewEnclave? {
        screen.shown.body == .content ? screen.newEnclave : nil
    }

    /// The row that a tap made, once the list has it.
    private var madeId: String? {
        guard let id = screen.newEnclave?.madeId, !id.isEmpty,
              screen.devices.rows.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    var body: some View {
        let words = BridgeReads.list
        KitWindowList(
            rows: screen.devices,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadMoreDevices() },
            onNewer: { controller?.loadEarlierDevices() },
            onAtNewest: { controller?.setAtStart(devices: $0) },
            goToRow: made,
            tail: AnyView(shared)
        ) { device in
            KitRow(
                title: BridgeWords.name(of: device),
                supporting: BridgeWords.row(of: device),
                end: BridgeWords.end(of: device),
                isSelected: besideId != nil && screen.endpointsDeviceId == device.id,
                isWhole: true,
                pill: ModelTierWords.pill(device.tierId),
                action: { controller?.open(device) }
            )
        } head: {
            if let live = screen.live {
                BridgeLiveCard(live: live, controller: controller)
            }
            if screen.hasDeviceSearch {
                KitSection {
                    KitSearch(text: $query, label: sidecarText("bridge_search_devices"))
                }
            }
            KitRead(shown: screen.shown, words: words, onRetry: { controller?.refresh() }) {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("bridge_endpoints"),
                            supporting: KitRules.facts([
                                screen.networkName.isEmpty ? nil : sidecarName(screen.networkName),
                                screen.block.isEmpty ? nil : sidecarAddress(screen.block),
                            ]),
                            end: .go(screen.endpointCount.formatted()),
                            isSelected: besideId != nil && screen.endpointsDeviceId.isEmpty,
                            isWhole: true,
                            action: { controller?.openEveryone() }
                        )
                    }
                }
                KitPageNote(screen.isOwnOnly ? sidecarText("bridge_own_only") : nil)
                KitPageNote(screen.isSubnetsIncomplete ? sidecarText("bridge_list_truncated") : nil)
            }
            .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("account_bridge"))
        .kitFoot(isShown: newEnclave != nil) {
            if let newEnclave {
                BridgeNewEnclaveFoot(new: newEnclave, controller: controller)
            }
        }
        // it goes on by itself once the page is accepted
        .modelTiersSheet(isNeeded: screen.newEnclave?.needsTiers == true) { controller?.cancelEnclave() }
        .onAppear(perform: openForm)
        .kitOnChange(of: screen.newEnclave?.formCount) { _ in openForm() }
        .kitOnChange(of: madeId) { id in
            if let id, let controller, controller.takesMade(id) {
                made = KitWindowGoal(rowId: id, ask: (made?.ask ?? 0) + 1)
            }
        }
        .onAppear {
            // the page is built anew in another column, and its search stands
            if query.isEmpty {
                query = screen.devicesQuery
            }
        }
        .sidecarSearch(query, in: controller) { controller?.searchDevices($0) }
    }

    /// What leaves the network's own devices: files to its people by link, and
    /// devices to other networks. Then how its devices reach each other.
    @ViewBuilder
    private var shared: some View {
        links
        KitSection {
            KitGroup {
                KitRow(title: sidecarText("netshare_title"), end: .go(), isWhole: true, action: onNetworkShares)
            }
        }
        DirectLinksRow()
    }

    /// T3 once for each time that the core asks for it, with why one tap wasn't
    /// enough.
    private func openForm() {
        guard let new = screen.newEnclave, let controller, let plans, controller.takesForm(new) else { return }
        plans.openEnclave(isIndexer: false, why: BridgeWords.why(new.whyFormId))
    }
}

enum BridgeReads {
    static var list: KitReadWords {
        .page(empty: sidecarText("bridge_no_devices"), failed: sidecarText("bridge_list_unavailable"))
    }
}

/// What the sdk hands back for the app to do, a copy or a link, and what it
/// asks before other devices see more. The page on the screen has it.
private struct BridgeActs: ViewModifier {
    @Environment(\.openURL) private var openURL

    let screen: BridgeScreen
    let controller: BridgeController?
    let isShown: Bool

    func body(content: Content) -> some View {
        content
            .onAppear(perform: finishUse)
            .kitOnChange(of: "\(screen.use?.id ?? 0) \(screen.use?.stateId ?? "")") { _ in finishUse() }
            .kitOnChange(of: doneChangeId) { _ in
                if let change = screen.change, change.stateId == SdkSidecarBridgeStepDone {
                    controller?.close(change)
                }
            }
            .sidecarSheet(asked, id: \.id, onClose: { asked.map(close) }) { asked in
                question(asked)
            }
    }

    // MARK: a copy or an open

    /// Once the sdk has checked that the endpoint is still the one shown.
    private func finishUse() {
        guard isShown, let controller, let use = screen.use, use.stateId == SdkSidecarBridgeStepDone,
              controller.take(use) else { return }
        if use.actId == SdkSidecarBridgeUseCopy {
            KitCopy.copy(use.text, isSecret: true)
        } else if let url = URL(string: use.text) {
            openURL(url)
        }
        controller.close(use)
    }

    // MARK: what is asked, or went wrong

    private enum Asked {
        case use(BridgeScreen.Use)
        case change(BridgeScreen.Change)
        case stop(BridgeScreen.Enclave)
        case delete(BridgeScreen.Enclave)
        case internet(BridgeScreen.Enclave, BridgeScreen.Internet)
        case providerKeys(BridgeScreen.Enclave, BridgeScreen.ProviderKeys)

        var id: String {
            switch self {
            case .use(let use): return "use \(use.id)"
            case .change(let change): return "change \(change.id)"
            case .stop(let enclave): return "stop \(enclave.id)"
            case .delete(let enclave): return "delete \(enclave.id)"
            case .internet(let enclave, _): return "internet \(enclave.id)"
            case .providerKeys(let enclave, _): return "keys \(enclave.id)"
            }
        }
    }

    private var doneChangeId: Int64? {
        screen.change.flatMap { $0.stateId == SdkSidecarBridgeStepDone ? $0.id : nil }
    }

    private var asked: Asked? {
        guard isShown else { return nil }
        if let use = screen.use, use.stateId == SdkSidecarBridgeStepChanged || use.stateId == SdkSidecarBridgeStepFailed {
            return .use(use)
        }
        if let enclave = screen.enclave, enclave.stopStepId == SdkSidecarBridgeStepConfirm {
            return .stop(enclave)
        }
        if let enclave = screen.enclave, enclave.deleteStepId == SdkSidecarBridgeStepConfirm {
            return .delete(enclave)
        }
        if let enclave = screen.enclave, let internet = enclave.internet,
           internet.stepId == SdkSidecarBridgeStepConfirm {
            return .internet(enclave, internet)
        }
        if let enclave = screen.enclave, let keys = enclave.providerKeys, keys.stepId == SdkSidecarBridgeStepConfirm {
            return .providerKeys(enclave, keys)
        }
        guard let change = screen.change else { return nil }
        switch change.stateId {
        case SdkSidecarBridgeStepDone:
            return nil
        case SdkSidecarBridgeStepWorking:
            // hiding and labeling are made at once and show in the list
            return change.isHide || change.actId == SdkSidecarBridgeActLabel ? nil : .change(change)
        default:
            return .change(change)
        }
    }

    private func close(_ asked: Asked) {
        switch asked {
        case .use(let use): controller?.close(use)
        case .change(let change): controller?.close(change)
        case .stop(let enclave): controller?.cancelStop(enclave)
        case .delete(let enclave): controller?.deletion.cancel(enclave)
        case .internet(let enclave, _): controller?.internet.cancel(enclave)
        case .providerKeys(let enclave, _): controller?.providerKeys.cancel(enclave)
        }
    }

    @ViewBuilder
    private func question(_ asked: Asked) -> some View {
        switch asked {
        case .use(let use):
            BridgeProblem(
                title: sidecarText("bridge_endpoints"),
                text: use.stateId == SdkSidecarBridgeStepChanged
                    ? sidecarText("team_error_changed")
                    : sidecarText("something_went_wrong"),
                onDone: { close(asked) }
            )
        case .stop(let enclave):
            SidecarQuestion(
                title: sidecarText("bridge_enclave_stop_title"),
                message: sidecarText("bridge_enclave_stop_body"),
                confirm: KitAction(label: sidecarText("bridge_enclave_stop"), isDanger: true) {
                    controller?.confirmStop(enclave)
                },
                onCancel: { close(asked) }
            )
        case .delete(let enclave):
            SidecarQuestion(
                title: sidecarText("bridge_enclave_delete_title"),
                message: BridgeWords.deletionEffect(of: enclave),
                confirm: KitAction(label: sidecarText("bridge_enclave_delete"), isDanger: true) {
                    controller?.deletion.confirm(enclave)
                },
                onCancel: { close(asked) }
            )
        case .internet(let enclave, let internet):
            SidecarQuestion(
                title: sidecarText("approval_act_egress_change"),
                message: BridgeInternetWords.question(internet),
                confirm: KitAction(label: String(localized: "Change")) { controller?.internet.confirm(enclave) },
                onCancel: { close(asked) }
            )
        case .providerKeys(let enclave, let keys):
            SidecarQuestion(
                title: sidecarText("bridge_enclave_keys_title"),
                message: BridgeProviderKeysWords.question(keys),
                confirm: KitAction(label: String(localized: "Allow")) { controller?.providerKeys.confirm(enclave) },
                onCancel: { close(asked) }
            )
        case .change(let change):
            let verb = sidecarText(
                change.actId == SdkSidecarBridgeActConfirmDevice ? "bridge_confirm" : "burner_category_show"
            )
            let port = screen.local?.ports.first { $0.id == change.portId }
            let title = KitRules.facts([
                verb, port.map { BridgeWords.name(of: $0) } ?? sidecarText("bridge_all_endpoints"),
            ]) ?? verb
            if change.stateId == SdkSidecarBridgeStepChanged || change.stateId == SdkSidecarBridgeStepFailed {
                BridgeProblem(
                    title: title,
                    text: change.stateId == SdkSidecarBridgeStepChanged
                        ? sidecarText("team_error_changed")
                        : BridgeWords.unconfirmed,
                    onDone: { close(asked) }
                )
            } else {
                SidecarQuestion(
                    title: title,
                    message: sidecarText("bridge_visibility_scope"),
                    confirm: KitAction(label: verb) { controller?.confirm(change) },
                    isBusy: change.stateId == SdkSidecarBridgeStepWorking,
                    onCancel: { close(asked) }
                )
                .interactiveDismissDisabled(change.stateId == SdkSidecarBridgeStepWorking)
            }
        }
    }
}

private struct BridgeProblem: View {
    let title: String
    let text: String
    let onDone: () -> Void

    var body: some View {
        KitSheet(heading: title) {
            KitSection {
                KitPlainText(text: text)
            }
        } foot: {
            TeamDone(run: onDone)
        }
        .presentationDetents([.medium])
    }
}

private extension View {
    func bridgeActs(screen: BridgeScreen, controller: BridgeController?, isShown: Bool) -> some View {
        modifier(BridgeActs(screen: screen, controller: controller, isShown: isShown))
    }
}
