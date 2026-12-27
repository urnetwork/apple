//
//  CloudMachinesController.swift
//  URnetwork
//
//  The machines in the person's own cloud that this device manages, over the
//  sdk's SidecarCloudMachinesViewController (DESIGN-UI CL10).
//

import Foundation
import URnetworkSdk

struct CloudMachinesScreen: SidecarScreenValue {
    var version: Int64 = 0
    var shown = KitShown.loading
    var machines: [CloudMachine] = []
    /// the machine that is open, "" for none, and what is known of it, nil
    /// until it is read
    var openId = ""
    var machine: CloudMachine?
    var machineShown = KitShown.loading
    /// this device keeps no key for it, or the cloud took it away
    var needsSignIn = false
    var canSignIn = false
    var sizeIds: [String] = []
    /// what the price is of, at first what the machine has
    var sizeId = ""
    var diskGib: Int64 = 0
    var price: CloudPrice?
    var priceShown = KitShown.loading
    var canResize = false
    /// the cloud lets this device in no more, so it can't delete the machine
    /// that is open. The person can, in the cloud's console
    var canDeleteRemoved = false
    /// an SdkSidecarCloudMachineAct*, "" for none
    var actId = ""
    /// the start of the enclave that is open waits for the page of the
    /// privacy tiers, and goes on by itself once that is accepted
    var needsTiers = false
    var notice: CloudNotice?
    /// what the last delete left at the cloud
    var left = CloudLeft()
    /// the machine that is open costs nothing any more, and its delete waits
    var canFinishDelete = false
    /// that opens Google's page first, one press for both
    var finishSignsIn = false
    /// the sign-in waits for the link in AWS's console
    var canPasteLink = false
    var linkErrorId = ""

    /// An unfinished machine is dealt with on its card in the list.
    var isUnfinishedOpen: Bool {
        machine?.isUnfinished ?? machines.contains { $0.id == openId && $0.isUnfinished }
    }

    /// The machine that has a page now, nil for none.
    var detailId: String? {
        openId.isEmpty || isUnfinishedOpen ? nil : openId
    }

    /// What the page of the machine that is open has at its foot.
    enum Foot {
        case signIn, start, stop
        /// the sign-in's page is open: the way out of it
        case waiting
        /// what cost money is deleted, and the free rest waits
        case finishDelete
        /// its cloud's own page, and taking it off the list
        case unchecked
    }

    var foot: Foot? {
        if machine?.unchecked != nil { return .unchecked }
        if isSigningIn { return .waiting }
        if isEmptied { return .finishDelete }
        // a machine whose first read was refused is known by its id alone
        if needsSignIn { return .signIn }
        switch machine?.stateId {
        case SdkSidecarCloudMachineStopped: return .start
        case SdkSidecarCloudMachineRunning: return .stop
        default: return nil
        }
    }

    /// The machine and its disk are deleted: nothing of it can be started,
    /// changed or priced.
    var isEmptied: Bool { machine?.stateId == SdkSidecarCloudMachineEmptied }

    /// Closing the browser's page doesn't end the wait for AWS's console.
    var isSigningIn: Bool { actId == SdkSidecarCloudMachineActSignIn && canPasteLink }

    var offersDelete: Bool { machine != nil && machine?.unchecked == nil && !needsSignIn && !isEmptied }
    var offersSize: Bool { offersDelete && !sizeIds.isEmpty }
}

/// What the card of an unfinished machine says and offers. Only the machine
/// that is open has an act or a notice.
struct CloudUnfinished {
    let line: String
    /// which one it is, nil where the record has nothing to tell it by
    let about: String?
    /// how the last act on it went, beside `line`
    let note: String?
    /// its cloud wants a sign-in before the rest can be deleted
    let asksSignIn: Bool
    /// the person may say that they deleted it themselves
    let canDeleteRemoved: Bool
    let isBusy: Bool

    init(_ machine: CloudMachine, in screen: CloudMachinesScreen) {
        let isOpen = screen.openId == machine.id
        let notice = isOpen ? screen.notice : nil
        // the read after a refused delete may succeed, and then only the
        // notice still has it
        let isRefusedForSignIn = [SdkSidecarCloudErrorSignIn, SdkSidecarCloudErrorAccessRemoved]
            .contains(notice?.errorId ?? "")
        // Google ended that sign-in, or it was to another project: `note` says
        // so, and it is asked for again
        let isAskedAgain = [SdkSidecarCloudErrorSignInEnded, SdkSidecarCloudErrorOtherAccount]
            .contains(notice?.errorId ?? "")
        let isDeleting = isOpen && screen.actId == SdkSidecarCloudMachineActDelete
        let cloud = CloudWords.name(machine.cloudId)
        asksSignIn = isOpen && !isDeleting && (screen.needsSignIn || isRefusedForSignIn || isAskedAgain)
        canDeleteRemoved = isOpen && screen.canDeleteRemoved
        isBusy = isDeleting || (isOpen && screen.actId == SdkSidecarCloudMachineActSignIn)
        line = asksSignIn ? sidecarText("cloud_unfinished_signin", cloud) : sidecarText("cloud_unfinished_line", cloud)
        about = KitRules.facts([
            CloudWords.kind(machine.kindId),
            machine.regionId.isEmpty ? nil : sidecarAddress(machine.regionId),
            machine.accountName.isEmpty ? nil : sidecarAddress(machine.accountName),
        ])
        note = isRefusedForSignIn ? nil : notice.map { CloudWords.machineNotice($0, cloudId: machine.cloudId) }
    }
}

