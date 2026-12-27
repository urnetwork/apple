//
//  BotAgentAddressController.swift
//  URnetwork
//
//  The email address of one agent as plain values (DESIGN-UI T8; sdk,
//  sidecar_agent_mail_address_view_controller.go). The address is never logged.
//

import Foundation
import URnetworkSdk

struct BotAgentAddressScreen: SidecarScreenValue, CustomStringConvertible {
    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarAgentMailAddress* value, "" until it is known
    var stateId = ""
    /// its address, or the one that it can have
    var address = ""
    var canCreate = false
    var canDelete = false
    var task = BurnerTask()
    /// an SdkSidecarAgentMailAddressTask* value, "" for none
    var taskKind = ""

    /// It has an address of the person's, so it is never printed.
    var description: String { "BotAgentAddressScreen" }

    func isRunning(_ kind: String) -> Bool { task.isRunning && taskKind == kind }
}

final class BotAgentAddressController: SidecarScreenController {
    private let address: SdkSidecarAgentMailAddressViewController

    init?(_ source: SidecarSource, name: String) {
        guard let address = source.sidecar.openAgentMailAddressViewController(source.api, name: name) else { return nil }
        self.address = address
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = address.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { address.start() }
    func stop() { address.stop() }
    func close() { address.close() }

    func read(after held: BotAgentAddressScreen?) -> BotAgentAddressScreen? {
        guard let snapshot = address.getSnapshot(), snapshot.version != held?.version else { return nil }
        return BotAgentAddressScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            stateId: snapshot.stateId,
            address: snapshot.address,
            canCreate: snapshot.canCreate,
            canDelete: snapshot.canDelete,
            task: BurnerTask(snapshot.task),
            taskKind: snapshot.taskKind
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { address.refresh() }
    /// Once the person said yes to it.
    func create() { address.create() }
    /// Once the person said yes to it: mail to it is refused from then on.
    func delete() { address.delete() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarAgentMailAddressListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func agentMailAddressChanged() { changed() }
}
