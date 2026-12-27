//
//  TeamBillingRow.swift
//  URnetwork
//
//  The Team's own page over Billing: how the plan stands, so that a payment
//  that failed is not first learned on that page. The plan's own controller
//  says it.
//

import SwiftUI
import URnetworkSdk

struct TeamBillingRow: View {
    let title: String
    let onOpen: () -> Void

    @EnvironmentObject private var deviceManager: DeviceManager
    @EnvironmentObject private var balance: SubscriptionBalanceViewModel
    @ObservedObject private var storeTest = StoreTestBuild.shared

    var body: some View {
        let isBeta = storeTest.isOn
        let guestId = ComputePlans.guestId(claim: deviceManager.parsedJwt?.guestMode, balance: balance)
        SidecarScreen(
            isPart: true,
            // nothing is sold here, so no store is asked
            on: .signIn { TeamPlanController($0, isBeta: isBeta, guestId: guestId, store: nil) }
        ) { screen, _ in
            KitRow(
                title: title, supporting: screen.flatMap(TeamPlanWords.standing), end: .go(), isWhole: true,
                action: onOpen
            )
        }
    }
}

extension TeamPlanWords {
    /// How the plan stands in a line, nil where nothing is to be done or it
    /// wasn't read.
    static func standing(_ screen: TeamPlanScreen) -> String? {
        guard screen.shown.body == .content else { return nil }
        let waitingCount = screen.seats?.waitingCount ?? 0
        return KitRules.facts([
            screen.isPlanOn ? nil : sidecarText("team_plan_none"),
            0 < waitingCount ? sidecarText("team_seats_waiting", waitingCount) : nil,
            screen.isPaymentDue ? sidecarText("team_plan_payment_due") : nil,
        ])
    }
}
