//
//  SidecarBeta.swift
//  URnetwork
//
//  Tells the shell where the signed-in account stands in early access, as its
//  plan says. Only a test channel's build shows the beta (BetaChannelGate):
//  every other one says nothing, and the sdk would drop it there.
//

import SwiftUI
import URnetworkSdk

extension View {
    /// For the signed-in view of `device`'s sign-in.
    func tellsSidecarOfBeta(device: SdkDeviceRemote) -> some View {
        modifier(SidecarBeta(device: device))
    }
}

private struct SidecarBeta: ViewModifier {
    let device: SdkDeviceRemote

    @ObservedObject var betaChannel = BetaChannelGate.shared
    @EnvironmentObject var sidecarShell: SidecarShell
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel

    func body(content: Content) -> some View {
        content
            // each read of the plan, changed or not: the sdk asks the server
            // again then whether the sidecar is open for a member
            .onReceive(subscriptionBalanceViewModel.$earlyAccess) { state in
                tell(state, showsBeta: betaChannel.showsBeta)
            }
            .onChange(of: betaChannel.showsBeta) { showsBeta in
                tell(subscriptionBalanceViewModel.earlyAccess, showsBeta: showsBeta)
            }
    }

    private func tell(_ state: EarlyAccessState?, showsBeta: Bool) {
        guard showsBeta else { return }
        sidecarShell.setBeta(Self.stateId(state?.membership), of: device)
    }

    private static func stateId(_ membership: EarlyAccessMembership?) -> String {
        switch membership {
        case .admitted:
            return SdkSidecarShellBetaMember
        case .notRequested, .waitlisted:
            return SdkSidecarShellBetaOffered
        case nil:
            return SdkSidecarShellBetaNone
        }
    }
}
