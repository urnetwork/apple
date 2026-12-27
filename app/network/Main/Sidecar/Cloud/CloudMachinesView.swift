//
//  CloudMachinesView.swift
//  URnetwork
//
//  The machines in the person's own cloud that this device manages (DESIGN-UI
//  CL10). A machine stands beside the list where there is room.
//

import SwiftUI
import URnetworkSdk

struct CloudMachinesLinks {
    /// the setup, for a new machine with "" or for one still being made
    let setup: (_ machineId: String, _ kindId: String) -> Void
    /// moving the network's storage off a machine (ST7)
    let moveStorage: () -> Void
}

struct CloudMachinesView: View {
    /// one to open at first, "" for the list
    var machineId = ""
    let links: CloudMachinesLinks

    var body: some View {
        SidecarDetailScreen(
            open: { [machineId] in CloudMachinesController($0, machineId: machineId) },
            detailId: { $0.detailId },
            onCloseDetail: { $0.closeMachine() }
        ) { screen, controller in
            CloudMachineList(screen: screen ?? CloudMachinesScreen(), controller: controller, links: links)
        } detail: { screen, controller in
            CloudMachinePage(screen: screen, controller: controller, links: links)
                .id(screen.openId)
                .modelTiersSheet(isNeeded: screen.needsTiers) { controller?.cancelStart() }
        }
        // opened at a machine, it is another one
        .environment(\.sidecarPages, nil)
    }
}

private struct CloudMachineList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: CloudMachinesScreen
    let controller: CloudMachinesController?
    let links: CloudMachinesLinks

    /// the unfinished enclave whose Delete is asked about
    @State private var asked: CloudMachine?
    /// the one that the person says they deleted themselves
    @State private var removed: CloudMachine?

    var body: some View {
        KitScreen(title: sidecarText("cloud_machines_title")) {
            ForEach(screen.machines.filter(\.isUnfinished)) { machine in
                CloudUnfinishedCard(
                    machine: machine, screen: screen, controller: controller, onDelete: { asked = machine },
                    onRemoved: { removed = machine }
                )
            }
            if screen.canHandInLink, screen.isUnfinishedOpen {
                CloudMachineConsoleWait(screen: screen, controller: controller)
            }
            if screen.openId.isEmpty, let notice = screen.notice {
                CloudMachineNotice(
                    notice: notice, cloudId: screen.left.cloudId, controller: controller, left: screen.left
                )
            }
            KitRead(
                shown: screen.shown,
                words: .page(empty: sidecarText("cloud_machines_none"), failed: sidecarText("cloud_machines_unread")),
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                KitRows(rows: screen.machines.filter { !$0.isUnfinished }) { machine in
                    KitRow(
                        title: CloudWords.kind(machine.kindId),
                        supporting: CloudWords.about(machine),
                        end: machine.unchecked == nil ? CloudWords.state(machine.stateId) : .go(),
                        isSelected: machine.id == besideId,
                        // the controller has one machine at a time
                        isEnabled: screen.actId.isEmpty || !screen.isUnfinishedOpen,
                        isWhole: machine.unchecked != nil,
                        pill: ModelTierWords.pill(machine.tierId)
                    ) { open(machine) }
                }
            }
            if screen.shown.body == .content || screen.shown.body == .empty {
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("cloud_setup_entry"), end: .go()) { links.setup("", "") }
                    }
                }
            }
        }
        .sidecarSheet(asked, id: \.id, onClose: { asked = nil }) { machine in
            CloudDeleteSheet(
                machine: machine,
                onDelete: {
                    controller?.deleteUnfinished(machine, withStore: $0)
                    asked = nil
                },
                onMove: {
                    asked = nil
                    links.moveStorage()
                },
                onCancel: { asked = nil }
            )
        }
        .sidecarSheet(removed, id: \.id, onClose: { removed = nil }) { machine in
            CloudRemovedSheet(
                machine: machine,
                onRemove: {
                    controller?.deleteRemoved(machine, withStore: $0)
                    removed = nil
                },
                onCancel: { removed = nil }
            )
        }
    }

    /// One that isn't made yet goes on in its setup.
    private func open(_ machine: CloudMachine) {
        if machine.isInSetup {
            links.setup(machine.id, machine.kindId)
        } else {
            controller?.open(machine)
        }
    }
}

