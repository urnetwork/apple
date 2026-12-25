//
//  TeamGroupController.swift
//  URnetwork
//
//  Who is in a group of the Team's policy (DESIGN-UI TM6), as the sdk's
//  controller has it. Adding and removing go into the draft that the access
//  rules have too, and are saved with it.
//

import Foundation
import URnetworkSdk

struct TeamGroupScreen: SidecarScreenValue {
    struct Person: SidecarRow {
        let id: String
        let version: Int64
        let email: String
        let isMe: Bool
        /// they left the Team, and the policy still names them
        let isGone: Bool
        /// SdkSidecarTeamRulesMarkAdded or SdkSidecarTeamRulesMarkRemoved, ""
        /// for one who is in it now
        let markId: String
        /// SdkSidecarTeamAddressUnconfirmed where the server names somebody else
        /// for the address, or nobody, else ""
        let addressId: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// "" once the policy has the group no more
    var name = ""
    /// why nobody can be added or removed here, "" where they can
    var editReasonId = ""
    var draft = TeamRulesDraft()
    var query = ""
    var people = SidecarRows<Person>()
    var choiceQuery = ""
    /// people of the Team who aren't in it
    var choices: [TeamRulePart] = []
    var hasMoreChoices = false
    var problem: TeamRuleProblem?
    var change: TeamRulesScreen.Change?
}

final class TeamGroupController: SidecarScreenController, TeamRulesDrafting {
    private let group: SdkSidecarTeamGroupViewController
    // the change that was read last, for the page's Back
    private let lock = NSLock()
    private var changeId: Int64?

    init?(_ source: SidecarSource, roleKey: String) {
        guard let group = source.sidecar.openTeamGroupViewController(source.api, roleKey: roleKey) else { return nil }
        self.group = group
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = group.add(TeamGroupChanges(changed))
        return { sub?.close() }
    }

    func start() { group.start() }
    func stop() { group.stop() }
    func close() { group.close() }

    func read(after held: TeamGroupScreen?) -> TeamGroupScreen? {
        let screen = sidecarRead(
            after: held, from: TeamGroupScreen(), since: group.getSnapshotSince
        ) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.name = snapshot.role?.name ?? ""
            next.editReasonId = snapshot.editReasonId
            next.draft = TeamRulesDraft(snapshot.draft)
            next.query = snapshot.query
            next.choiceQuery = snapshot.choiceQuery
            next.choices = TeamRulePart.all(snapshot.choices)
            next.hasMoreChoices = snapshot.moreChoices
            next.problem = snapshot.problem.map(TeamRuleProblem.init)
            next.change = snapshot.change.map(TeamRulesController.change)
            return next.people.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map {
                    .init(
                        id: $0.key, version: $0.version, email: $0.email, isMe: $0.me, isGone: $0.gone,
                        markId: $0.markId, addressId: $0.addressId
                    )
                }
            }
        }
        lock.withLock { changeId = screen?.change?.id }
        return screen
    }

    // MARK: what the person does. Each returns at once

    func refresh() { group.refresh() }
    func loadOlder() { group.loadOlder() }
    func search(_ query: String) { group.setQuery(query) }
    /// What can be chosen, by what was typed.
    func offer(_ query: String) { group.setChoices(query) }
    func add(email: String) { group.addPerson(email) }
    func remove(_ person: TeamGroupScreen.Person) { group.removePerson(person.id) }
    func undo(_ person: TeamGroupScreen.Person) { group.undoPerson(person.id) }

    func discardDraft() { group.discardDraft() }
    func review() { group.review() }
    func confirm(_ change: TeamRulesScreen.Change) { group.confirmChange(change.id) }
    func close(_ change: TeamRulesScreen.Change) { group.closeChange(change.id) }
    func understand(_ change: TeamRulesScreen.Change, isUnderstood: Bool) {
        group.setChangeUnderstood(change.id, understood: isUnderstood)
    }
    func removeTest(_ id: String, from change: TeamRulesScreen.Change) { group.removeCheck(change.id, key: id) }
    func dropDeparted(from change: TeamRulesScreen.Change) { group.dropDeparted(change.id) }

    /// Back from the review.
    func closeOpen() {
        if let changeId = lock.withLock({ changeId }) {
            group.closeChange(changeId)
        }
    }
}

/// The controller's listener, on an sdk thread.
private final class TeamGroupChanges: NSObject, SdkSidecarTeamGroupViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamGroupChanged() {
        changed()
    }
}
