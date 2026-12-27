//
//  ForwardingController.swift
//  URnetwork
//
//  The one address outside the network that a person's mail goes on to, and
//  whose mail does, as plain values (sdk,
//  sidecar_mail_forwarding_view_controller.go). Neither an address nor a code
//  is ever logged.
//

import Foundation
import URnetworkSdk

struct ForwardingScreen: SidecarScreenValue, CustomStringConvertible {
    /// An address of the person's, or a category, whose mail may go on.
    struct Source: SidecarRow, CustomStringConvertible {
        let id: String
        let version: Int64
        /// the person's name for it, "" for none
        let name: String
        let address: String
        /// chosen on this page
        let isOn: Bool

        var description: String { "ForwardingScreen.Source" }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarMailForwarding* value, "" until it was read
    var stateId = ""
    /// the confirmed address
    var to = ""
    /// an SdkSidecarMailForwarding* value, "" while it isn't paused
    var pausedReasonId = ""
    var todayCount = 0
    var limitCount = 0
    /// those that stayed here alone, because of the limit
    var leftCount = 0
    /// the address in the field: the confirmed one until the person changes it
    var address = ""
    var isAddressInvalid = false
    var sources = SidecarRows<Source>()
    var canSearch = false
    /// the address that a code waits for, "" for none
    var codeTo = ""
    var triesLeft = 0
    var canSendCode = false
    var canConfirm = false
    var canSave = false
    var canTurnOff = false
    var task = BurnerTask()
    /// an SdkSidecarMailForwardingTask* value, "" for none
    var taskKind = ""

    /// It names who the person writes to, so it is never printed.
    var description: String { "ForwardingScreen" }

    func isRunning(_ kind: String) -> Bool { task.isRunning && taskKind == kind }
}

final class ForwardingController: SidecarScreenController {
    private let forwarding: SdkSidecarMailForwardingViewController

    init?(_ source: SidecarSource) {
        guard let forwarding = source.sidecar.openMailForwardingViewController(source.api) else { return nil }
        self.forwarding = forwarding
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = forwarding.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { forwarding.start() }
    func stop() { forwarding.stop() }
    func close() { forwarding.close() }

    func read(after held: ForwardingScreen?) -> ForwardingScreen? {
        sidecarRead(after: held, from: ForwardingScreen(), since: forwarding.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.stateId = snapshot.stateId
            next.to = snapshot.to
            next.pausedReasonId = snapshot.pausedReasonId
            next.todayCount = snapshot.todayCount
            next.limitCount = snapshot.limitCount
            next.leftCount = snapshot.leftCount
            next.address = snapshot.address
            next.isAddressInvalid = snapshot.addressInvalid
            next.canSearch = snapshot.canSearch
            next.codeTo = snapshot.codeTo
            next.triesLeft = snapshot.triesLeft
            next.canSendCode = snapshot.canSendCode
            next.canConfirm = snapshot.canConfirm
            next.canSave = snapshot.canSave
            next.canTurnOff = snapshot.canTurnOff
            next.task = BurnerTask(snapshot.task)
            next.taskKind = snapshot.taskKind
            return next.sources.apply(snapshot.list) { index in
                snapshot.sources?.get(index).map {
                    .init(id: $0.key, version: $0.version, name: $0.name, address: $0.address, isOn: $0.on)
                }
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func retry() { forwarding.refresh() }
    func search(_ query: String) { forwarding.search(query) }
    func loadMore() { forwarding.loadMore() }
    func edit(address: String) { forwarding.editAddress(address) }
    func set(_ source: ForwardingScreen.Source, isOn: Bool) { forwarding.setSource(source.id, on: isOn) }
    /// After the person said yes to it, as `save`: copies of their mail leave
    /// the network.
    func sendCode() { forwarding.sendCode() }
    func save() { forwarding.save() }
    func confirm(_ code: String) { forwarding.confirm(code) }
    func dropCode() { forwarding.dropCode() }
    func turnOff() { forwarding.turnOff() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailForwardingListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailForwardingChanged() { changed() }
}
