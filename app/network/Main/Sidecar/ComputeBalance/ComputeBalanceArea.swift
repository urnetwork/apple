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
    /// what was added to the balance
    case credits
    /// credit that is added by itself
    case paygo
    /// another monthly plan
    case change
}

struct ComputeBalanceArea: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let route: ComputeBalanceRoute
    let open: SidecarAccountOpen
    /// False over a screen that has to be finished first, such as the
    /// introduction: a page elsewhere in the app would open behind it.
    var leaves = true

    var body: some View {
        switch route {
        case .home:
            ComputeBalanceView(
                onCharges: { open(.computeBalance(.charges)) },
                onCredits: { open(.computeBalance(.credits)) },
                onPaygo: { open(.computeBalance(.paygo)) },
                onChange: { open(.computeBalance(.change)) },
                onStorage: leaves ? { open(.storage(.home)) } : nil,
                onTakeout: leaves ? { open(.storage(.takeout)) } : nil,
                onPlanEnd: leaves ? { open.planEnd($0, on: deepLinkRouter) } : nil,
                onProvider: { open(.models($0.isEmpty ? .providers : .provider($0))) }
            )
        case .charges:
            ComputeChargesView()
        case .credits:
            ComputeCreditsView()
        case .paygo:
            ComputePaygoView()
        case .change:
            ComputeChangeView()
        }
    }
}

/// What Account's row shows after its name: the balance, once it is read, and
/// nothing where the read failed, which the page itself says.
struct ComputeBalanceRowValue: View {
    @EnvironmentObject private var host: SidecarHost
    @ObservedObject private var storeTest = StoreTestBuild.shared

    /// the size of the amount that comes
    private static let sampleNanoUsd: Int64 = 1_000_000_000_000

    var body: some View {
        if host.accountSource != nil {
            let isBeta = storeTest.isOn
            SidecarScreen(on: .account { ComputeBalanceController($0, isBeta: isBeta) }) { screen, _ in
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
