//
//  IndexerView.swift
//  URnetwork
//
//  The mail indexer: how to have one where none stands (DESIGN-UI B10), and
//  the one that does (B11).
//

import SwiftUI
import URnetworkSdk

/// Where the ways to have an indexer go, each a flow of its own.
struct IndexerPlaces {
    /// pairing (ST18)
    let onPair: () -> Void
    /// Storage, whose wizard moves the mail (ST7)
    let onMove: () -> Void
    /// the credits that pay for a month
    let onCredits: () -> Void
    /// a machine in the person's own cloud (CL1)
    let onCloud: () -> Void
    /// the mail records, which turn mail on (B12)
    let onMailRecords: () -> Void
}

struct IndexerView: View {
    let places: IndexerPlaces

    var body: some View {
        SidecarScreen(open: IndexerController.init) { screen, controller in
            IndexerPage(screen: screen, controller: controller, places: places)
        }
    }
}

private struct IndexerPage: View {
    let screen: IndexerScreen?
    let controller: IndexerController?
    let places: IndexerPlaces

    @Environment(\.computePlans) private var plans
    @State private var step: IndexerStep?

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitScreen(title: sidecarText("burner_indexer")) {
            if let screen, screen.isMailOff {
                let off = IndexerWords.mailOff(screen)
                KitSection {
                    KitMessage(
                        text: off.text,
                        action: off.turnOn.map { KitAction(label: $0, run: places.onMailRecords) }
                    )
                }
            } else {
                reading
            }
        }
        .modifier(IndexerSheets(screen: screen, controller: controller, step: $step))
    }

    private var reading: some View {
        KitRead(
            shown: shown,
            words: burnerReadWords(
                shown,
                empty: sidecarText("burner_indexer_unknown"),
                failed: sidecarText("burner_indexer_unknown")
            ),
            onRetry: { controller?.retry() }
        ) {
            if let screen {
                content(screen)
            }
        }
        .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
    }

    @ViewBuilder
    private func content(_ screen: IndexerScreen) -> some View {
        switch screen.indexer {
        case SdkSidecarMailIndexerNone:
            setup(screen)
        case SdkSidecarMailIndexerStanding:
            standing(screen)
        default:
            // never offers another: a person could buy a second one
            KitSection {
                KitMessage(
                    text: sidecarText("burner_indexer_unknown"),
                    action: KitAction(label: String(localized: "Retry")) { controller?.retry() }
                )
            }
        }
    }

    // MARK: B10, why an indexer, and the ways to one that this network has

    private struct Way: Identifiable {
        let id: String
    }

    @ViewBuilder
    private func setup(_ screen: IndexerScreen) -> some View {
        // a way this build doesn't know is not offered
        let ways = screen.options.filter { IndexerWords.way($0) != nil }.map(Way.init)
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitNote(text: sidecarText("burner_indexer_why"))
                if !screen.computerAsk.isEmpty {
                    KitNote(text: sidecarText("burner_indexer_own_computer"))
                }
                if !screen.receiver.isEmpty {
                    KitNote(text: sidecarText("burner_provider_elsewhere", screen.receiver))
                }
            }
        }
        if let asked = IndexerWords.asked(screen) {
            KitSection {
                KitMessage(text: asked, isInCard: true)
            }
        }
        // a network may have no way at all, which the words above say
        if screen.optionsShown.body != .empty, screen.optionsShown.body != .content || !ways.isEmpty {
            self.ways(ways, screen)
        }
    }

    private func ways(_ ways: [Way], _ screen: IndexerScreen) -> some View {
        KitSection {
            if screen.optionsShown.body != .content {
                KitRead(
                    shown: screen.optionsShown,
                    words: burnerReadWords(screen.optionsShown, empty: ""),
                    skeletonCount: 2,
                    isInCard: true,
                    onRetry: { controller?.retry() }
                ) {
                    EmptyView()
                }
            }
            KitRows(rows: ways) { way in
                row(way.id, screen)
            }
        }
    }

    private func row(_ way: String, _ screen: IndexerScreen) -> some View {
        let open = opens(way)
        let detail: String?
        switch way {
        case SdkSidecarMailIndexerComputer:
            detail = screen.store.flatMap { $0.name.isEmpty ? nil : $0.name }
        case SdkSidecarMailIndexerCloud:
            detail = sidecarText("cloud_setup_entry_line")
        default:
            detail = nil
        }
        return KitRow(
            title: IndexerWords.way(way) ?? "",
            supporting: open == nil
                ? KitRules.facts([detail, sidecarText("sidecar_state_unavailable")]) : detail,
            end: open == nil ? .none : .go(),
            isEnabled: open != nil,
            supportingLines: 3,
            action: open
        )
    }

    /// nil for a way that can't be opened here.
    private func opens(_ way: String) -> (() -> Void)? {
        switch way {
        case SdkSidecarMailIndexerComputer:
            return { step = .store }
        case SdkSidecarMailIndexerPair:
            return places.onPair
        case SdkSidecarMailIndexerMove:
            return places.onMove
        case SdkSidecarMailIndexerCloud:
            return places.onCloud
        case SdkSidecarMailIndexerSellers:
            // an enclave's offer with its price (T67)
            return plans.map { plans in { plans.openEnclave(isIndexer: true) } }
        default:
            return nil
        }
    }

    // MARK: B11, the one that stands, its machine if it is an enclave, and who
    // answers searches

    @ViewBuilder
    private func standing(_ screen: IndexerScreen) -> some View {
        if let notice = screen.notice {
            KitSection(title: sidecarText("burner_indexer_notice")) {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    IndexerNoticeLines(notice: notice, isShared: screen.isMailShared, isWhole: true)
                }
                .privacySensitive()
            }
        }
        if !screen.savedMailId.isEmpty {
            KitSection {
                KitGroup { savedMail(screen) }
            }
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("burner_indexer_standing"),
                    supporting: screen.domains.isEmpty ? nil : sidecarText(
                        "burner_indexer_receives",
                        screen.domains.map(burnerAddress).formatted(.list(type: .and))
                    ),
                    supportingLines: 3
                )
            }
        }
        if screen.isStorageFull {
            KitSection {
                KitMessage(text: sidecarText("burner_storage_full"), isInCard: true)
            }
        }
        if screen.hasProblem {
            KitSection {
                KitMessage(text: sidecarText("burner_indexer_problem"), isInCard: true)
            }
        }
        ForEach(screen.machines) { machine in
            KitSection {
                KitGroup {
                    IndexerMachineRows(
                        machine: machine,
                        screen: screen,
                        controller: controller,
                        onKeeper: { step = .keeper(enclaveId: machine.id) },
                        onCredits: places.onCredits
                    )
                }
            }
        }
        KitSection(title: sidecarText("burner_search_indexers")) {
            if screen.searchers.isEmpty {
                KitRead(
                    shown: screen.searchShown,
                    words: burnerReadWords(screen.searchShown, empty: String(localized: "None")),
                    skeletonCount: 1,
                    isInCard: true,
                    onRetry: { controller?.retry() }
                ) {
                    EmptyView()
                }
            }
            KitRows(rows: screen.searchers) { searcher in
                self.searcher(searcher, screen)
            }
        }
    }

    /// Each member's own switch. It shows what is, and what it would change is
    /// asked first.
    @ViewBuilder
    private func savedMail(_ screen: IndexerScreen) -> some View {
        KitRow(
            title: sidecarText("burner_indexer_mail_allow"),
            supporting: screen.isMailShared
                ? sidecarText("burner_indexer_mail_shared") : sidecarText("burner_indexer_mail_allow_line"),
            end: screen.mailboxTask.isRunning
                ? .busy : .toggle(isOn: screen.isMailShared) { controller?.reviewMailbox($0) },
            isEnabled: screen.isMailShared ? screen.canStopMail : screen.canShareMail,
            isWhole: true
        )
        if let said = IndexerWords.task(screen.mailboxTask) {
            KitRow(title: said)
        }
    }

    private func searcher(_ searcher: IndexerScreen.Searcher, _ screen: IndexerScreen) -> some View {
        let end: KitEnd
        if searcher.isOwn {
            end = .none
        } else if searcher.task.isRunning {
            end = .busy
        } else {
            end = .toggle(isOn: searcher.isAllowed) { controller?.allowSearch(searcher.memberId, $0) }
        }
        return KitRow(
            title: searcher.name,
            supporting: KitRules.facts([
                IndexerWords.searcher(searcher.state),
                searcher.member,
                IndexerWords.task(searcher.task),
            ]),
            end: end,
            isEnabled: screen.searchShown.stale == .none
        )
    }
}

