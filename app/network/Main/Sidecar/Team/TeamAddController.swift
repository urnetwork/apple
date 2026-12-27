//
//  TeamAddController.swift
//  URnetwork
//
//  The ways into the Team, its auth keys and its OAuth clients (DESIGN-UI TM2,
//  TM4), as the sdk's controller has them (sidecar_team_add_view_controller.go).
//

import Foundation
import URnetworkSdk

struct TeamAddScreen: SidecarScreenValue {
    var holdsOnceGiven: Bool { form?.secret != nil }

    struct Way: Identifiable {
        /// an SdkSidecarTeamWay*
        let id: String
        /// why it can't be opened, "" where it can
        let reasonId: String
    }

    struct AuthKey: Identifiable {
        let id: String
        let isMine: Bool
        let uses: Int64
        let maxUses: Int64
        let expiresAt: Date?
        let isEphemeral: Bool
        /// what the Team calls it, "" for none, and the role of its devices
        let name: String
        let role: TeamRulesScreen.Choice?
        /// it lets devices in without a question, how many more and until when
        let isPreApproved: Bool
        let letInLeft: Int64
        let admitsUntil: Date?
        /// it ended at the server, and a copy of it still lets devices in
        let isOnlyAdmitting: Bool
        let canRevoke: Bool
    }

    struct OauthClient: Identifiable {
        let id: String
        let clientId: String
        let scopes: [String]
        let canRevoke: Bool
    }

    struct Form: Identifiable {
        let id: Int64
        let wayId: String
        /// SdkSidecarTeamStepEdit, or another SdkSidecarTeamStep*
        let stateId: String

        let email: String
        let emailErrorId: String
        let roleId: String
        let roles: [String]
        let expireDays: Int64
        /// fewest first, `expireDays` among them
        let expireDaysChoices: [Int64]
        let isSeatsFull: Bool

        let uses: Int64
        let usesErrorId: String
        let expireSeconds: Int64
        let isEphemeral: Bool
        /// the role that its devices take, nil for the person's own
        let keyRole: TeamRulesScreen.Choice?
        let keyRoles: [TeamRulesScreen.Choice]
        let keyRoleReasonId: String
        /// it lets its devices in without a question to anybody
        let isPreApproved: Bool
        let preApprovedReasonId: String
        /// shortest first, `expireSeconds` among them
        let expireSecondsChoices: [Int64]
        let keyName: String
        /// an SdkSidecarTeamRoleName*
        let keyNameErrorId: String
        let keyNameReasonId: String
        /// once done: the key works, and its name wasn't kept
        let isNameUnsaved: Bool

        let scopes: [String]
        let chosenScopes: [String]

        let canSend: Bool
        let sendReasonId: String

        /// once done, given here alone
        let secret: TeamSecret?
        let clientId: String

        let refusal: TeamRefusal?

        var isSending: Bool { stateId == SdkSidecarTeamStepSending }
        var isDone: Bool { stateId == SdkSidecarTeamStepDone }
        /// it may have been made: it is never sent again
        var isUnknown: Bool { stateId == SdkSidecarTeamStepFailed && refusal?.id == SdkSidecarTeamErrorUnknown }
    }

    /// Ending a key or a client: the question, and then what became of it.
    struct End: Identifiable {
        let id: Int64
        let isKey: Bool
        /// a key that lets devices in without a question
        let isLettingIn: Bool
        let stateId: String
        let doesKeyStillAdmit: Bool
        let refusal: TeamRefusal?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var ways: [Way] = []
    /// devices to approve, nil until that is known
    var waitingCount: Int64?
    var keysShown = KitShown.loading
    var keys: [AuthKey] = []
    var clientsShown = KitShown.loading
    var clients: [OauthClient] = []
    var form: Form?
    var end: End?

    func way(_ id: String) -> Way? {
        ways.first { $0.id == id }
    }
}

final class TeamAddController: SidecarScreenController {
    private let add: SdkSidecarTeamAddViewController

    init?(_ source: SidecarSource) {
        guard let add = source.sidecar.openTeamAddViewController(source.api) else { return nil }
        self.add = add
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = add.add(TeamAddChanges(changed))
        return { sub?.close() }
    }

    func start() { add.start() }
    func stop() { add.stop() }
    func close() { add.close() }