/// An enclave that was left behind as the app was closed: what it may cost, and
/// its Delete, until it is gone. It can't be dismissed.
private struct CloudUnfinishedCard: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let machine: CloudMachine
    let screen: CloudMachinesScreen
    let controller: CloudMachinesController?
    let onDelete: () -> Void
    let onRemoved: () -> Void

    var body: some View {
        let card = CloudUnfinished(machine, in: screen)
        let isFree = screen.actId.isEmpty && controller != nil
        KitSection {
            KitAttentionCard(
                title: sidecarText("cloud_unfinished_title"), request: AnyHashable([machine.id, card.line])
            ) {
                text(card.line)
                if let about = card.about {
                    text(about)
                }
                if let note = card.note {
                    text(note)
                        .onAppear { KitAnnouncement.say(note) }
                        .onChange(of: note) { KitAnnouncement.say($0) }
                }
            } acts: {
                KitButton(
                    action: card.asksSignIn
                        ? KitAction(label: sidecarText("cloud_sign_in_here"), isEnabled: isFree) {
                            controller?.signInHere(machineId: machine.id)
                        }
                        : KitAction(
                            label: String(localized: "Delete"), isDanger: true, isEnabled: isFree, run: onDelete
                        ),
                    isBusy: card.isBusy
                )
                if card.canDeleteRemoved {
                    CloudRemovedButton(isEnabled: isFree, onRemoved: onRemoved)
                }
            }
        }
        .onChange(of: card.line) { KitAnnouncement.say($0) }
    }

    private func text(_ words: String) -> some View {
        Text(verbatim: words)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textColor)
    }
}

private struct CloudMachineNotice: View {
    let notice: CloudNotice
    let cloudId: String
    let controller: CloudMachinesController?
    var left = CloudLeft()

    var body: some View {
        KitSection {
            KitMessage(
                text: CloudWords.machineNotice(notice, cloudId: cloudId),
                // what may go on costing money goes with the page alone
                action: left.isEmpty
                    ? KitAction(label: sidecarText("dismiss")) { controller?.dismissNotice() } : nil,
                isInCard: true
            )
        }
        CloudLeftGroup(left: left)
    }
}

/// AWS's page is open for the sign-in to a machine there.
private struct CloudMachineConsoleWait: View {
    let screen: CloudMachinesScreen
    let controller: CloudMachinesController?

    var body: some View {
        CloudConsoleWait(
            canHandIn: screen.canHandInLink, errorId: screen.linkErrorId,
            // the page of a machine has it at its foot
            actions: screen.isUnfinishedOpen
                ? [KitAction(label: String(localized: "Cancel")) { controller?.cancelSignIn() }] : []
        ) { controller?.handIn(link: $0) }
    }
}

private struct CloudMachinePage: View {
    private enum Sheet: String {
        case size, disk, stop, resize, delete, removed, forget
    }

    @Environment(\.openURL) private var openURL
    @State private var sheet: Sheet?

    let screen: CloudMachinesScreen
    let controller: CloudMachinesController?
    let links: CloudMachinesLinks

    private var isFree: Bool { screen.actId.isEmpty && controller != nil }

    /// What the list knows of it stands while it is read, and when it can't be.
    private var shown: KitShown {
        guard screen.machine != nil, screen.machineShown.body != .content else { return screen.machineShown }
        if screen.machineShown.body == .skeleton || screen.needsSignIn { return KitShown(body: .content) }
        return KitShown(body: .content, stale: .refreshFailed, canRetry: screen.machineShown.canRetry)
    }