/// One enclave: what it does, what it costs, and who keeps it.
private struct IndexerMachineRows: View {
    let machine: IndexerScreen.Machine
    let screen: IndexerScreen
    let controller: IndexerController?
    let onKeeper: () -> Void
    let onCredits: () -> Void

    private var isBusy: Bool { machine.task.isRunning }

    var body: some View {
        KitRow(
            title: machine.name.isEmpty ? sidecarText("burner_indexer") : machine.name,
            supporting: KitRules.facts([
                IndexerWords.machine(machine),
                machine.shape,
                machine.provider,
                machine.tierId.isEmpty ? machine.label : nil,
                machine.isTierOff ? sidecarText("model_tiers_enclave_off") : nil,
            ]),
            end: isBusy ? .busy : .menu(menu, label: sidecarText("burner_more")),
            isWhole: true,
            pill: ModelTierWords.pill(machine.tierId)
        )
        if let said = IndexerWords.task(machine.task) {
            if machine.task.errorId == SdkSidecarMailErrorIndexerUnfunded {
                KitRow(title: said, end: .go(sidecarText("compute_add_credit")), action: onCredits)
            } else {
                KitRow(title: said)
            }
        }
        // else it stands at the person's own switch
        if screen.savedMailId.isEmpty, let said = IndexerWords.task(screen.mailboxTask) {
            KitRow(title: said)
        }
        if 0 < machine.monthNanoUsd {
            KitRow(title: sidecarText(
                "compute_per_month",
                KitMoney.text(nanoUsd: machine.monthNanoUsd, form: .price)
            ))
        }
        if machine.isReserveKnown {
            KitRow(
                title: sidecarText("burner_indexer_reserve"),
                supporting: machine.reservedUntil
                    .map { sidecarText("burner_indexer_reserved", CategoryWords.date($0)) }
                    ?? sidecarText("burner_indexer_reserve_line"),
                end: .toggle(isOn: machine.isReserveRenewed) { controller?.setReserve(machine.id, $0) },
                isEnabled: screen.canChange && !isBusy,
                supportingLines: 3
            )
        }
        KitRow(
            title: sidecarText("burner_indexer_keeper"),
            supporting: sidecarText("burner_indexer_keeper_line"),
            end: .go(machine.keeperId.isEmpty
                ? String(localized: "None") : machine.keeperName.isEmpty ? nil : machine.keeperName),
            isEnabled: screen.canChange && !isBusy,
            supportingLines: 3,
            action: onKeeper
        )
    }