    func read(after held: TeamAddScreen?) -> TeamAddScreen? {
        guard let snapshot = add.getSnapshotSince(held?.version ?? 0) else { return nil }
        var next = TeamAddScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.ways = sidecarValues(snapshot.ways?.len(), { snapshot.ways?.get($0) }) {
            .init(id: $0.id_, reasonId: $0.reasonId)
        }
        next.waitingCount = snapshot.hasWaitingCount ? snapshot.waitingCount : nil
        next.keysShown = KitShown(snapshot.authKeysRead)
        next.keys = sidecarValues(snapshot.authKeys?.len(), { snapshot.authKeys?.get($0) }) {
            .init(
                id: $0.id_,
                isMine: $0.mine,
                uses: $0.uses,
                maxUses: $0.maxUses,
                expiresAt: sidecarDate(millis: $0.expireMillis),
                isEphemeral: $0.ephemeral,
                name: $0.name,
                role: $0.role.map { TeamRulesScreen.Choice($0) },
                isPreApproved: $0.preApproved,
                letInLeft: $0.letInLeft,
                admitsUntil: sidecarDate(millis: $0.admitsUntilMillis),
                isOnlyAdmitting: $0.onlyAdmits,
                canRevoke: $0.revokeReasonId.isEmpty
            )
        }
        next.clientsShown = KitShown(snapshot.oauthClientsRead)
        next.clients = sidecarValues(snapshot.oauthClients?.len(), { snapshot.oauthClients?.get($0) }) {
            .init(
                id: $0.id_,
                clientId: $0.clientId,
                scopes: $0.scopes.map(sidecarStrings) ?? [],
                canRevoke: $0.revokeReasonId.isEmpty
            )
        }
        next.form = snapshot.form.map(TeamAddScreen.Form.init)
        let keys = next.keys
        next.end = snapshot.end.map { end in
            .init(
                id: end.id_,
                isKey: end.wayId == SdkSidecarTeamWayAuthKey,
                isLettingIn: keys.contains { $0.id == end.targetId && $0.isPreApproved },
                stateId: end.stateId,
                doesKeyStillAdmit: end.keyStillAdmits,
                refusal: TeamRefusal(id: end.errorId, message: end.errorMessage)
            )
        }
        return next
    }

    // MARK: what the person does. Each returns at once

    func refresh() { add.refresh() }

    func openForm(_ wayId: String) { add.openForm(wayId) }
    func set(_ form: TeamAddScreen.Form, email: String) { add.setEmail(form.id, email: email) }
    func leaveEmail(_ form: TeamAddScreen.Form) { add.leaveEmail(form.id) }
    func set(_ form: TeamAddScreen.Form, roleId: String) { add.setRole(form.id, roleId: roleId) }
    func set(_ form: TeamAddScreen.Form, expireDays: Int64) { add.setExpireDays(form.id, days: expireDays) }
    func set(_ form: TeamAddScreen.Form, uses: Int64) { add.setUses(form.id, uses: uses) }
    func set(_ form: TeamAddScreen.Form, expireSeconds: Int64) { add.setExpireSeconds(form.id, seconds: expireSeconds) }
    func set(_ form: TeamAddScreen.Form, isEphemeral: Bool) { add.setEphemeral(form.id, ephemeral: isEphemeral) }
    func set(_ form: TeamAddScreen.Form, keyName: String) { add.setKeyName(form.id, name: keyName) }
    /// nil for the person's own
    func set(_ form: TeamAddScreen.Form, keyRole: TeamRulesScreen.Choice?) {
        add.setKeyRole(form.id, key: keyRole?.id ?? "")
    }
    func set(_ form: TeamAddScreen.Form, isPreApproved: Bool) {
        add.setPreApproved(form.id, preApproved: isPreApproved)
    }
    func set(_ form: TeamAddScreen.Form, scope: String, isChosen: Bool) {
        add.setScope(form.id, scope: scope, chosen: isChosen)
    }
    func send(_ form: TeamAddScreen.Form) { add.send(form.id) }
    func close(_ form: TeamAddScreen.Form) { add.closeForm(form.id) }

    func askEnd(_ key: TeamAddScreen.AuthKey) { add.openEnd(SdkSidecarTeamWayAuthKey, targetId: key.id) }
    func askEnd(_ client: TeamAddScreen.OauthClient) { add.openEnd(SdkSidecarTeamWayOauthClient, targetId: client.id) }
    func confirm(_ end: TeamAddScreen.End) { add.confirmEnd(end.id) }
    func close(_ end: TeamAddScreen.End) { add.cancelEnd(end.id) }
}

private extension TeamAddScreen.Form {
    init(_ form: SdkSidecarTeamAddForm) {
        id = form.id_
        wayId = form.wayId
        stateId = form.stateId
        email = form.email
        emailErrorId = form.emailErrorId
        roleId = form.roleId
        roles = form.roles.map(sidecarStrings) ?? []
        expireDays = form.expireDays
        expireDaysChoices = sidecarNumbers(form.expireDaysChoices)
        isSeatsFull = form.seatsFull
        uses = form.uses
        usesErrorId = form.usesErrorId
        expireSeconds = form.expireSeconds
        isEphemeral = form.ephemeral
        keyRole = form.keyRole.map { TeamRulesScreen.Choice($0) }
        keyRoles = TeamRulesScreen.Choice.list(form.keyRoles)
        keyRoleReasonId = form.keyRoleReasonId
        isPreApproved = form.preApproved
        preApprovedReasonId = form.preApprovedReasonId
        expireSecondsChoices = sidecarNumbers(form.expireSecondsChoices)
        keyName = form.keyName
        keyNameErrorId = form.keyNameErrorId
        keyNameReasonId = form.keyNameReasonId
        isNameUnsaved = form.nameUnsaved
        scopes = form.scopes.map(sidecarStrings) ?? []
        chosenScopes = form.chosenScopes.map(sidecarStrings) ?? []
        canSend = form.canSend
        sendReasonId = form.sendReasonId
        secret = TeamSecret(form.secret)
        clientId = form.clientId
        refusal = TeamRefusal(id: form.errorId, message: form.errorMessage, presenceId: form.presenceId)
    }
}

/// The controller's listener, on an sdk thread.
private final class TeamAddChanges: NSObject, SdkSidecarTeamAddViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamAddChanged() {
        changed()
    }
}