    var body: some View {
        let machine = screen.machine
        KitScreen(
            title: machine.map { CloudWords.kind($0.kindId) } ?? sidecarText("cloud_machines_title"),
            menu: screen.offersDelete ? [
                KitAction(label: String(localized: "Delete"), isDanger: true, isEnabled: isFree) { sheet = .delete },
            ] : []
        ) {
            if let notice = screen.notice {
                CloudMachineNotice(notice: notice, cloudId: machine?.cloudId ?? "", controller: controller)
            }
            if let unchecked = machine?.unchecked {
                KitSection(title: sidecarText("cloud_unchecked_title")) {
                    KitNote(text: CloudWords.unchecked(unchecked), tone: .caution)
                }
            }
            if screen.canHandInLink {
                CloudMachineConsoleWait(screen: screen, controller: controller)
            }
            if machine?.isEmptied == true {
                KitPageNote(sidecarText("cloud_emptied_line", CloudWords.name(machine?.cloudId ?? "")))
            }
            if screen.foot == .signIn {
                KitSection {
                    KitMessage(text: sidecarText("cloud_error_sign_in"), isInCard: true)
                }
            }
            if screen.canDeleteRemoved, machine != nil, machine?.unchecked == nil {
                KitSection {
                    CloudRemovedButton(isEnabled: isFree) { sheet = .removed }
                }
            }
            if let machine, !machine.reasonText.isEmpty {
                KitPageNote(
                    sidecarText("cloud_stopped_by", CloudWords.name(machine.cloudId), sidecarName(machine.reasonText))
                )
            }
            if machine != nil || !screen.needsSignIn {
                let unread = sidecarText("cloud_machines_unread")
                KitRead(
                    shown: shown, words: .page(empty: unread, failed: unread), onRetry: { controller?.refresh() }
                ) {}
                    .padding(.top, KitSpace.gap(.block))
            }
            if let machine {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: CloudWords.name(machine.cloudId),
                            supporting: machine.isTierOff ? sidecarText("model_tiers_enclave_off") : nil,
                            // what a removed device wrote says nothing of now
                            end: machine.unchecked == nil && !machine.isEmptied
                                ? CloudWords.state(machine.stateId) : .none,
                            isWhole: true,
                            pill: ModelTierWords.pill(machine.tierId)
                        )
                        KitFacts(facts: CloudWords.facts(machine, hasKind: false))
                    }
                }
                CloudPartsGroup(parts: machine.parts, cloudId: machine.cloudId)
                if machine.unchecked == nil, !machine.isEmptied {
                    KitPageNote(CloudWords.label(
                        machine.kindId, cloudId: machine.cloudId, confidentialId: machine.confidentialId
                    ))
                    KitPageNote(CloudWords.bills(machine.cloudId))
                }
                if screen.offersSize {
                    size(machine)
                }
            }
        }
        .kitFoot(isShown: screen.foot != nil) {
            if let unchecked = machine?.unchecked {
                uncheckedFoot(unchecked)
            } else if let foot {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    if screen.finishSignsIn {
                        KitNote(text: sidecarText("cloud_emptied_google_line"))
                    }
                    KitButton(action: foot.action, weight: foot.weight, isFullWidth: true, isBusy: foot.isBusy)
                }
            }
        }
        .sidecarSheet(sheet, id: \.rawValue, onClose: { sheet = nil }) { sheet in
            if let machine {
                self.sheet(sheet, of: machine)
            }
        }
    }

    /// The size and the disk to change to, with the price of that, and the
    /// change itself once it differs.
    private func size(_ machine: CloudMachine) -> some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("storage_move_size"), end: .go(CloudWords.size(screen.sizeId)), isEnabled: isFree
                ) { sheet = .size }
                KitRow(
                    title: sidecarText("cloud_disk"), end: .go(CloudWords.disk(screen.diskGib)), isEnabled: isFree
                ) { sheet = .disk }
                if screen.sizeId != machine.sizeId || screen.diskGib != machine.diskGib {
                    KitRow(
                        title: sidecarText("cloud_resize"),
                        supporting: resizePrice,
                        end: screen.actId == SdkSidecarCloudMachineActResize
                            ? .busy
                            : .act(KitAction(
                                label: String(localized: "Change"), isEnabled: screen.canResize && isFree
                            ) { sheet = .resize }),
                        isWhole: true
                    )
                }
            }
        }
    }

    private var resizePrice: String {
        if let price = screen.price { return CloudWords.month(micros: price.monthlyMicros) }
        return screen.priceShown.canRetry ? sidecarText("cloud_price_unread") : sidecarText("cloud_price_reading")
    }

    private struct Foot {
        let action: KitAction
        var weight = KitWeight.primary
        let isBusy: Bool
    }

    /// Nothing here can act on such a machine: its cloud's own page can, and the
    /// list can let it go.
    @ViewBuilder
    private func uncheckedFoot(_ unchecked: CloudMachine.Unchecked) -> some View {
        let forget = KitAction(label: sidecarText("cloud_forget"), isEnabled: isFree) { sheet = .forget }
        let isForgetting = screen.actId == SdkSidecarCloudMachineActForget
        if let console = unchecked.console {
            KitButtonPair(
                secondary: forget,
                primary: KitAction(label: sidecarText("cloud_unchecked_console")) { openURL(console) },
                isSecondaryBusy: isForgetting
            )
        } else {
            KitButton(action: forget, weight: .secondary, isFullWidth: true, isBusy: isForgetting)
        }
    }

    private var foot: Foot? {
        switch screen.foot {
        case .signIn:
            return Foot(
                action: KitAction(
                    label: sidecarText("cloud_sign_in_here"), isEnabled: screen.canSignIn && controller != nil
                ) { controller?.signInHere(machineId: screen.openId) },
                isBusy: false
            )
        case .waiting:
            return Foot(
                action: KitAction(label: String(localized: "Cancel")) { controller?.cancelSignIn() },
                weight: .secondary, isBusy: false
            )
        case .finishDelete:
            return Foot(
                action: KitAction(
                    label: sidecarText("cloud_finish_delete"), isEnabled: screen.canFinishDelete && controller != nil
                ) {
                    guard let machine = screen.machine else { return }
                    controller?.finishDelete(machine)
                },
                isBusy: screen.actId == SdkSidecarCloudMachineActDelete
            )
        case .start:
            return Foot(
                action: KitAction(label: sidecarText("svc_start_action"), isEnabled: isFree) {
                    guard let machine = screen.machine else { return }
                    controller?.start(machine)
                },
                isBusy: screen.actId == SdkSidecarCloudMachineActStart
            )
        case .stop:
            return Foot(
                action: KitAction(label: sidecarText("bot_run_stop"), isEnabled: isFree) { sheet = .stop },
                weight: .secondary,
                isBusy: screen.actId == SdkSidecarCloudMachineActStop
            )
        case .unchecked, nil:
            return nil
        }
    }

    @ViewBuilder
    private func sheet(_ sheet: Sheet, of machine: CloudMachine) -> some View {
        switch sheet {
        case .size:
            CloudPickSheet(
                heading: sidecarText("storage_move_size"),
                values: screen.sizeIds,
                chosen: screen.sizeId,
                words: CloudWords.size,
                onPick: { controller?.setSize($0, diskGib: screen.diskGib) },
                onClose: { self.sheet = nil }
            )
        case .disk:
            CloudPickSheet(
                heading: sidecarText("cloud_disk"),
                values: CloudWords.disks(set: screen.diskGib, least: machine.diskGib),
                chosen: screen.diskGib,
                words: CloudWords.disk,
                onPick: { controller?.setSize(screen.sizeId, diskGib: $0) },
                onClose: { self.sheet = nil }
            )
        case .stop:
            SidecarQuestion(
                title: sidecarText("cloud_stop_ask"),
                message: sidecarText("cloud_stop_means", CloudWords.name(machine.cloudId)),
                confirm: KitAction(label: sidecarText("bot_run_stop"), isDanger: true, isEnabled: isFree) {
                    controller?.stop(machine)
                    self.sheet = nil
                },
                onCancel: { self.sheet = nil }
            )
        case .resize:
            if let price = screen.price {
                SidecarQuestion(
                    title: sidecarText("cloud_resize_ask"),
                    message: sidecarText(
                        "cloud_resize_means", CloudWords.money(micros: price.monthlyMicros),
                        CloudWords.name(machine.cloudId)
                    ),
                    confirm: KitAction(label: sidecarText("cloud_resize"), isEnabled: isFree) {
                        controller?.resize(price)
                        self.sheet = nil
                    },
                    onCancel: { self.sheet = nil }
                )
            }
        case .delete:
            CloudDeleteSheet(
                machine: machine,
                onDelete: {
                    controller?.delete(machine, withStore: $0)
                    self.sheet = nil
                },
                onMove: {
                    self.sheet = nil
                    links.moveStorage()
                },
                onCancel: { self.sheet = nil }
            )
        case .forget:
            SidecarQuestion(
                title: sidecarText("cloud_forget_ask"),
                message: sidecarText("cloud_forget_means"),
                confirm: KitAction(label: sidecarText("cloud_forget"), isDanger: true, isEnabled: isFree) {
                    controller?.forget(machine)
                    self.sheet = nil
                },
                onCancel: { self.sheet = nil }
            )
        case .removed:
            CloudRemovedSheet(
                machine: machine,
                onRemove: {
                    controller?.deleteRemoved(machine, withStore: $0)
                    self.sheet = nil
                },
                onCancel: { self.sheet = nil }
            )
        }
    }
}

