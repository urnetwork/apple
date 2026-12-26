//
//  ProSaleGate.swift
//  URnetwork
//
//  A Team has a plan of its own in place of Pro, and the App Store takes the
//  money before the server hears of a purchase. So the last thing before each
//  of the store's sheets for Pro is this question, wherever the tap came from.
//  The sdk answers it (SubscriptionStateTracker.CanBuyPro).
//

import Combine
import SwiftUI

@MainActor
final class ProSaleGate {
    enum Answer: Equatable {
        case sells
        /// a Team: its own plan's page opens, and what sold Pro closes
        case teamPlan
        /// a Team in an app that has no page for its plan, or nobody can say yet
        case notReady
    }

    /// Whether the signed-in network can buy Pro (MainView). Until somebody can
    /// say, nothing is sold.
    var canBuyPro: () -> Bool = { false }
    /// Opens the page of the Team's plan; false where the app has none
    /// (MainView).
    var openTeamPlan: () -> Bool = { false }

    /// The Team's plan opens in place of Pro: what sells Pro closes.
    let gaveWay = PassthroughSubject<Void, Never>()

    func ask() -> Answer {
        if canBuyPro() {
            return .sells
        }
        guard openTeamPlan() else {
            return .notReady
        }
        gaveWay.send()
        return .teamPlan
    }
}

extension View {
    /// On everything that sells Pro over the app's pages: closes it once the
    /// Team's plan opens in its place.
    func closesForTeamPlan(_ gate: ProSaleGate, close: @escaping () -> Void) -> some View {
        onReceive(gate.gaveWay, perform: close)
    }
}