    private var menu: [KitAction] {
        // not known which of the two it is, so there is no switch
        let mail = !screen.savedMailId.isEmpty ? [] : [
            KitAction(label: sidecarText("burner_indexer_mail_allow"), isEnabled: screen.canShareMail) {
                controller?.reviewMailbox(true)
            },
            KitAction(label: sidecarText("burner_indexer_mail_stop"), isEnabled: screen.canStopMail) {
                controller?.reviewMailbox(false)
            },
        ]
        return mail + [
            IndexerWords.isStopped(machine) ? nil : KitAction(
                label: sidecarText("burner_indexer_stop"),
                isDanger: true,
                isEnabled: screen.canChange
            ) {
                controller?.reviewStop(machine.id)
            },
            KitAction(label: sidecarText("burner_indexer_delete"), isDanger: true, isEnabled: screen.canChange) {
                controller?.reviewDelete(machine.id)
            },
        ].compactMap { $0 }
    }
}

enum IndexerWords {
    /// While mail is off for the whole network: who turned it off or that it was
    /// never on, who can turn it on, and the button for one who can.
    static func mailOff(_ screen: IndexerScreen) -> (text: String, turnOn: String?) {
        let wasOn = screen.isMailTurnedOff
        let said = sidecarText(wasOn ? "burner_mail_turned_off" : "burner_mail_off")
        switch screen.mailOffAsk {
        case SdkSidecarBurnerAskSetUp:
            return (said, sidecarText(wasOn ? "burner_mail_turn_on_again" : "burner_records_enable"))
        case SdkSidecarBurnerAskAdmin:
            return (said + "\n" + sidecarText(wasOn ? "burner_mail_turned_off_ask" : "burner_mail_off_ask"), nil)
        default:
            return (said, nil)
        }
    }

