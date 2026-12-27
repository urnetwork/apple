//
//  ComputeCreditsView.swift
//  URnetwork
//
//  What was added to the compute balance, the newest first, by its day
//  (DESIGN-UI T7): bought, from the plan, from a code, by support or by pay as
//  you go, and what became of each; and a line for the days by which all of it
//  was extended, with no amount. A credit that its card or its store gives
//  back opens the question or the store's page (ComputeRefundSheet).
//

import SwiftUI

struct ComputeCreditsView: View {
    @ObservedObject private var storeTest = StoreTestBuild.shared

    var body: some View {
        let isBeta = storeTest.isOn
        SidecarScreen(on: .account { ComputeBalanceController($0, isBeta: isBeta) }) { screen, controller in
            ComputeCreditsPage(screen: screen ?? ComputeBalanceScreen(), controller: controller)
                .task(id: controller.map(ObjectIdentifier.init)) { controller?.setCreditsShown(true) }
        }
        .id(isBeta)
    }
}

private struct ComputeCreditsPage: View {
    let screen: ComputeBalanceScreen
    let controller: ComputeBalanceController?

    @State private var store: ComputeRefundStore?

    var body: some View {
        let words = KitReadWords.page(
            empty: sidecarText("compute_credits_none"),
            failed: sidecarText("compute_credits_unread"),
            unavailable: sidecarText("compute_credits_unread"),
            notAllowed: sidecarText("compute_credits_not_allowed")
        )
        KitWindowList(
            rows: screen.credits,
            newest: .first,
            failed: words.failed,
            group: { ModelWords.day($0.day) ?? "" },
            onOlder: { controller?.loadOlderCredits() },
            onNewer: { controller?.loadNewerCredits() },
            onAtNewest: { controller?.setCreditsAtNewest($0) }
        ) { credit in
            let added = ComputeBalanceWords.added(credit)
            let way = ComputeRefundWay(credit)
            KitRow(
                title: ComputeBalanceWords.title(credit),
                supporting: ComputeBalanceWords.credit(credit),
                end: way != nil ? .go(added) : added.map(KitEnd.value) ?? KitEnd.none,
                action: way?.opening(credit, acts: controller) { store = $0 }
            )
        } head: {
            KitRead(shown: screen.creditsShown, words: words, skeletonCount: 8, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("compute_credits"))
        .sidecarSheet(screen.refund, id: \.id, onClose: { controller?.closeRefund() }) {
            ComputeRefundSheet(refund: $0, acts: controller)
        }
        .sidecarSheet(store, id: \.rawValue, onClose: { store = nil }) {
            ComputeRefundStoreSheet(store: $0) { store = nil }
        }
    }
}
