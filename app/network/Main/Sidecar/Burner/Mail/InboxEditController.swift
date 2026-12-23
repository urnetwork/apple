//
//  InboxEditController.swift
//  URnetwork
//
//  Edit inbox as plain values: what the person calls one of their inboxes,
//  whether All inboxes takes its mail, and Delete address (DESIGN-UI B9; sdk,
//  sidecar_mail_inbox_edit_view_controller.go).
//

import Foundation
import URnetworkSdk

struct InboxEditScreen: SidecarScreenValue {
    var version: Int64 = 0
    var shown = KitShown.loading
    var address = ""
    var name = ""
    /// rises when the field is to take `name`
    var fillNumber: Int64 = 0
    var isInAllInboxes = true
    var canEdit = false
    var canSave = false
    var canDelete = false
    /// it is the person's one address
    var isOnly = false
    var isDeleted = false
    /// an SdkSidecarMailInboxAct* value, and what it came to
    var act = ""
    var task = BurnerTask()

    var isSaved: Bool { act == SdkSidecarMailInboxActSave && task.state == SdkSidecarMailTaskDone }

    func isRunning(_ act: String) -> Bool { self.act == act && task.isRunning }
}

final class InboxEditController: SidecarScreenController {
    private let inbox: SdkSidecarMailInboxEditViewController

    init?(_ source: SidecarSource, address: String) {
        guard let inbox = source.sidecar.openMailInboxEditViewController(source.api) else { return nil }
        self.inbox = inbox
        inbox.showInbox(address)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = inbox.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { inbox.start() }
    func stop() { inbox.stop() }
    func close() { inbox.close() }

    func read(after held: InboxEditScreen?) -> InboxEditScreen? {
        guard let snapshot = inbox.getSnapshot(), snapshot.version != held?.version else { return nil }
        return InboxEditScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            address: snapshot.address,
            name: snapshot.name,
            fillNumber: snapshot.fillNumber,
            isInAllInboxes: snapshot.inAllInboxes,
            canEdit: snapshot.canEdit,
            canSave: snapshot.canSave,
            canDelete: snapshot.canDelete,
            isOnly: snapshot.only,
            isDeleted: snapshot.deleted,
            act: snapshot.act,
            task: BurnerTask(snapshot.task)
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { inbox.refresh() }
    /// "" for the address itself.
    func editName(_ text: String) { inbox.editName(text) }
    func setInAllInboxes(_ isIn: Bool) { inbox.setInAllInboxes(isIn) }
    func save() { inbox.save() }
    /// The person confirmed it for this address.
    func delete(_ address: String) { inbox.delete(address) }
    /// What the last act came to was seen.
    func dismissTask() { inbox.dismissTask() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailInboxEditListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailInboxEditChanged() { changed() }
}
