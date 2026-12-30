//
//  ComputePlanBodies.swift
//  URnetwork
//
//  What each of the plan sheets holds: the plans to choose from (T63), the
//  larger one beside the one in force (T64), credits by themselves (T65), and
//  asking who may buy (T66).
//

import SwiftUI
import URnetworkSdk

// MARK: T63

/// The plans that renew credits each month, and what each of them includes,
/// said once.
struct ComputePlanChoice: View {
    let screen: ComputePlansScreen
    let controller: ComputePlansController?

    var body: some View {
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitNote(text: sidecarText("compute_tier_why"))
                KitNote(text: sidecarText("compute_plans_include"))
            }
        }
        KitSection {
            KitGroup {
                ForEach(screen.choices) { plan in
                    KitRow(
                        title: plan.name,
                        supporting: [
                            KitRules.facts([ComputePlanWords.price(plan), ComputePlanWords.monthly(plan)]),
                            ComputePlanWords.storage(plan),
                        ].compactMap { $0 }.joined(separator: "\n"),
                        end: plan.isCurrent
                            ? .value(sidecarText("compute_plan_yours")) : .choice(isChosen: plan.isChosen),
                        isWhole: true,
                        action: plan.isCurrent ? nil : Press.buy(plan, acts: controller)
                    )
                }
            }
            if screen.choices.contains(where: { ComputePlanWords.storage($0) != nil }) {
                KitNote(text: sidecarText("plan_storage_beyond"))
                    .padding(.top, KitSpace.s)
            }
        }
        ComputePlanElsewhere(screen: screen, controller: controller)
        ComputePlanComparison(screen: screen)
        if screen.credits.isSold {
            KitSection {
                KitGroup {
                    KitRow(title: sidecarText("compute_add_credit"), end: .go()) {
                        controller?.open(SdkSidecarComputeSheetCredits, actionId: screen.actionId)
                    }
                }
            }
        }
    }
}

/// What the plans are, side by side, and what credits buy.
private struct ComputePlanComparison: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var isOpen = false

    let screen: ComputePlansScreen

    var body: some View {
        // the network's own plan, where it is none of those above
        let own = screen.currentPlan.flatMap { $0.isCompute ? nil : $0 }
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("compute_tier_compare"),
                    supporting: own.flatMap { KitRules.facts([$0.name, sidecarText("compute_plan_yours")]) },
                    isWhole: true,
                    action: { isOpen.toggle() }
                ) {
                    Image(systemName: "chevron.down")
                        .font(themeManager.currentTheme.kitCaptionFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                        .flipsForRightToLeftLayoutDirection(true)
                }
                .accessibilityValue(Text(verbatim: isOpen ? sidecarText("expanded") : sidecarText("collapsed")))
                if isOpen {
                    KitFacts(facts: facts)
                }
            }
            if isOpen {
                KitNote(text: sidecarText("compute_tier_shared"))
                    .padding(.top, KitSpace.s)
            }
        }
    }

    private var facts: [KitFact] {
        var facts = [
            KitFact(label: sidecarText("compute_tier_community_pro"), value: sidecarText("compute_tier_local")),
            KitFact(
                label: KitRules.facts(screen.choices.map(\.name)) ?? "", value: sidecarText("compute_tier_includes")
            ),
        ]
        if let pro = screen.plan("network_pro"), let storage = ComputePlanWords.storage(pro) {
            facts.append(KitFact(label: pro.name, value: storage))
        }
        if let team = screen.plan("team") {
            facts.append(KitFact(
                label: team.name,
                value: [sidecarText("compute_tier_team"), ComputePlanWords.storage(team)].compactMap { $0 }
                    .joined(separator: "\n")
            ))
        }
        // a price that isn't known is left out
        if screen.enclaveMonthNanoUsd != 0 {
            facts.append(KitFact(
                label: sidecarText("compute_service_enclaves"),
                value: sidecarText("compute_per_month", ComputePlanWords.money(screen.enclaveMonthNanoUsd))
            ))
        }
        if screen.searchNanoUsd != 0 {
            facts.append(KitFact(
                label: sidecarText("compute_service_web_search"), value: ComputePlanWords.money(screen.searchNanoUsd)
            ))
        }
        if screen.storageGbMonthNanoUsd != 0 {
            facts.append(KitFact(
                label: sidecarText("account_storage"),
                value: sidecarText(
                    "compute_per_month",
                    sidecarText("compute_tier_per_gigabyte", ComputePlanWords.money(screen.storageGbMonthNanoUsd))
                )
            ))
        }
        return facts
    }
}

