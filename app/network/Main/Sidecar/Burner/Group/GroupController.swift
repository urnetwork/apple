//
//  GroupController.swift
//  URnetwork
//
//  A group as plain values, with Add people while it is open (DESIGN-UI B16,
//  B17; sdk, sidecar_mail_group_view_controller.go).
//

import Foundation
import URnetworkSdk

/// A person of the network, in a group or to choose for one.
struct GroupPerson: SidecarRow {
    /// the member id
    let id: String
    let version: Int64
    let name: String
    let address: String
    /// a role word of the network, "" for none known
    let role: String
    let isMe: Bool
    let canRemove: Bool
    let isChosen: Bool
    /// what became of adding them, where they were not
    let task: BurnerTask

    init(_ person: SdkSidecarMailPerson) {
        id = person.key
        version = person.version
        name = person.name
        address = person.address
        role = person.role
        isMe = person.me
        canRemove = person.canRemove
        isChosen = person.chosen
        task = BurnerTask(person.task)
    }
}

/// Those who can be chosen for a group, or why there is nobody but the person.
struct GroupPeople {
    /// an SdkSidecarMailPeople* value
    var scope = ""
    var shown = KitShown.loading
    var canInvite = false
    var count = 0
    var chosenCount = 0
    var canSearch = false
    var rows = SidecarRows<GroupPerson>()

    /// `held` with what is new, nil where the rows don't fit it.
    static func next(
        _ held: GroupPeople?,
        _ people: SdkSidecarMailPeople,
        _ window: SdkSidecarListWindow?,
        _ rows: SdkSidecarMailPersonList?
    ) -> GroupPeople? {
        var next = held ?? GroupPeople()
        next.scope = people.scope
        next.shown = KitShown(people.read)
        next.canInvite = people.canInvite
        next.count = people.count
        next.chosenCount = people.chosenCount
        next.canSearch = people.canSearch
        return next.rows.apply(window, row: { rows?.get($0).map(GroupPerson.init) }) ? next : nil
    }
}

struct GroupScreen: SidecarScreenValue {
    var version: Int64 = 0
    var shown = KitShown.loading
    var address = ""
    var name = ""
    /// which group it is, for what the person confirms of it
    var repoId = ""
    /// the person's to change, and whether that works now
    var manages = false
    var canManage = false
    var isDeleted = false
    /// an SdkSidecarMailGroupAct* value, and the person it was of
    var act = ""
    var actPersonId = ""
    var task = BurnerTask()
    var persons = SidecarRows<GroupPerson>()
    var personCount = 0
    var canSearchPersons = false
    /// nil while Add people is closed
    var people: GroupPeople?
    var canAdd = false
    var mail = SidecarRows<MailRow>()
    var mailShown = KitShown.loading
    var mailUnread: BurnerCount?
}

final class GroupController: SidecarScreenController, GroupPeopleControlling {
    private let group: SdkSidecarMailGroupViewController

    init?(_ source: SidecarSource, address: String) {
        guard let group = source.sidecar.openMailGroupViewController(source.api) else { return nil }
        self.group = group
        group.showGroup(address)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = group.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { group.start() }
    func stop() { group.stop() }
    func close() { group.close() }

    func read(after held: GroupScreen?) -> GroupScreen? {
        guard let snapshot = group.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? GroupScreen(), snapshot) { return next }
        return group.getSnapshotSince(0).flatMap { Self.next(GroupScreen(), $0) }
    }

    private static func next(_ held: GroupScreen, _ snapshot: SdkSidecarMailGroupSnapshot) -> GroupScreen? {
        var next = held
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.address = snapshot.address
        next.name = snapshot.name
        next.repoId = snapshot.repoId
        next.manages = snapshot.manages
        next.canManage = snapshot.canManage
        next.isDeleted = snapshot.deleted
        next.act = snapshot.act
        next.actPersonId = snapshot.actMemberId
        next.task = BurnerTask(snapshot.task)
        next.personCount = snapshot.personCount
        next.canSearchPersons = snapshot.canSearchPersons
        next.canAdd = snapshot.canAdd
        next.mailShown = KitShown(snapshot.mailRead)
        next.mailUnread = snapshot.mailUnread.map(BurnerCount.init)
        if let people = snapshot.people {
            guard let nextPeople = GroupPeople.next(held.people, people, snapshot.peopleList, snapshot.peopleRows) else {
                return nil
            }
            next.people = nextPeople
        } else {
            next.people = nil
        }
        let fits = next.persons.apply(snapshot.personList) { snapshot.persons?.get($0).map(GroupPerson.init) }
            && next.mail.apply(snapshot.mailList) { snapshot.mail?.get($0).map(MailRow.init) }
        return fits ? next : nil
    }

    // MARK: what the person does. Each returns at once

    func retry() { group.refresh() }
    func searchPersons(_ query: String) { group.searchPersons(query) }
    func loadMorePersons() { group.loadMorePersons() }
    /// `repoId` names the group the person was asked about.
    func remove(_ personId: String, from repoId: String) { group.removePerson(personId, repoId: repoId) }
    func delete(_ repoId: String) { group.delete(repoId) }

    func openAdd() { group.openAddPeople() }
    func closeAdd() { group.closeAddPeople() }
    func add() { group.addChosen() }
    func choose(_ personId: String, _ isChosen: Bool) { group.choosePerson(personId, chosen: isChosen) }
    func searchPeople(_ query: String) { group.searchPeople(query) }
    func loadMorePeople() { group.loadMorePeople() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailGroupListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailGroupChanged() { changed() }
}
