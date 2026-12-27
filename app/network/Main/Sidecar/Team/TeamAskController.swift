//
//  TeamAskController.swift
//  URnetwork
//
//  A person's first device in a Team they joined: it asks to be let in with the
//  invitation they were sent (DESIGN-UI TM2), as the sdk's controller has it
//  (sidecar_team_ask_view_controller.go). It never gives the invitation back.
//

import Foundation
import URnetworkSdk

struct TeamAskScreen: SidecarScreenValue {
    var version: Int64 = 0
    /// of where this device stands
    var shown = KitShown.loading
    /// SdkSidecarTeamAskNone, SdkSidecarTeamAskWaits or SdkSidecarTeamAskIn, ""
    /// until it was read
    var deviceId = ""
    /// this device's own, none until it is known
    var safetyNumber: [String] = []
    var inviteErrorId = ""
    var canAsk = false
    /// an SdkSidecarTeamStep*, of asking
    var stateId = ""
    var refusal: TeamRefusal?
    /// the key it was given lets no devices in any more
    var isKeyRefused = false

    var isAsking: Bool { stateId == SdkSidecarTeamStepSending }
    /// The invitation was used, and the sdk needs it no more.
    var isAsked: Bool { stateId == SdkSidecarTeamStepDone }
    /// It asked, also where the read after it isn't here yet.
    var isWaiting: Bool { !isIn && (deviceId == SdkSidecarTeamAskWaits || isAsked) }
    var isIn: Bool { deviceId == SdkSidecarTeamAskIn }
    /// The invitation has done its part.
    var isSpent: Bool { isAsked || isIn }

    /// The invitation in the field did its part, by this page or without it:
    /// where this device kept the one they joined with, the Sidecar asks by it
    /// by itself.
    func isUsed(joinedWith: Bool) -> Bool { isSpent || joinedWith && isWaiting }

    /// What is wrong with the invitation that was typed, nil for nothing.
    var inviteError: String? {
        switch inviteErrorId {
        case "": return nil
        case SdkSidecarTeamAskPartInvite: return sidecarText("team_ask_part")
        case SdkSidecarTeamAskOtherTeam: return sidecarText("team_ask_other_team")
        default: return sidecarText("team_join_invalid")
        }
    }
}

final class TeamAskController: SidecarScreenController {
    private let ask: SdkSidecarTeamAskViewController

    init?(_ source: SidecarSource) {
        guard let ask = source.sidecar.openTeamAskViewController(source.api) else { return nil }
        self.ask = ask
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = ask.add(TeamAskChanges(changed))
        return { sub?.close() }
    }

    func start() { ask.start() }
    func stop() { ask.stop() }
    func close() { ask.close() }

    func read(after held: TeamAskScreen?) -> TeamAskScreen? {
        guard let snapshot = ask.getSnapshot() else { return nil }
        return TeamAskScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            deviceId: snapshot.deviceId,
            safetyNumber: snapshot.safetyNumber.map(sidecarStrings) ?? [],
            inviteErrorId: snapshot.inviteErrorId,
            canAsk: snapshot.canAsk,
            stateId: snapshot.stateId,
            refusal: TeamRefusal(id: snapshot.errorId, message: snapshot.errorMessage),
            isKeyRefused: snapshot.keyRefused
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { ask.refresh() }
    /// What the field holds: an invitation, its link, or a message with either.
    func set(invite: String) { ask.setInvite(invite) }
    func ask(with invite: String) { ask.ask(invite) }
}

/// The controller's listener, on an sdk thread.
private final class TeamAskChanges: NSObject, SdkSidecarTeamAskViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamAskChanged() {
        changed()
    }
}
