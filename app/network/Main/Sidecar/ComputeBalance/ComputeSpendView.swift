//
//  ComputeSpendView.swift
//  URnetwork
//
//  Where the compute balance was spent (DESIGN-UI T7): by day, by service, by
//  agent and by model, and every charge on a page of its own.
//

import SwiftUI
import URnetworkSdk

struct ComputeSpendView: View {
    let screen: ComputeBalanceScreen
    let controller: ComputeBalanceController?

    private var spend: ComputeBalanceScreen.Spend { screen.spend }

    var body: some View {
        if !spend.windowId.isEmpty {
            KitSection {
                KitChoice(
                    label: String(localized: "Activity"),
                    options: [
                        KitOption(
                            id: SdkSidecarComputeWindowRecent,
                            label: ComputeBalanceWords.recentWindow(dayCount: spend.dayCount)
                        ),
                        KitOption(id: SdkSidecarComputeWindowAll, label: sidecarText("compute_window_all")),
                    ],
                    selected: spend.windowId,
                    onSelect: Press.setWindow(acts: controller)
                )
            }
        }
        KitSection {
            KitRead(
                shown: spend.shown,
                words: .page(
                    empty: "", failed: sidecarText("compute_spend_unread"),
                    unavailable: sidecarText("compute_spend_unread")
                ),
                skeletonCount: 3,
                isInCard: true,
                onRetry: { controller?.refresh() }
            ) {
                sums
            }
        }
        if spend.shown.body == .content {
            spenders(
                sidecarText("compute_by_agent"), spend.agents,
                note: !spend.isAgentsRecentOnly ? nil : spend.dayCount == 7
                    ? sidecarText("compute_by_agent_week") : sidecarText("compute_by_agent_month")
            )
            spenders(sidecarText("compute_by_model"), spend.models, note: nil)
        }
    }

    private var sums: some View {
        KitGroup {
            VStack(alignment: .leading, spacing: 0) {
                KitRow(
                    title: sidecarText("compute_spent", KitMoney.text(nanoUsd: spend.nanoUsd, form: .balance)),
                    supporting: ComputeBalanceWords.spend(spend),
                    isWhole: true
                )
                if spend.isRecent, !spend.days.isEmpty {
                    ComputeSpendChart(days: spend.days)
                }
            }
            if spend.isRecent, spend.savedNanoUsd != 0 {
                KitFacts(facts: [KitFact(
                    label: sidecarText("compute_local_wait_saving"),
                    value: KitMoney.text(nanoUsd: spend.savedNanoUsd, form: .balance)
                )])
            }
            ForEach(spend.services) { service in
                KitRow(
                    title: ComputeBalanceWords.service(service.id),
                    supporting: ComputeBalanceWords.service(service),
                    end: .value(KitMoney.text(nanoUsd: service.nanoUsd, form: .balance))
                )
            }
        }
    }

    @ViewBuilder
    private func spenders(_ title: String, _ rows: [ComputeBalanceScreen.Spender], note: String?) -> some View {
        if !rows.isEmpty {
            KitSection(title: title, note: note) {
                LazyVStack(spacing: 0) {
                    KitRows(rows: rows) { row in
                        KitRow(
                            title: row.name.isEmpty ? String(localized: "unknown") : sidecarName(row.name),
                            supporting: ComputeBalanceWords.cached(row),
                            end: .value(KitMoney.text(nanoUsd: row.nanoUsd, form: .balance))
                        )
                    }
                }
            }
        }
    }
}

/// The recent days' bars, every service together. A screen reader hears each
/// with its day and amount, and the pointer shows them.
private struct ComputeSpendChart: View {
    @Environment(\.layoutDirection) private var layoutDirection

    let days: [ComputeBalanceScreen.Day]

    private static let height: CGFloat = 80
    /// a day without spending is there too
    private static let least: CGFloat = 2

    var body: some View {
        let most = max(1, days.map(\.nanoUsd).max() ?? 1)
        HStack(alignment: .bottom, spacing: days.count <= 7 ? KitSpace.s : 2) {
            ForEach(days) { day in
                let share = CGFloat(max(0, day.nanoUsd)) / CGFloat(most)
                let words = sidecarText(
                    "compute_chart_day", ModelWords.day(day.id) ?? "",
                    KitMoney.text(nanoUsd: day.nanoUsd, form: .balance)
                )
                UnevenRoundedBar()
                    .fill(0 < day.nanoUsd ? KitTone.info.markColor : KitTone.neutral.markColor)
                    .frame(height: max(Self.least, share * Self.height))
                    .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .bottom)
                    .contentShape(Rectangle())
                    .help(words)
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: words))
            }
        }
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.s)
    }
}

/// A bar round at its top alone.
private struct UnevenRoundedBar: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(2, rect.width / 2, rect.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + radius), control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: every charge

/// Each charge, the newest first, by its day.
struct ComputeChargesView: View {
    @ObservedObject private var storeTest = StoreTestBuild.shared

    var body: some View {
        let isBeta = storeTest.isOn
        SidecarScreen(on: .account { ComputeBalanceController($0, isBeta: isBeta) }) { screen, controller in
            ComputeChargesPage(screen: screen ?? ComputeBalanceScreen(), controller: controller)
                .task(id: controller.map(ObjectIdentifier.init)) { Press.showCharges(acts: controller) }
        }
        .id(isBeta)
    }
}

private struct ComputeChargesPage: View {
    let screen: ComputeBalanceScreen
    let controller: ComputeBalanceController?

    var body: some View {
        let words = KitReadWords.page(
            empty: sidecarText("compute_no_charges"),
            failed: sidecarText("compute_activity_unread"),
            unavailable: sidecarText("compute_activity_unread")
        )
        KitWindowList(
            rows: screen.charges,
            newest: .first,
            failed: words.failed,
            group: { ModelWords.day($0.day) ?? "" },
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { charge in
            KitRow(
                title: ComputeBalanceWords.title(charge),
                supporting: ComputeBalanceWords.charge(charge),
                end: .value(KitMoney.text(nanoUsd: charge.nanoUsd, form: .price))
            )
        } head: {
            KitRead(shown: screen.chargesShown, words: words, skeletonCount: 8, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: String(localized: "Activity"))
    }
}
