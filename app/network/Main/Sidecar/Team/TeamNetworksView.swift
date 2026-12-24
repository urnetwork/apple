//
//  TeamNetworksView.swift
//  URnetwork
//
//  The person's networks, and going to another of them (DESIGN-UI A3).
//

import SwiftUI
import URnetworkSdk

struct TeamNetworksView: View {
    var body: some View {
        SidecarScreen(open: TeamController.init) { screen, controller in
            TeamNetworksPage(screen: screen ?? TeamScreen(), controller: controller)
                .task(id: controller.map { ObjectIdentifier($0) }) { controller?.openNetworks() }
        }
    }
}

private struct TeamNetworksPage: View {
    @Environment(\.switchNetwork) private var switchNetwork

    let screen: TeamScreen
    let controller: TeamController?

    @State private var confirmation: KitConfirmation?

    private var isSwitching: Bool { screen.switching?.isSending == true }

    var body: some View {
        KitScreen(title: sidecarText("team_network_switch")) {
            KitOutcome(screen.switching?.refusal?.words)
            KitRead(
                shown: screen.networksShown,
                words: TeamWords.read(screen.networksShown),
                skeletonCount: 3,
                onRetry: { controller?.openNetworks() }
            ) {
                KitSection {
                    KitGroup {
                        ForEach(screen.networks) { network in
                            KitRow(
                                title: network.name,
                                supporting: facts(of: network),
                                end: isSwitching && screen.switching?.networkId == network.id
                                    ? .busy
                                    : .choice(isChosen: network.isCurrent),
                                isEnabled: !isSwitching && controller != nil,
                                action: { ask(network) }
                            )
                            .privacySensitive()
                        }
                    }
                }
            }
        }
        .kitConfirmation($confirmation)
        .onChange(of: screen.switching?.byJwt) { byJwt in
            if let byJwt {
                switchNetwork?(to: byJwt) { controller?.stayHere() }
            }
        }
    }

    private func facts(of network: TeamScreen.Network) -> String? {
        KitRules.facts([
            // a network of the person's own has no roles to tell
            network.tierId == TeamWords.teamTier ? TeamWords.role(network.roleId) : nil,
            TeamWords.tier(network.tierId),
        ])
    }

    private func ask(_ network: TeamScreen.Network) {
        guard !network.isCurrent else { return }
        confirmation = KitConfirmation(
            title: network.name,
            message: sidecarText("team_switch_effect", sidecarName(screen.networkName)),
            action: KitAction(label: sidecarText("team_network_switch")) { controller?.go(to: network) }
        )
    }
}
