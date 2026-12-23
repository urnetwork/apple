//
//  NewGroupController.swift
//  URnetwork
//
//  New group as plain values (DESIGN-UI B15; sdk,
//  sidecar_mail_new_group_view_controller.go).
//

import Foundation
import URnetworkSdk

struct NewGroupScreen: SidecarScreenValue {
    var version: Int64 = 0
    var shown = KitShown.loading
    /// set where the mail is on another device that this one can't read
    var elsewhere: BurnerReceiver?
    /// a group can be made from this device
    var isOffered = false
    var form: BurnerAddressForm?
    var isPrivate = false
    var people: GroupPeople?
    var canCreate = false
    /// the address of the one that was made, "" until then
    var createdAddress = ""
    /// those of its people who couldn't be added
    var failedCount = 0
}

final class NewGroupController: SidecarScreenController, GroupPeopleControlling {
    private let group: SdkSidecarNewGroupViewController

    init?(_ source: SidecarSource) {
        guard let group = source.sidecar.openNewGroupViewController(source.api) else { return nil }
        self.group = group
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = group.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { group.start() }
    func stop() { group.stop() }
    func close() { group.close() }

    func read(after held: NewGroupScreen?) -> NewGroupScreen? {
        guard let snapshot = group.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? NewGroupScreen(), snapshot) { return next }
        return group.getSnapshotSince(0).flatMap { Self.next(NewGroupScreen(), $0) }
    }

    private static func next(_ held: NewGroupScreen, _ snapshot: SdkSidecarNewGroupSnapshot) -> NewGroupScreen? {
        var next = held
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.elsewhere = snapshot.receiver.flatMap {
            $0.mode == SdkSidecarMailPlaceElsewhere ? BurnerReceiver($0) : nil
        }
        next.isOffered = snapshot.offered
        next.form = snapshot.form.map(BurnerAddressForm.init)
        next.isPrivate = snapshot.private
        next.canCreate = snapshot.canCreate
        next.createdAddress = snapshot.created?.address ?? ""
        next.failedCount = snapshot.created?.failedCount ?? 0
        if let people = snapshot.people {
            guard let nextPeople = GroupPeople.next(held.people, people, snapshot.peopleList, snapshot.peopleRows) else {
                return nil
            }
            next.people = nextPeople
        } else {
            next.people = nil
        }
        return next
    }

    // MARK: what the person does. Each returns at once

    /// Reads again, and checks the address again.
    func retry() { group.refresh() }
    func editAddress(_ text: String) { group.editAddress(text) }
    func editName(_ text: String) { group.editName(text) }
    func setPrivate(_ isPrivate: Bool) { group.setPrivate(isPrivate) }
    func create() { group.create() }
    func choose(_ personId: String, _ isChosen: Bool) { group.choosePerson(personId, chosen: isChosen) }
    func searchPeople(_ query: String) { group.searchPeople(query) }
    func loadMorePeople() { group.loadMorePeople() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarNewGroupListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func newGroupChanged() { changed() }
}
