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
    /// the public names of a computer's ports, beginning one for `port`, 0 for
    /// none
    case publicNames(deviceId: String, port: Int64)
}

struct BridgeArea: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let route: BridgeRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            BridgeView(
                onHarness: openHarness,
                onNetworkShares: { open(.bridge(.networkShares(targetKey: $0))) },
                onPublicNames: { open(.bridge(.publicNames(deviceId: $0, port: $1))) },
                onSupport: { deepLinkRouter.open(.place(.support([]))) }
            )
        case .networkShares(let targetKey):
            NetworkSharesView(targetKey: targetKey) { open(.approvals(.pending)) }
        case .publicNames(let deviceId, let port):
            PublicNamesView(
                deviceId: deviceId, port: port, openApprovals: { open(.approvals(.pending)) },
                openDomains: { open(.team(.domains)) }
            )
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