final class CloudMachinesController: SidecarScreenController {
    private let machines: SdkSidecarCloudMachinesViewController
    private var machineId: String

    /// `machineId` is one to open at first, "" for the list.
    init?(_ source: SidecarSource, machineId: String) {
        guard let machines = source.sidecar.openCloudMachinesViewController(source.api) else { return nil }
        self.machines = machines
        self.machineId = machineId
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = machines.add(CloudMachinesChanges(changed))
        return { sub?.close() }
    }

    func start() {
        machines.start()
        if !machineId.isEmpty {
            // once: the person can go back from it
            machines.open(machineId)
            machineId = ""
        }
    }

    func stop() { machines.stop() }
    func close() { machines.close() }

    func read(after held: CloudMachinesScreen?) -> CloudMachinesScreen? {
        sidecarRead(after: held, from: CloudMachinesScreen(), since: machines.getSnapshotSince) { next, snapshot in
            next = CloudMachinesScreen(
                version: snapshot.version,
                shown: KitShown(snapshot.read),
                machines: sidecarValues(
                    snapshot.machines?.len(), { snapshot.machines?.get($0) }, CloudMachine.init
                ),
                openId: snapshot.machineKey,
                machine: snapshot.machine.map(CloudMachine.init),
                machineShown: KitShown(snapshot.machineRead),
                needsSignIn: snapshot.needsSignIn,
                canSignIn: snapshot.canSignIn,
                sizeIds: snapshot.sizeIds.map(sidecarStrings) ?? [],
                sizeId: snapshot.sizeId,
                diskGib: snapshot.diskGib,
                price: snapshot.price.map(CloudPrice.init),
                priceShown: KitShown(snapshot.priceRead),
                canResize: snapshot.canResize,
                canDeleteRemoved: snapshot.canDeleteRemoved,
                actId: snapshot.actId,
                needsTiers: snapshot.needsTiers,
                notice: CloudNotice(
                    id: snapshot.noticeId, errorId: snapshot.noticeErrorId, text: snapshot.noticeText
                ),
                left: CloudLeft(
                    parts: CloudPart.values(snapshot.left), hasIndexer: snapshot.leftIndexer, cloudId: snapshot.leftCloudId
                ),
                canFinishDelete: snapshot.canFinishDelete,
                finishSignsIn: snapshot.finishSignsIn,
                canPasteLink: snapshot.canPasteLink,
                linkErrorId: snapshot.linkErrorId
            )
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { machines.refresh() }
    func open(_ machine: CloudMachine) { machines.open(machine.id) }
    func closeMachine() { machines.closeMachine() }
    /// The size and the disk to price. The disk only grows.
    func setSize(_ sizeId: String, diskGib: Int64) { machines.setSize(sizeId, diskGib: diskGib) }
    func signInHere(machineId: String) { machines.sign(inHere: machineId) }
    func cancelSignIn() { machines.cancelSignIn() }
    func openSignInPageAgain() { machines.openSignInPageAgain() }
    /// The link that AWS's console shows. Never logged.
    func setConsoleLink(_ link: String) { machines.setConsoleLink(link) }
    /// Deletes the free rest. Nothing that costs money or holds data is left.
    func finishDelete(_ machine: CloudMachine) { machines.finishDelete(machine.id) }
    func start(_ machine: CloudMachine) { machines.startMachine(machine.id) }
    /// Not now, where a start waits for the page of the privacy tiers.
    func cancelStart() { machines.cancelStart() }
    func stop(_ machine: CloudMachine) { machines.stopMachine(machine.id) }
    /// Moves the machine to what `price` is of.
    func resize(_ price: CloudPrice) { machines.resize(price.version) }
    /// `withStore` is the person's own "Delete the store too".
    func delete(_ machine: CloudMachine, withStore: Bool) { machines.delete(machine.id, withStore: withStore) }
    /// The same for one that has no page. Opened anew: one that was opened
    /// before the list was read isn't known to the controller, which would do
    /// nothing.
    func deleteUnfinished(_ machine: CloudMachine, withStore: Bool) {
        machines.closeMachine()
        machines.open(machine.id)
        machines.delete(machine.id, withStore: withStore)
    }
    /// Takes one off the record that the person deleted in the cloud's own
    /// console. Only where `canDeleteRemoved` offers it.
    func deleteRemoved(_ machine: CloudMachine, withStore: Bool) {
        machines.deleteRemoved(machine.id, withStore: withStore)
    }
    /// Takes one that only a removed device wrote down off the list, once the
    /// person confirmed it. No cloud is asked.
    func forget(_ machine: CloudMachine) { machines.forget(machine.id) }
    func dismissNotice() { machines.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class CloudMachinesChanges: NSObject, SdkSidecarCloudMachinesViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func cloudMachinesViewChanged() {
        changed()
    }
}