/// The second choice beside a plan of another store: to change it there.
private struct ComputePlanElsewhere: View {
    let screen: ComputePlansScreen
    let controller: ComputePlansController?

    var body: some View {
        if let plan = screen.takesOver, let words = ComputePlanWords.market(plan.marketId) {
            KitSection {
                KitGroup {
                    let row = ComputePlanWords.opening(plan.marketId) { controller?.manageRenewal(plan.marketId) }
                    KitRow(title: plan.name, supporting: words, end: row.end, isWhole: true, action: row.action)
                }
            }
        }
    }
}

// MARK: T64

/// The plan in force and the next one, side by side.
struct ComputePlanUpgrade: View {
    let screen: ComputePlansScreen
    let controller: ComputePlansController?

    var body: some View {
        if let next = screen.plan(screen.chosenPlanId) {
            let now = screen.currentPlan
            // once it is paid for it is the network's own, and why it was
            // offered is over
            if let now, now.isCompute, now.id != next.id {
                KitSection {
                    KitNote(text: sidecarText(
                        "compute_next_spent", now.credits.formatted(), next.name, next.credits.formatted()
                    ))
                }
            }
            KitSection {
                KitGroup {
                    if let now, now.id != next.id {
                        row(now)
                    }
                    row(next)
                }
                if 0 < screen.changeNanoUsd {
                    KitNote(text: sidecarText("compute_tier_prorated", ComputePlanWords.money(screen.changeNanoUsd)))
                        .padding(.top, KitSpace.s)
                }
            }
            ComputePlanElsewhere(screen: screen, controller: controller)
        }
    }

    private func row(_ plan: ComputePlansScreen.Plan) -> some View {
        let isPriced = plan.priceStateId != SdkSidecarComputePriceMissing
        return KitRow(
            title: plan.name,
            supporting: KitRules.facts([
                plan.isCurrent ? sidecarText("compute_plan_yours") : nil,
                plan.isCompute ? ComputePlanWords.monthly(plan) : nil,
                isPriced ? nil : ComputePlanWords.price(plan),
            ]),
            end: isPriced ? .value(ComputePlanWords.price(plan)) : .none,
            isWhole: true
        )
    }
}

/// The plan paid for: when its month starts again or it ends, and where it is
/// changed.
struct ComputePlanInForce: View {
    let screen: ComputePlansScreen
    let controller: ComputePlansController?

    var body: some View {
        if let plan = screen.currentPlan {
            KitSection {
                KitGroup {
                    KitRow(
                        title: ComputePlanWords.monthly(plan),
                        supporting: ComputePlanWords.monthEnd(screen.paidEndMillis, isLast: screen.isPaidEnding),
                        isWhole: true
                    )
                    if let words = ComputePlanWords.market(screen.paidMarketId) {
                        let row = ComputePlanWords.opening(screen.paidMarketId) {
                            controller?.manageRenewal(screen.paidMarketId)
                        }
                        KitRow(
                            title: words,
                            supporting: screen.paidDeviceName.isEmpty
                                ? nil : sidecarText("compute_monthly_device", sidecarName(screen.paidDeviceName)),
                            end: row.end, isWhole: true, action: row.action
                        )
                    }
                }
            }
        }
    }
}

// MARK: T65

