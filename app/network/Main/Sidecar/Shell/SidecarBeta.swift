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

    /// Nil where this build has no beta to tell of.
    private var stateId: String? {
        guard betaChannel.showsBeta else { return nil }
        switch subscriptionBalanceViewModel.earlyAccess?.membership {
        case .admitted:
            return SdkSidecarShellBetaMember
        case .notRequested, .waitlisted:
            return SdkSidecarShellBetaOffered
        case nil:
            return SdkSidecarShellBetaNone
        }
    }

    func body(content: Content) -> some View {
        content
            .onAppear { tell(stateId) }
            .onChange(of: stateId) { tell($0) }
    }

    private func tell(_ stateId: String?) {
        guard let stateId else { return }
        sidecarShell.setBeta(stateId, of: device)
    }
}
