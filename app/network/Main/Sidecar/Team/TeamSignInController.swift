//
//  TeamSignInController.swift
//  URnetwork
//
//  The Team's identity provider and its directory sync (DESIGN-UI TM8), as the
//  sdk's controller has them (sidecar_team_sign_in_view_controller.go).
//

import Foundation
import URnetworkSdk

struct TeamSignInScreen: SidecarScreenValue {
    /// the new token, or the client's secret that was typed
    var holdsOnceGiven: Bool { sync?.secret != nil || form?.hasSecret == true || change?.hasSecret == true }

    struct Form: Identifiable {
        let id: Int64
        let stateId: String
        let issuer: String
        let issuerErrorId: String
        let clientId: String
        /// an SdkSidecarTeamAuth*, and the ones there are
        let authId: String
        let auths: [String]
        let needsSecret: Bool
        /// the way needs the Team's key, which stands under it
        let needsKey: Bool
        /// the controller holds the secret that was typed
        let hasSecret: Bool
        let canSend: Bool
        let sendReasonId: String
        let refusal: TeamRefusal?

        var isSending: Bool { stateId == SdkSidecarTeamStepSending }
        /// it is connected, or it may be: it is never sent again
        var isOver: Bool {
            stateId == SdkSidecarTeamStepDone
                || stateId == SdkSidecarTeamStepFailed && refusal?.id == SdkSidecarTeamErrorUnknown
        }
    }

    /// A new token for the sync, or turning it off.
    struct SyncChange: Identifiable {
        let id: Int64
        let isNewToken: Bool
        let stateId: String
        /// the token that is used now stops working
        let endsToken: Bool
        /// once done, given here alone
        let secret: TeamSecret?
        let url: String
        let refusal: TeamRefusal?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var providers: [TeamProvider] = []
    /// nil where it isn't known, which is never told as no
    var isRequired: Bool?
    /// For how many days a sign-in through the provider gives access, nil where
    /// the page doesn't say it: it isn't known, or the directory sync ends an
    /// access at once.
    var accessDays: Int64?
    /// Whose access ended with a provider that the Team removed since. An empty
    /// one is no word on whether everybody is back.
    var late: [TeamLatePerson] = []
    var hasMoreLate = false
    /// why this person can't let anybody in, "" where they can
    var lateReasonId = ""
    /// nil where it isn't known
    var isSyncOn: Bool?
    /// why the page of groups and roles can't be opened, "" where it can, and
    /// how many people wait there to get their role
    var groupsReasonId = ""
    var groupsWaitingCount: Int64 = 0
    var syncUrl = ""
    var keys = TeamSignInKeys()
    /// why nothing here can be changed, "" where it can
    var changeReasonId = ""
    var form: Form?
    var sync: SyncChange?
    var change: TeamProviderChange?
}

final class TeamSignInController: SidecarScreenController {
    private let signIn: SdkSidecarTeamSignInViewController

    init?(_ source: SidecarSource) {
        guard let signIn = source.sidecar.openTeamSign(inViewController: source.api) else { return nil }
        self.signIn = signIn
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = signIn.add(TeamSignInChanges(changed))
        return { sub?.close() }
    }

    func start() { signIn.start() }
    func stop() { signIn.stop() }
    func close() { signIn.close() }

