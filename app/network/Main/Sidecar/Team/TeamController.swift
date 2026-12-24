//
//  TeamController.swift
//  URnetwork
//
//  The Team as a whole, and the person's networks (DESIGN-UI A3, TM1), as the
//  sdk's controller has them (sidecar_team_view_controller.go).
//

import Foundation
import URnetworkSdk

struct TeamScreen: SidecarScreenValue {
    struct Network: Identifiable {
        let id: String
        /// written by a person
        let name: String
        let roleId: String
        let tierId: String
        let isCurrent: Bool
    }

    /// Going to another network.
    struct Switching {
        let networkId: String
        let isSending: Bool
        /// once done, given here alone
        let byJwt: TeamSecret?
        let refusal: TeamRefusal?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// written by a person
    var networkName = ""

    var networksShown = KitShown.loading
    var networks: [Network] = []
    var switching: Switching?
}

final class TeamController: SidecarScreenController {
    private let team: SdkSidecarTeamViewController

    init?(_ source: SidecarSource) {
        guard let team = source.sidecar.openTeamViewController(source.api) else { return nil }
        self.team = team
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = team.add(TeamChanges(changed))
        return { sub?.close() }
    }

    func start() { team.start() }
    func stop() { team.stop() }
    func close() { team.close() }

    func read(after held: TeamScreen?) -> TeamScreen? {
        guard let snapshot = team.getSnapshotSince(held?.version ?? 0) else { return nil }
        var next = TeamScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.networkName = snapshot.networkName
        // nil until openNetworks asked for them
        next.networksShown = KitShown(snapshot.networksRead)
        next.networks = sidecarValues(snapshot.networks?.len(), { snapshot.networks?.get($0) }) {
            .init(
                id: $0.networkId,
                name: $0.name,
                roleId: $0.roleId,
                tierId: $0.tierId,
                isCurrent: $0.current
            )
        }
        next.switching = snapshot.switching.map {
            .init(
                networkId: $0.networkId,
                isSending: $0.stateId == SdkSidecarTeamStepSending,
                byJwt: TeamSecret($0.byJwt),
                refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage)
            )
        }
        return next
    }

    // MARK: what the person does. Each returns at once

    func refresh() { team.refresh() }
    /// Reads the person's networks, each time their page shows.
    func openNetworks() { team.openNetworks() }
    func go(to network: TeamScreen.Network) { team.switchNetwork(network.id) }
}

/// The controller's listener, on an sdk thread.
private final class TeamChanges: NSObject, SdkSidecarTeamViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamChanged() {
        changed()
    }
}
