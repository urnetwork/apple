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
    var body: some View {
        SidecarDetailScreen(
            open: BridgeController.init,
            detailId: { $0.endpointsId },
            onCloseDetail: { $0.closeEndpoints() },
            innerId: { $0.entry?.id },
            onCloseInner: { $0.closeEntry() }
        ) { screen, controller in
            BridgeDevicesPage(screen: screen ?? BridgeScreen(), controller: controller)
        } detail: { screen, controller in
            BridgeEndpointsPage(screen: screen, controller: controller)
                .bridgeActs(screen: screen, controller: controller, isShown: screen.entry == nil)
        } inner: { screen, controller in
            if let entry = screen.entry {
                BridgeEntryPage(screen: screen, entry: entry, controller: controller)
                    .bridgeActs(screen: screen, controller: controller, isShown: true)
            }
        }
    }
}

/// BR1: the network, and each of its devices with how much it offers.
private struct BridgeDevicesPage: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: BridgeScreen
    let controller: BridgeController?

    @State private var query = ""

    var body: some View {
        let words = BridgeReads.list
        KitWindowList(
            rows: screen.devices,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadMoreDevices() },
            onNewer: { controller?.loadEarlierDevices() },
            onAtNewest: { controller?.setAtStart(devices: $0) }
        ) { device in
            KitRow(
                title: BridgeWords.name(of: device),
                supporting: BridgeWords.facts(of: device),
                end: .go(BridgeWords.status(device.statusId) ?? device.offerCount.formatted()),
                isSelected: besideId != nil && screen.endpointsDeviceId == device.id,
                isWhole: true,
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
        .onAppear {
            // the page is built anew in another column, and its search stands
            if query.isEmpty, !screen.isEndpointsOpen {
                query = screen.query
            }
        }
        .onChange(of: query) { query in
            guard screen.isEndpointsOpen || query != screen.query else { return }
            controller?.searchDevices(query, isEndpointsOpen: screen.isEndpointsOpen)
        }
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
            .onChange(of: "\(screen.use?.id ?? 0) \(screen.use?.stateId ?? "")") { _ in finishUse() }
            .onChange(of: doneChangeId) { _ in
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

        var id: String {
            switch self {
            case .use(let use): return "use \(use.id)"
            case .change(let change): return "change \(change.id)"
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