/// How many credits, and the way to pay.
struct ComputeCredits: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let screen: ComputePlansScreen
    let controller: ComputePlansController?

    var body: some View {
        #if DIRECT_DOWNLOAD
        if let invoice = screen.invoice {
            ComputeInvoiceView(invoice: invoice)
        } else {
            amount
        }
        #else
        amount
        #endif
    }

    @ViewBuilder
    private var amount: some View {
        let credits = screen.credits
        if credits.isSold {
            KitSection {
                KitSplitLayout(gap: KitSpace.m) {
                    VStack(alignment: .leading, spacing: KitSpace.xs) {
                        Text(verbatim: ComputePlanWords.dollars(credits.amount))
                            .font(themeManager.currentTheme.kitFigureFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                        KitNote(text: sidecarText("compute_tier_credits", credits.amount.formatted()))
                    }
                    .accessibilityElement(children: .combine)
                    HStack(spacing: KitSpace.s) {
                        step("−", to: credits.amount - credits.step, isEnabled: credits.least <= credits.amount - credits.step)
                        step("+", to: credits.amount + credits.step, isEnabled: credits.amount + credits.step <= credits.most)
                    }
                }
                if credits.isLowered {
                    KitNote(text: sidecarText("compute_credits_lowered", ComputePlanWords.dollars(credits.most)))
                        .padding(.top, KitSpace.s)
                }
            }
        }
        #if DIRECT_DOWNLOAD
        ComputePayMethods(credits: credits, controller: controller)
        #endif
        KitSection {
            KitNote(text: sidecarText("compute_tier_expiry"))
        }
    }

    // a screen reader hears the amount that the button leads to
    private func step(_ sign: String, to amount: Int64, isEnabled: Bool) -> some View {
        KitButton(action: KitAction(label: sign, isEnabled: isEnabled) { controller?.setCredits(amount) })
            .accessibilityLabel(Text(verbatim: ComputePlanWords.dollars(amount)))
    }
}

// MARK: T66

/// No price and no purchase, only what is asked and of whom.
struct ComputePlanRequest: View {
    let screen: ComputePlansScreen

    var body: some View {
        KitSection {
            KitPlainText(text: sidecarText("compute_request_body"))
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: screen.plan(screen.chosenPlanId)?.name ?? sidecarText("compute_add_credit"),
                    supporting: screen.requestName.isEmpty
                        ? ComputePlanWords.purpose(screen.actionId)
                        : sidecarText("compute_for_named", screen.requestName),
                    isWhole: true
                )
            }
        }
    }
}

// MARK: parts

/// A payment that is under way, that took money or that may have, with nothing to
/// buy beside it: what it is for, who can help with one that didn't go through,
/// another choice in the place of one that waits, and paying a second time, both of
/// which only the person asks for.
struct ComputePayment: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let screen: ComputePlansScreen
    let controller: ComputePlansController?

    var body: some View {
        let purchase = screen.purchase
        let plan = screen.plan(purchase.planId)
        let isDone = purchase.stateId == SdkSidecarComputePurchaseDone
        // once credit came it is the balance, never the amount: another member may
        // have bought it
        let credits = isDone ? 0 : purchase.credits
        let needsHelp = purchase.stateId == SdkSidecarComputePurchaseFailed
            && purchase.moneyMovedId == SdkSidecarComputeMoneyYes
        #if DIRECT_DOWNLOAD
        if let invoice = screen.invoice {
            ComputeInvoiceView(invoice: invoice)
        }
        #endif
        if plan != nil || credits != 0 || purchase.balanceNanoUsd != nil || needsHelp || purchase.canPayAgain
            || !purchase.otherChoiceId.isEmpty {
            KitSection {
                KitGroup {
                    if let plan {
                        KitRow(title: plan.name, supporting: ComputePlanWords.monthly(plan), isWhole: true)
                    } else if 0 < credits {
                        KitRow(
                            title: sidecarText("compute_add_credit"), end: .value(ComputePlanWords.dollars(credits))
                        )
                    }
                    if let balance = purchase.balanceNanoUsd {
                        ComputeBalanceNow(nanoUsd: balance)
                    }
                    if needsHelp {
                        KitRow(title: String(localized: "Support"), end: .go()) {
                            controller?.dismiss()
                            deepLinkRouter.open(.place(.support([])))
                        }
                    }
                    if let other = ComputePlanWords.otherChoice(purchase) {
                        let isReading = purchase.otherChoiceId == SdkSidecarComputeButtonBusy
                        KitRow(
                            title: other,
                            end: isReading ? .busy : .go(),
                            isEnabled: !isReading && controller != nil,
                            isWhole: true
                        ) { controller?.chooseAnother(purchase) }
                    }
                    if purchase.canPayAgain {
                        KitRow(
                            title: sidecarText("compute_pay_again"),
                            supporting: sidecarText("compute_pay_again_note"),
                            end: .go(),
                            isWhole: true
                        ) { controller?.payAgain(purchase) }
                    }
                }
            }
        }
    }
}

