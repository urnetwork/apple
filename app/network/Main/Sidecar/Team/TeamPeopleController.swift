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
        /// an admin or the identity provider ended their access, and they are
        /// still in the Team
        var isSuspended = false
        /// the identity provider removed them, and the removal waits for admins
        var doesRemovalWait = false
    }

    /// The person whose page is open.
    struct Open {
        let person: Person
        /// "" where removing them is offered
        let removeReasonId: String
        /// "" where another role is
        let roleReasonId: String
        /// their access was ended, and this person may give it back
        var canRestore = false
    }

    /// What may be lost for good by a removal or another role.
    struct LostKeys: Equatable {
        var losses: [InboxKeysLoss] = []
        /// it waits for a yes of its own to them
        var asks = false
        /// the person gave it
        var isAccepted = false
    }

    /// Another built-in role for a person, from choosing it to what became of
    /// it.
    struct RoleChange: Identifiable {
        let id: Int64
        let memberId: String
        let email: String
        /// their devices' names: an address alone could be somebody else's
        let devices: [String]
        /// SdkSidecarTeamAddressUnconfirmed where the server names somebody else
        /// for the address, or nobody, else ""
        let addressId: String
        /// an SdkSidecarTeamStep*
        let stateId: String
        /// SdkSidecarTeamRole*, without the one they have
        let choices: [String]
        let fromRoleId: String
        /// "" until one was chosen
        let toRoleId: String
        /// how many admins, this one among them
        let signaturesNeeded: Int64
        /// with this person's own signature counted, no Owner has signed yet, and
        /// one has to
        let needsOwner: Bool
        /// how many every later change of the admins takes, nil where that
        /// stays
        let needed: (before: Int64, after: Int64)?
        let replacesWaiting: Bool
        let endsInvites: Bool
        /// the group at the provider that the role follows, "" for none: whoever
        /// left it loses the role again
        var followsGroup = ""
        var keys = LostKeys()
        /// once it waits for other admins
        let endsAt: Date?
        /// how it went, an SdkSidecarTeamSignature*
        let signatureId: String
        let errorId: String
        let presenceId: String
        /// the page says what the change does, nobody whose address isn't
        /// confirmed gets more by it, and what it loses has its own yes
        let canConfirm: Bool

        /// All that Change role decides, which has to have been on the screen.
        /// The yes to what is lost is no part of it, or the sheet would have to
        /// be read again for it. Nil before it was worked out, and once it is over.
        var asked: [String]? {
            guard stateId == SdkSidecarTeamStepConfirm || stateId == SdkSidecarTeamStepSending else { return nil }
            return [
                "\(id)", memberId, email, fromRoleId, toRoleId, "\(signaturesNeeded)", "\(needsOwner)",
                "\(needed?.before ?? 0)", "\(needed?.after ?? 0)", "\(replacesWaiting)", "\(endsInvites)",
                addressId, followsGroup,
            ] + devices + InboxKeysWords.lines(keys.losses)
        }
    }

    struct Removal: Identifiable {
        let id: Int64
        let memberId: String
        let email: String
        /// an SdkSidecarTeamStep*
        let stateId: String
        /// what it does, as the network's config has it now
        let signaturesNeeded: Int64
        /// with this person's own signature counted, no Owner has signed yet, and
        /// one has to
        let needsOwner: Bool
        let deviceCount: Int64
        let agentCount: Int64
        let projectCount: Int64
        var keys = LostKeys()
        /// the plan is there, and what it loses for good has its own yes
        var canConfirm = false
        /// how it went, an SdkSidecarTeamSignature*
        let signatureId: String
        let doesKeyStillAdmit: Bool
        let refusal: TeamRefusal?
        /// it waits, and their access can be ended now without it
        var canSuspend = false
        /// whose removals the admins sign first
        var unsignedMemberIds: [String] = []

        /// All that Remove decides, which has to have been on the screen, without
        /// the yes to what is lost. Nil before it was checked, when nothing is
        /// said yet, and once it is over.
        var asked: [String]? {
            guard stateId == SdkSidecarTeamStepConfirm || stateId == SdkSidecarTeamStepSending else { return nil }
            return [
                "\(id)", memberId, email, "\(signaturesNeeded)", "\(needsOwner)", "\(deviceCount)", "\(agentCount)",
                "\(projectCount)",
            ] + InboxKeysWords.lines(keys.losses)
        }
    }

    /// The end of a person's access, or its return, while it is sent and after.
    struct Suspension {
        let memberId: String
        /// their access ends, else it comes back
        let suspends: Bool
        /// an SdkSidecarTeamStep*: sending, done or failed
        let stateId: String
        let refusal: TeamRefusal?

        var isSending: Bool { stateId == SdkSidecarTeamStepSending }
    }

    /// What one sheet asks and answers: removing a person, or ending their
    /// access where the removal waits.
    enum Ending: Identifiable {
        case removal(Removal)
        case suspension(Suspension)

        var id: String {
            switch self {
            case .removal(let removal): return "removal \(removal.id)"
            case .suspension(let suspension): return "suspension \(suspension.memberId)"
            }
        }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var people = SidecarRows<Person>()
    var hasSearch = false
    var query = ""
    /// the Team has one Owner alone, and this person can change that
    var hasOneOwner = false
    /// people the server removed, whose removal this person can sign
    var owedMemberIds: [String] = []
    /// an SdkSidecarTeamAdmins*, "" for a Team that can lose an admin
    var adminsStandingId = ""
    var open: Open?
    var removal: Removal?
    var roleChange: RoleChange?
    var suspension: Suspension?

    /// Giving access back has no sheet: the person's page says how it went.
    var ending: Ending? {
        if let removal { return .removal(removal) }
        guard let suspension, suspension.suspends else { return nil }
        return .suspension(suspension)
    }

    func restoring(_ memberId: String) -> Suspension? {
        suspension.flatMap { !$0.suspends && $0.memberId == memberId ? $0 : nil }
    }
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
            next.hasOneOwner = snapshot.oneOwner
            next.owedMemberIds = snapshot.owedMemberIds.map(sidecarStrings) ?? []
            next.adminsStandingId = snapshot.adminsStandingId
            next.open = snapshot.person.flatMap { open in
                open.row.map {
                    .init(
                        person: Self.person($0), removeReasonId: open.removeReasonId, roleReasonId: open.roleReasonId,
                        canRestore: open.canRestore
                    )
                }
            }
            next.removal = snapshot.removal.map {
                .init(
                    id: $0.id_,
                    memberId: $0.memberId,
                    email: $0.email,
                    stateId: $0.stateId,
                    signaturesNeeded: $0.signaturesNeeded,
                    needsOwner: $0.needsOwner,
                    deviceCount: $0.deviceCount,
                    agentCount: $0.agentCount,
                    projectCount: $0.projectCount,
                    keys: .init(
                        losses: InboxKeysLoss.all($0.inboxKeys), asks: $0.asksLoseKeys, isAccepted: $0.losesKeys
                    ),
                    canConfirm: $0.canConfirm,
                    signatureId: $0.signatureId,
                    doesKeyStillAdmit: $0.keyStillAdmits,
                    refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage),
                    canSuspend: $0.canSuspend,
                    unsignedMemberIds: $0.unsignedMemberIds.map(sidecarStrings) ?? []
                )
            }
            next.suspension = snapshot.suspension.map {
                .init(
                    memberId: $0.memberId,
                    suspends: $0.suspends,
                    stateId: $0.stateId,
                    refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage)
                )
            }
            next.roleChange = snapshot.roleChange.map(Self.roleChange)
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
            isMe: row.me,
            isSuspended: row.suspended,
            doesRemovalWait: row.removalWaits
        )
    }

    private static func roleChange(_ change: SdkSidecarTeamRoleChange) -> TeamPeopleScreen.RoleChange {
        .init(
            id: change.id_,
            memberId: change.memberId,
            email: change.email, devices: TeamRulesController.names(change.devices),
            addressId: change.addressId,
            stateId: change.stateId,
            choices: change.choices.map(sidecarStrings) ?? [],
            fromRoleId: change.fromRoleId,
            toRoleId: change.toRoleId,
            signaturesNeeded: change.signaturesNeeded,
            needsOwner: change.needsOwner,
            needed: change.neededAfter == 0 ? nil : (change.neededBefore, change.neededAfter),
            replacesWaiting: change.replacesWaiting,
            endsInvites: change.endsInvites,
            followsGroup: change.followsGroup,
            keys: .init(
                losses: InboxKeysLoss.all(change.inboxKeys), asks: change.asksLoseKeys, isAccepted: change.losesKeys
            ),
            endsAt: sidecarDate(millis: change.endsMillis),
            signatureId: change.signatureId,
            errorId: change.errorId,
            presenceId: change.presenceId,
            canConfirm: change.canConfirm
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
    /// The person's yes, or its end, to what the removal loses for good.
    func setLosesKeys(_ loses: Bool, by removal: TeamPeopleScreen.Removal) {
        people.setRemovalLosesKeys(removal.id, loses: loses)
    }
    func confirm(_ removal: TeamPeopleScreen.Removal) { people.confirmRemoval(removal.id) }
    func close(_ removal: TeamPeopleScreen.Removal) { people.cancelRemoval(removal.id) }
    /// Ends the access of the person whose removal waits, which closes it.
    func suspend(_ removal: TeamPeopleScreen.Removal) { people.suspendPerson(removal.memberId) }
    func restore(memberId: String) { people.restorePerson(memberId) }
    func close(_ ending: TeamPeopleScreen.Ending) {
        switch ending {
        case .removal(let removal): close(removal)
        case .suspension: people.closeSuspension()
        }
    }
    func askRole(memberId: String) { people.openRoleChange(memberId) }
    /// Works out what it does, and signs nothing.
    func choose(roleId: String, for change: TeamPeopleScreen.RoleChange) {
        people.chooseRole(change.id, roleId: roleId)
    }
    /// As for a removal.
    func setLosesKeys(_ loses: Bool, by change: TeamPeopleScreen.RoleChange) {
        people.setRoleChangeLosesKeys(change.id, loses: loses)
    }
    func confirm(_ change: TeamPeopleScreen.RoleChange) { people.confirmRoleChange(change.id) }
    func close(_ change: TeamPeopleScreen.RoleChange) { people.cancelRoleChange(change.id) }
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
