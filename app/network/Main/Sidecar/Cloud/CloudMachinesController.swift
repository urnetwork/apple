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
    /// an SdkSidecarCloudMachineAct*, "" for none
    var actId = ""
    var notice: CloudNotice?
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
                actId: snapshot.actId,
                notice: CloudNotice(
                    id: snapshot.noticeId, errorId: snapshot.noticeErrorId, text: snapshot.noticeText
                )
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
    func start(_ machine: CloudMachine) { machines.startMachine(machine.id) }
    func stop(_ machine: CloudMachine) { machines.stopMachine(machine.id) }
    /// Moves the machine to what `price` is of.
    func resize(_ price: CloudPrice) { machines.resize(price.version) }
    /// `withStore` is the person's own "Delete the store too".
    func delete(_ machine: CloudMachine, withStore: Bool) { machines.delete(machine.id, withStore: withStore) }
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