    func read(after held: TeamSignInScreen?) -> TeamSignInScreen? {
        guard let snapshot = signIn.getSnapshotSince(held?.version ?? 0) else { return nil }
        var next = TeamSignInScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.providers = TeamProvider.all(snapshot.providers)
        next.isRequired = snapshot.requiredKnown ? snapshot.required : nil
        next.accessDays = snapshot.tellsDays ? snapshot.accessDays : nil
        next.late = TeamLatePerson.all(snapshot.late)
        next.hasMoreLate = snapshot.hasMoreLate
        next.lateReasonId = snapshot.lateReasonId
        next.isSyncOn = snapshot.syncKnown ? snapshot.syncOn : nil
        next.groupsReasonId = snapshot.groupsReasonId
        next.groupsWaitingCount = snapshot.groupsWaitingCount
        next.syncUrl = snapshot.syncUrl
        next.keys = TeamSignInKeys(snapshot.keys)
        next.changeReasonId = snapshot.changeReasonId
        next.form = snapshot.form.map {
            .init(
                id: $0.id_,
                stateId: $0.stateId,
                issuer: $0.issuer,
                issuerErrorId: $0.issuerErrorId,
                clientId: $0.clientId,
                authId: $0.authId,
                auths: $0.auths.map(sidecarStrings) ?? [],
                needsSecret: $0.needsSecret,
                needsKey: $0.needsKey,
                hasSecret: $0.hasSecret,
                canSend: $0.canSend,
                sendReasonId: $0.sendReasonId,
                refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage)
            )
        }
        next.sync = snapshot.sync.map {
            .init(
                id: $0.id_,
                isNewToken: $0.actId == SdkSidecarTeamSyncNewToken,
                stateId: $0.stateId,
                endsToken: $0.endsToken,
                secret: TeamSecret($0.secret),
                url: $0.url,
                refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage)
            )
        }
        next.change = snapshot.change.map { TeamProviderChange($0) }
        return next
    }

    // MARK: what the person does. Each returns at once

    func refresh() { signIn.refresh() }

    func openConnect() { signIn.openConnect() }
    func set(_ form: TeamSignInScreen.Form, issuer: String) { signIn.setIssuer(form.id, issuer: issuer) }
    func leaveIssuer(_ form: TeamSignInScreen.Form) { signIn.leaveIssuer(form.id) }
    func set(_ form: TeamSignInScreen.Form, clientId: String) { signIn.setClientId(form.id, clientId: clientId) }
    func set(_ form: TeamSignInScreen.Form, authId: String) { signIn.setAuth(form.id, authId: authId) }
    func set(_ form: TeamSignInScreen.Form, clientSecret: String) {
        signIn.setClientSecret(form.id, clientSecret: clientSecret)
    }
    func connect(_ form: TeamSignInScreen.Form) { signIn.connect(form.id) }
    func close(_ form: TeamSignInScreen.Form) { signIn.closeConnect(form.id) }

    func askNewToken() { signIn.openNewToken() }
    func askTurnOff() { signIn.openTurnOff() }
    func confirm(_ sync: TeamSignInScreen.SyncChange) { signIn.confirmSync(sync.id) }
    func close(_ sync: TeamSignInScreen.SyncChange) { signIn.closeSync(sync.id) }

    func askRenew(_ provider: TeamProvider) { signIn.openRenew(provider.id) }
    func askRemove(_ provider: TeamProvider) { signIn.openRemove(provider.id) }
    /// At once: nothing signs in with another key.
    func makeKey() { signIn.makeKey() }
    func askNewKey() { signIn.openNewKey() }
    func askUse(_ key: TeamSignInKeys.Key) { signIn.openUseKey(key.id) }
    func askRequire(_ isRequired: Bool) { signIn.openRequire(isRequired) }
    func choose(_ person: TeamLatePerson, isChosen: Bool) { signIn.chooseLate(person.id, chosen: isChosen) }
    func askLetInChosen() { signIn.openReadmitChosen() }
    func askLetInAll() { signIn.openReadmitAll() }
    func set(_ change: TeamProviderChange, clientSecret: String) {
        signIn.setNewSecret(change.id, clientSecret: clientSecret)
    }
    func confirm(_ change: TeamProviderChange) { signIn.confirmChange(change.id) }
    func close(_ change: TeamProviderChange) { signIn.closeChange(change.id) }
}

/// The controller's listener, on an sdk thread.
private final class TeamSignInChanges: NSObject, SdkSidecarTeamSignInViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamSignInChanged() {
        changed()
    }
}