/// Where the cloud lets this device in no more, and so no Delete here can go
/// through: the person's word that they did it themselves.
private struct CloudRemovedButton: View {
    let isEnabled: Bool
    let onRemoved: () -> Void

    var body: some View {
        KitButton(
            action: KitAction(label: sidecarText("cloud_deleted_in_console"), isEnabled: isEnabled, run: onRemoved),
            weight: .text
        )
    }
}

/// It takes the machine off the list and deletes nothing, so it names the one
/// that the person should have deleted: one that still runs costs money, and
/// nothing here shows it any more.
private struct CloudRemovedSheet: View {
    // said anew each time the sheet opens
    @State private var withStore = false

    let machine: CloudMachine
    let onRemove: (_ withStore: Bool) -> Void
    let onCancel: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("cloud_deleted_in_console")) {
            KitSection {
                KitGroup {
                    KitFacts(facts: CloudWords.facts(machine))
                }
            }
            if machine.holdsStore {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("cloud_delete_store_too"),
                            end: .toggle(isOn: withStore) { withStore = $0 },
                            isWhole: true
                        )
                    }
                }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onCancel),
                primary: KitAction(
                    label: String(localized: "Remove"), isDanger: true, isEnabled: !machine.holdsStore || withStore
                ) { onRemove(withStore) }
            )
        }
    }
}