struct ComputeBalanceNow: View {
    let nanoUsd: Int64

    var body: some View {
        KitRow(
            title: String(localized: "Balance"), end: .value(KitMoney.text(nanoUsd: nanoUsd, form: .balance))
        )
    }
}

/// What another store has beside the compute plan. The controller names none
/// before a compute plan is paid for.
struct ComputeOtherRenewals: View {
    let screen: ComputePlansScreen
    let controller: ComputePlansController?

    var body: some View {
        let plan = screen.currentPlan?.name
        let isOtherOn = screen.otherPlan?.renewalId == SdkSidecarComputeRenewalOn
        if let other = screen.otherPlan, !isOtherOn {
            KitSection {
                KitNote(text: sidecarText("compute_other_off", other.name, plan ?? ""))
            }
        }
        if isOtherOn || !screen.proRenewals.isEmpty {
            KitSection {
                KitGroup {
                    if isOtherOn, let other = screen.otherPlan {
                        let row = ComputePlanWords.opening(other.marketId) { controller?.manageRenewal(other.marketId) }
                        KitRow(
                            title: sidecarText("compute_other_renews", other.name, ComputePlanWords.date(other.endMillis)),
                            supporting: ComputePlanWords.market(other.marketId),
                            end: row.end,
                            isWhole: true,
                            action: row.action
                        )
                    }
                    ForEach(screen.proRenewals) { renewal in
                        let row = ComputePlanWords.opening(renewal.marketId) { controller?.manageRenewal(renewal.marketId) }
                        KitRow(
                            title: ComputePlanWords.proRenewal(renewal),
                            supporting: plan.map { sidecarText("compute_plan_includes_pro", $0) },
                            end: row.end,
                            isWhole: true,
                            action: row.action
                        )
                    }
                }
            }
        }
    }
}

/// Said where a plan is changed or ended elsewhere, once under all of its
/// rows.
struct ComputeManageFailed: View {
    let screen: ComputePlansScreen

    var body: some View {
        if screen.manageStateId == SdkSidecarComputeActionFailed {
            KitSection {
                KitNote(text: sidecarText("compute_manage_failed"))
            }
        }
    }
}

/// What keeping a file costs, before it is kept.
struct ComputeStorageCost: View {
    let storage: ComputePlansScreen.StorageCost

    var body: some View {
        KitSection {
            KitGroup {
                KitFacts(facts: [
                    KitFact(
                        label: sidecarText("account_storage"), value: ComputePlanWords.gigabytes(storage.byteCount)
                    ),
                    KitFact(
                        label: sidecarText("compute_plan_month"),
                        value: KitMoney.text(nanoUsd: storage.monthNanoUsd, form: .balance)
                    ),
                    KitFact(
                        label: sidecarText("compute_plan_kept"),
                        value: KitMoney.text(nanoUsd: storage.retentionNanoUsd, form: .balance)
                    ),
                ])
            }
            KitNote(text: sidecarText("compute_tier_retention"))
                .padding(.top, KitSpace.s)
        }
    }
}