    /// A way to have an indexer, nil for one this build doesn't know.
    static func way(_ way: String) -> String? {
        switch way {
        case SdkSidecarMailIndexerComputer:
            return sidecarText("burner_provider_store")
        case SdkSidecarMailIndexerCloud:
            return sidecarText("cloud_setup_entry")
        case SdkSidecarMailIndexerPair:
            return sidecarText("burner_provider_pair")
        case SdkSidecarMailIndexerMove:
            return sidecarText("burner_indexer_move")
        case SdkSidecarMailIndexerSellers:
            return sidecarText("cloud_kind_indexer_enclave")
        default:
            return nil
        }
    }

    /// Whom to ask for one, nil where the person can set it up.
    static func asked(_ screen: IndexerScreen) -> String? {
        if screen.needsOwner {
            return sidecarText("burner_indexer_own_computer_owner")
        }
        return screen.needsAdmin ? sidecarText("burner_indexer_ask") : nil
    }

    static func isStopped(_ machine: IndexerScreen.Machine) -> Bool {
        ["stopped", "stopping", "failed"].contains(machine.state)
    }

    /// What the machine does. A state the core could not say is never said to
    /// run.
    static func machine(_ machine: IndexerScreen.Machine) -> String {
        switch machine.state {
        case "requested", "provisioning":
            return sidecarText("sidecar_state_starting")
        case "running":
            return machine.isUnreachable
                ? sidecarText("burner_indexer_unreachable") : sidecarText("burner_indexer_running")
        case "stopping":
            return sidecarText("burner_indexer_stopping")
        case "failed":
            return sidecarText("burner_indexer_lost")
        case "stopped":
            switch machine.stopCause {
            case "balance":
                return sidecarText("burner_indexer_stopped_balance")
            case "loss":
                return sidecarText("burner_indexer_lost")
            default:
                return sidecarText("burner_indexer_stopped")
            }
        default:
            return sidecarText("burner_indexer_unknown")
        }
    }

    static func searcher(_ state: String) -> String? {
        switch state {
        case "online":
            return sidecarText("burner_indexer_online")
        case "busy":
            return sidecarText("burner_indexer_busy")
        case "unreachable":
            return sidecarText("burner_indexer_unreachable")
        default:
            return nil
        }
    }

    static func task(_ task: BurnerTask) -> String? {
        // it was done, and another device is still to follow
        if task.errorId == SdkSidecarMailErrorIndexerPending {
            return sidecarText("burner_indexer_pending")
        }
        return task.words(unknown: sidecarText("burner_group_write_unknown"), refused: refusal)
    }

    static func refusal(_ errorId: String) -> String {
        switch errorId {
        case SdkSidecarMailErrorIndexerChanged:
            return sidecarText("burner_records_changed")
        case SdkSidecarMailErrorIndexerDisclosure:
            return sidecarText("burner_indexer_disclosure")
        case SdkSidecarMailErrorIndexerKeeper:
            return sidecarText("burner_indexer_keeper_refused")
        case SdkSidecarMailErrorIndexerUnfunded:
            return sidecarText("burner_indexer_unfunded")
        case SdkSidecarMailErrorIndexerPending:
            return sidecarText("burner_indexer_pending")
        default:
            return sidecarText("burner_unavailable")
        }
    }
}
