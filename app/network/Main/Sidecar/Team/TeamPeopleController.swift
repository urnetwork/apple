//
//  TeamPeopleController.swift
//  URnetwork
//
//  The Team's people, one of them, and removing one (DESIGN-UI TM1), as the
//  sdk's controller has them (sidecar_team_people_view_controller.go).
//

import Foundation
import URnetworkSdk

struct TeamPeopleScreen: SidecarScreenValue {
    struct Person: SidecarRow {
        /// the member id
        let id: String
        let version: Int64
        /// as the person signed in with it, "" for none known
        let email: String
        let roleId: String
        /// the network's config signs the role; else it is the server's word
        let isRoleSigned: Bool
        /// signed in through the identity provider, and waits for an admin
        let isPending: Bool
        /// joined while every seat was taken, and has no access until one is
        /// free or bought
        let isWaitingForSeat: Bool
        let isMe: Bool
    }

    /// The person whose page is open.
    struct Open {
        let person: Person
        /// "" where removing them is offered
        let removeReasonId: String
    }

    struct Removal: Identifiable {
        let id: Int64
        let memberId: String
        let email: String
        /// an SdkSidecarTeamStep*
        let stateId: String
        /// what it does, as the network's config has it now
        let signaturesNeeded: Int64
        let deviceCount: Int64
        let agentCount: Int64
        let projectCount: Int64
        /// how it went, an SdkSidecarTeamSignature*
        let signatureId: String
        let doesKeyStillAdmit: Bool
        let refusal: TeamRefusal?

        /// All that Remove decides, which has to have been on the screen. Nil
        /// before it was checked, when nothing is said yet, and once it is
        /// over.
        var asked: [String]? {
            guard stateId == SdkSidecarTeamStepConfirm || stateId == SdkSidecarTeamStepSending else { return nil }
            return [
                "\(id)", memberId, email, "\(signaturesNeeded)", "\(deviceCount)", "\(agentCount)", "\(projectCount)",
            ]
        }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var people = SidecarRows<Person>()
    var hasSearch = false
    var query = ""
    /// people the server removed, whose removal this person can sign
    var owedMemberIds: [String] = []
    var open: Open?
    var removal: Removal?
}

final class TeamPeopleController: SidecarScreenController {
    private let people: SdkSidecarTeamPeopleViewController

    init?(_ source: SidecarSource) {
        guard let people = source.sidecar.openTeamPeopleViewController(source.api) else { return nil }
        self.people = people
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = people.add(TeamPeopleChanges(changed))
        return { sub?.close() }
    }

    func start() { people.start() }
    func stop() { people.stop() }
    func close() { people.close() }

    func read(after held: TeamPeopleScreen?) -> TeamPeopleScreen? {
        sidecarRead(after: held, from: TeamPeopleScreen(), since: people.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.hasSearch = snapshot.showSearch
            next.query = snapshot.query
            next.owedMemberIds = snapshot.owedMemberIds.map(sidecarStrings) ?? []
            next.open = snapshot.person.flatMap { open in
                open.row.map { .init(person: Self.person($0), removeReasonId: open.removeReasonId) }
            }
            next.removal = snapshot.removal.map {
                .init(
                    id: $0.id_,
                    memberId: $0.memberId,
                    email: $0.email,
                    stateId: $0.stateId,
                    signaturesNeeded: $0.signaturesNeeded,
                    deviceCount: $0.deviceCount,
                    agentCount: $0.agentCount,
                    projectCount: $0.projectCount,
                    signatureId: $0.signatureId,
                    doesKeyStillAdmit: $0.keyStillAdmits,
                    refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage)
                )
            }
            return next.people.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(Self.person)
            }
        }
    }

    private static func person(_ row: SdkSidecarTeamPersonRow) -> TeamPeopleScreen.Person {
        .init(
            id: row.key,
            version: row.version,
            email: row.email,
            roleId: row.roleId,
            isRoleSigned: row.roleSigned,
            isPending: row.pending,
            isWaitingForSeat: row.waitingForSeat,
            isMe: row.me
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { people.refresh() }
    func loadOlder() { people.loadOlder() }
    func loadNewer() { people.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { people.setAtNewest(isAtNewest) }
    func search(_ query: String) { people.setQuery(query) }
    func open(_ person: TeamPeopleScreen.Person) { people.openPerson(person.id) }
    func closePerson() { people.closePerson() }
    func askRemoval(memberId: String) { people.openRemoval(memberId) }
    func confirm(_ removal: TeamPeopleScreen.Removal) { people.confirmRemoval(removal.id) }
    func close(_ removal: TeamPeopleScreen.Removal) { people.cancelRemoval(removal.id) }
}

/// The controller's listener, on an sdk thread.
private final class TeamPeopleChanges: NSObject, SdkSidecarTeamPeopleViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamPeopleChanged() {
        changed()
    }
}
