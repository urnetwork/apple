//
//  BridgeSignInController.swift
//  URnetwork
//
//  Who gets in at a public name (DESIGN-UI BR5), as the sdk's controller has
//  it (sidecar_bridge_sign_in_view_controller.go). What the person edits
//  collects there until one save.
//

import Foundation
import URnetworkSdk

struct BridgeSignInScreen: SidecarScreenValue {
    struct Route: Identifiable {
        /// the path
        let id: String
        /// an SdkSidecarBridgeRoute*
        let modeId: String
        /// every name has it
        let isFixed: Bool
    }

    struct Save: Identifiable {
        struct Part: Identifiable {
            /// an SdkSidecarBridgePart*
            let id: String
            let stateId: String
        }

        let id: Int64
        /// an SdkSidecarBridgeStep* or an SdkSidecarBridgeSave*
        let stateId: String
        /// it ends what visitors agreed to pay
        let endsCharges: Bool
        /// names the change to approve, "" for none
        let approvalId: String
        /// each part that was edited, in the order they are written
        let parts: [Part]

        var isWorking: Bool { stateId == SdkSidecarBridgeStepWorking }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var host = ""
    /// the paths and invites may be changed here
    var canEditRules = false
    /// why they may not, an SdkSidecarBridgeRules*, "" where they may
    var rulesReasonId = ""
    /// why the rest may not, an SdkSidecarBridgeFixed*, "" where it may
    var fixedId = ""
    var isSignInOn = false
    /// an SdkSidecarBridgeAudience*
    var audienceId = ""
    /// an SdkSidecarBridgePay*
    var visitorsPayId = ""
    var routes: [Route] = []
    var invites: [String] = []
    var routeErrorId = ""
    var inviteErrorId = ""
    var isEdited = false
    var canSave = false
    /// what visitors agreed to pay is off here and still ends at the server.
    /// The sdk goes on ending it by itself, and a save ends it too
    var isEndingCharges = false
    /// an edit was dropped, since it was changed elsewhere
    var isEditDropped = false
    var save: Save?

    /// There is something to save.
    var hasSave: Bool { isEdited || isEndingCharges }
}

final class BridgeSignInController: SidecarScreenController {
    private let signIn: SdkSidecarBridgeSignInViewController

    init?(_ source: SidecarSource, host: String, port: Int64) {
        guard let signIn = source.sidecar.openBridgeSign(inViewController: source.api, host: host, port: port) else {
            return nil
        }
        self.signIn = signIn
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = signIn.add(BridgeSignInChanges(changed))
        return { sub?.close() }
    }

    func start() { signIn.start() }
    func stop() { signIn.stop() }
    func close() { signIn.close() }

    func read(after held: BridgeSignInScreen?) -> BridgeSignInScreen? {
        guard let snapshot = signIn.getSnapshot() else { return nil }
        var next = BridgeSignInScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.host = snapshot.host
        next.canEditRules = snapshot.canEditRules
        next.rulesReasonId = snapshot.rulesReasonId
        next.fixedId = snapshot.fixedId
        next.isSignInOn = snapshot.signInOn
        next.audienceId = snapshot.audienceId
        next.visitorsPayId = snapshot.visitorsPayId
        next.routes = sidecarValues(snapshot.routes?.len(), { snapshot.routes?.get($0) }) {
            .init(id: $0.prefix, modeId: $0.modeId, isFixed: $0.fixed)
        }
        next.invites = sidecarValues(snapshot.invites?.len(), { snapshot.invites?.get($0) }) { $0.email }
        next.routeErrorId = snapshot.routeErrorId
        next.inviteErrorId = snapshot.inviteErrorId
        next.isEdited = snapshot.edited
        next.canSave = snapshot.canSave
        next.isEndingCharges = snapshot.chargesPending
        next.isEditDropped = snapshot.editDropped
        next.save = snapshot.save.map { save in
            .init(
                id: save.id_,
                stateId: save.stateId,
                endsCharges: save.endsCharges,
                approvalId: save.approvalId,
                parts: sidecarValues(save.parts?.len(), { save.parts?.get($0) }) {
                    .init(id: $0.id_, stateId: $0.stateId)
                }
            )
        }
        return next
    }

    // MARK: what the person does. Each returns at once

    func refresh() { signIn.refresh() }

    func set(isSignInOn: Bool) { signIn.setSignInOn(isSignInOn) }
    func set(audienceId: String) { signIn.setAudience(audienceId) }
    func set(visitorsPayId: String) { signIn.setVisitorsPay(visitorsPayId) }
    func addRoute(_ prefix: String) { signIn.addRoute(prefix) }
    func set(_ route: BridgeSignInScreen.Route, modeId: String) { signIn.setRouteMode(route.id, modeId: modeId) }
    func remove(_ route: BridgeSignInScreen.Route) { signIn.removeRoute(route.id) }
    func addInvites(_ text: String) { signIn.addInvites(text) }
    func removeInvite(_ email: String) { signIn.removeInvite(email) }

    func revert() { signIn.revertEdits() }
    func askSave() { signIn.openSave() }
    func confirm(_ save: BridgeSignInScreen.Save) { signIn.confirmSave(save.id) }
    func close(_ save: BridgeSignInScreen.Save) { signIn.closeSave(save.id) }
}

/// The controller's listener, on an sdk thread.
private final class BridgeSignInChanges: NSObject, SdkSidecarBridgeSignInViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func bridgeSignInChanged() {
        changed()
    }
}
