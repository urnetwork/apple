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
    @Environment(\.sidecarSignIn) private var signIn
    @EnvironmentObject private var deviceManager: DeviceManager

    let screen: TeamScreen
    let controller: TeamController?

    @State private var confirmation: KitConfirmation?

    private var isSwitching: Bool { screen.switching?.isSending == true }

    var body: some View {
        KitScreen(title: sidecarText("team_network_switch")) {
            KitOutcome(TeamNetworksWords.refusal(screen), action: afterRefusal)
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
                if screen.hasMoreNetworks {
                    KitSection {
                        KitNote(text: sidecarText("team_network_more"))
                    }
                }
                if !screen.closedNetworks.isEmpty {
                    KitSection(title: sidecarText("team_networks_closed")) {
                        KitGroup {
                            ForEach(screen.closedNetworks) { closed($0) }
                        }
                    }
                }
            }
        }
        .kitConfirmation($confirmation)
        .sidecarSheet(repairing, id: { $0.networkId }, onClose: closeRepair) { _ in
            if let api = deviceManager.api {
                NavigationStack {
                    TeamRepairPage(api: api, backLabel: String(localized: "Done"), back: closeRepair)
                }
            }
        }
        .onChange(of: screen.switching?.byJwt) { byJwt in
            if let byJwt {
                switchNetwork?(to: byJwt) { controller?.stayHere() }
            }
        }
    }

    /// The Team whose repair was given, which is opened once.
    private var repairing: TeamScreen.Switching? {
        screen.switching.flatMap { $0.opensRepair ? $0 : nil }
    }

    private func closeRepair() {
        controller?.stayHere()
        // what was repaired can be open again
        controller?.openNetworks()
    }

    /// What there is to do about a refusal: a new sign-in of the person's own
    /// where that is what is missing, else the repair, for an Owner.
    private var afterRefusal: KitAction? {
        guard let switching = screen.switching, let refusal = switching.refusal, !switching.isSending else { return nil }
        if refusal.id == SdkSidecarTeamErrorSignInAgain, let signIn {
            return KitAction(label: String(localized: "Sign in")) { confirmation = signIn.again }
        }
        // a closed one has the button in its own row
        guard switching.canRepair, !screen.closedNetworks.contains(where: { $0.id == switching.networkId })
        else { return nil }
        return repair(switching.networkId)
    }

    private func repair(_ networkId: String) -> KitAction {
        KitAction(label: sidecarText("team_repair_open"), isEnabled: !isSwitching && controller != nil) {
            controller?.repairSignIn(of: networkId)
        }
    }

    /// It is no button to go there.
    private func closed(_ network: TeamScreen.ClosedNetwork) -> some View {
        KitRow(
            title: network.name,
            supporting: KitRules.facts([TeamWords.role(network.roleId), TeamNetworksWords.closed(network.reasonId)]),
            end: isSwitching && screen.switching?.networkId == network.id
                ? .busy
                : network.canRepair ? .act(repair(network.id)) : .none,
            isWhole: true
        )
        .privacySensitive()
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

enum TeamNetworksWords {
    static func refusal(_ screen: TeamScreen) -> String? {
        guard let refusal = screen.switching?.refusal else { return nil }
        switch refusal.id {
        case SdkSidecarTeamErrorOwnProvider: return String(localized: "Sign in through your Team to open it")
        case SdkSidecarTeamErrorSignInAgain: return String(localized: "Sign in again, then try once more.")
        default: return refusal.words
        }
    }

    /// Why a Team is closed to the person; nil for a reason that this app
    /// doesn't know, which it doesn't guess.
    static func closed(_ reasonId: String) -> String? {
        switch reasonId {
        case SdkSidecarTeamClosedAwaitsAdmin:
            return String(localized: "An admin has to let you in. Then sign in through your Team again.")
        case SdkSidecarTeamClosedAwaitsSeat:
            return sidecarText("team_seat_waiting_self")
        case SdkSidecarTeamClosedSignInDue:
            return String(localized: "Your access ended. Sign in through your Team again.")
        default:
            return nil
        }
    }
}
