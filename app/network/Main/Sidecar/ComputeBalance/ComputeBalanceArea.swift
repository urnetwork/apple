//
//  ComputeBalanceArea.swift
//  URnetwork
//
//  The network's compute balance and what it pays for (DESIGN-UI T7). What is
//  bought opens the plan sheets over it (T63 to T67, ComputePlans).
//

import SwiftUI

enum ComputeBalanceRoute: Hashable {
    case home
    /// every charge
    case charges
}

struct ComputeBalanceArea: View {
    let route: ComputeBalanceRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            ComputeBalanceView(
                onCharges: { open(.computeBalance(.charges)) },
                onProvider: { open(.models($0.isEmpty ? .providers : .provider($0))) }
            )
        case .charges:
            ComputeChargesView()
        }
    }
}

/// What Account's row shows after its name: the balance, once it is read, and
/// nothing where the sidecar doesn't run or the read failed, which the page
/// itself says.
struct ComputeBalanceRowValue: View {
    @EnvironmentObject private var host: SidecarHost
    @ObservedObject private var beta = BetaChannelGate.shared

    /// the size of the amount that comes
    private static let sampleNanoUsd: Int64 = 1_000_000_000_000

    var body: some View {
        if host.ready != nil {
            let isBeta = beta.showsBeta
            SidecarScreen(open: { ComputeBalanceController($0, isBeta: isBeta) }) { screen, _ in
                switch screen?.shown.body ?? .skeleton {
                case .skeleton:
                    KitNote(text: KitMoney.text(nanoUsd: Self.sampleNanoUsd, form: .balance))
                        .redacted(reason: .placeholder)
                        .accessibilityHidden(true)
                case .content:
                    if let screen {
                        KitNote(text: ComputeBalanceWords.row(screen))
                            .multilineTextAlignment(.trailing)
                    }
                default:
                    EmptyView()
                }
            }
            .id(isBeta)
        }
    }
}