/// Never deletes the network's store silently: a machine that holds it says
/// so, offers the move, and takes a second yes.
private struct CloudDeleteSheet: View {
    // said anew each time the sheet opens
    @State private var withStore = false

    let machine: CloudMachine
    let onDelete: (_ withStore: Bool) -> Void
    let onMove: () -> Void
    let onCancel: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("cloud_delete_ask")) {
            KitSection {
                KitPlainText(
                    text: machine.holdsStore ? sidecarText("cloud_error_holds_store") : sidecarText("cloud_delete_means")
                )
                if machine.endsIndexer {
                    KitPlainText(text: sidecarText("cloud_delete_ends_indexer"))
                        .padding(.top, KitSpace.gap(.tight))
                }
            }
            if machine.holdsStore {
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("storage_move_title"), end: .go(), action: onMove)
                        KitRow(
                            title: sidecarText("cloud_delete_store_too"),
                            supporting: sidecarText("cloud_delete_means"),
                            end: .toggle(isOn: withStore) { withStore = $0 },
                            isWhole: true
                        )
                    }
                }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onCancel),
                primary: KitAction(
                    label: String(localized: "Delete"), isDanger: true, isEnabled: !machine.holdsStore || withStore
                ) { onDelete(withStore) }
            )
        }
    }
}
