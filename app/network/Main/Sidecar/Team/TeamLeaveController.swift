//
//  TeamLeaveController.swift
//  URnetwork
//
//  Leaving the Team as plain values (sdk,
//  sidecar_team_leave_view_controller.go). One for each time it is asked.
//

import Foundation
import URnetworkSdk

struct TeamLeaveScreen: SidecarScreenValue {
    var version: Int64 = 0
    /// this confirmation's own: what it says is what the person agrees to
    var id: Int64 = 0
    /// an SdkSidecarTeamStep* value
    var stateId = SdkSidecarTeamStepChecking
    var networkId = ""
    /// written by a person
    var networkName = ""
    /// they sign the changes of the Team's admins
    var isSigner = false
    /// so many changes wait for their signature
    var waitingCount = 0
    var canConfirm = false
    /// an SdkSidecarTeamError* value, "" for none
    var errorId = ""

    /// Done too: the sign-in ends with it, and this page with the sign-in.
    var isSending: Bool { stateId == SdkSidecarTeamStepSending || stateId == SdkSidecarTeamStepDone }
}

final class TeamLeaveController: SidecarScreenController {
    private let leaving: SdkSidecarTeamLeaveViewController

    init?(_ source: SidecarSource) {
        guard let leaving = source.sidecar.openTeamLeaveViewController(source.api) else { return nil }
        self.leaving = leaving
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = leaving.add(TeamLeaveChanges(changed))
        return { sub?.close() }
    }

    func start() { leaving.start() }
    func stop() { leaving.stop() }
    func close() { leaving.close() }

    func read(after held: TeamLeaveScreen?) -> TeamLeaveScreen? {
        leaving.getSnapshotSince(held?.version ?? 0).map {
            TeamLeaveScreen(
                version: $0.version, id: $0.id_, stateId: $0.stateId, networkId: $0.networkId,
                networkName: $0.networkName, isSigner: $0.signsForAdmins, waitingCount: Int($0.waitingCount),
                canConfirm: $0.canConfirm, errorId: $0.errorId
            )
        }
    }

    // MARK: what the person does. Each returns at once

    /// `left` runs once, on an sdk thread, when they have left, whether or not
    /// the sheet is still there.
    func confirm(_ screen: TeamLeaveScreen, left: @escaping (_ networkId: String) -> Void) {
        leaving.confirm(screen.id, listener: TeamLeft(left))
    }
    /// Looks again. It never leaves by itself.
    func retry() { leaving.retry() }
}

/// On an sdk thread, both.
private final class TeamLeaveChanges: NSObject, SdkSidecarTeamLeaveViewListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func teamLeaveChanged() { changed() }
}

private final class TeamLeft: NSObject, SdkSidecarTeamLeftListenerProtocol {
    private let left: (String) -> Void
    init(_ left: @escaping (String) -> Void) { self.left = left }
    func teamLeft(_ networkId: String?) { left(networkId ?? "") }
}
