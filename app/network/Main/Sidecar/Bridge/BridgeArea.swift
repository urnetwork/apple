//
//  BridgeArea.swift
//  URnetwork
//
//  The network's devices and how each is reached (DESIGN-UI BR1 to BR5).
//

import SwiftUI
import URnetworkSdk

enum BridgeRoute: Hashable {
    case home
    /// shares with other networks, beginning a new one with the row of Bridge's
    /// that `targetKey` names, "" for none
    case networkShares(targetKey: String)
}

struct BridgeArea: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let route: BridgeRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            BridgeView(onHarness: openHarness) { open(.bridge(.networkShares(targetKey: $0))) }
        case .networkShares(let targetKey):
            NetworkSharesView(targetKey: targetKey) { open(.approvals(.pending)) }
        }
    }

    /// A harness of a device's, in the Bot tab: its session, the agents at work
    /// in it, or the runs of a connected one.
    private func openHarness(_ harness: BridgeScreen.Harness, on device: BridgeScreen.Device?) {
        switch harness.openId {
        case SdkSidecarBridgeOpenRun where device.map(BridgeWords.isThis) == true:
            deepLinkRouter.open(.place(.session(agentId: harness.agentId)))
        case SdkSidecarBridgeOpenRun:
            deepLinkRouter.open(.place(.bot([.remoteSession(BotRemoteSession(
                harnessId: harness.harnessKey, agentId: harness.agentId, runId: harness.runId,
                holderName: device?.name ?? "", label: harness.text.isEmpty ? harness.name : harness.text
            ))])))
        case SdkSidecarBridgeOpenAgents:
            deepLinkRouter.open(.place(.bot([.harnesses(openId: harness.harnessKey)])))
        case SdkSidecarBridgeOpenAttached:
            deepLinkRouter.open(.place(.bot([.attachedRuns(runId: harness.attachedRunId)])))
        case SdkSidecarBridgeOpenAttachedRuns:
            deepLinkRouter.open(.place(.bot([.attachedRuns(runId: "")])))
        default:
            break
        }
    }
}
