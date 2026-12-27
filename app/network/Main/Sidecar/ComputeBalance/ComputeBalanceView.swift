//
//  ComputeBalanceView.swift
//  URnetwork
//
//  T7: what the network has for compute, after the storage that the plan
//  includes, what is set aside of it, the plan, and where it was spent. The card providers' questions come first. It sells
//  nothing by itself: each payment is the plan sheets'.
//

import SwiftUI
import URnetworkSdk

struct ComputeBalanceView: View {
    @ObservedObject private var storeTest = StoreTestBuild.shared

    let onCharges: () -> Void
    let onCredits: () -> Void
    let onPaygo: () -> Void
    let onChange: () -> Void
    /// opens Storage, nil where it can't open
    let onStorage: (() -> Void)?
    /// opens a readable copy of everything, nil where it can't open
    let onTakeout: (() -> Void)?
    /// opens a page of the card of a plan's end, nil where none can open
    let onPlanEnd: ((StorageAct) -> Void)?
    /// opens the providers at one, "" for all of them
    let onProvider: (String) -> Void

    var body: some View {
        let isBeta = storeTest.isOn
        // the balance is the account's, with a sidecar or without
        SidecarScreen(on: .account { ComputeBalanceController($0, isBeta: isBeta) }) { screen, controller in
            ComputeBalancePage(
                screen: screen ?? ComputeBalanceScreen(), controller: controller, onCharges: onCharges,
                onCredits: onCredits, onPaygo: onPaygo, onChange: onChange, onStorage: onStorage,
                onTakeout: onTakeout, onPlanEnd: onPlanEnd, onProvider: onProvider
            )
        }
        // what may be sold is told as it opens
        .id(isBeta)
    }
}

private struct ComputeBalancePage: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var host: SidecarHost
    @EnvironmentObject private var sidecarShell: SidecarShell
    @Environment(\.computePlans) private var plans
    @State private var isRedeeming = false

    let screen: ComputeBalanceScreen
    let controller: ComputeBalanceController?
    let onCharges: () -> Void
    let onCredits: () -> Void
    let onPaygo: () -> Void
    let onChange: () -> Void
    let onStorage: (() -> Void)?
    let onTakeout: (() -> Void)?
    let onPlanEnd: ((StorageAct) -> Void)?
    let onProvider: (String) -> Void

    var body: some View {
        KitScreen(title: sidecarText("account_compute_balance")) {
            if host.ready != nil {
                StoragePlanEndPart(onOpen: onPlanEnd)
                // the providers' keys are the sidecar's
                ModelProviderCards(open: onProvider)
            }
            KitSection {
                KitRead(
                    shown: screen.shown,
                    words: readWords,
                    skeletonCount: 3,
                    isInCard: true,
                    onRetry: { controller?.refresh() }
                ) {
                    VStack(alignment: .leading, spacing: KitSpace.gap(.block)) {
                        warnings
                        balance
                    }
                }
            }
            // paying never waits for the balance's read, nor hides with it
            KitSection { pay }
            if let plans {
                ComputePlansFollowing(plans: plans) { plan(showsPaygoOff: $0?.paygo.showsOff == true, canChange: $0?.change.isOffered == true) }
            } else {
                plan(showsPaygoOff: false, canChange: false)
            }
            if let plans {
                ComputeRenewals(plans: plans)
            }
            reserves
            ComputeSpendView(screen: screen, controller: controller)
            KitSection {
                KitGroup {
                    KitRow(title: String(localized: "Activity"), end: .go(), action: onCharges)
                    if screen.offersCredits {
                        KitRow(title: sidecarText("compute_credits"), end: .go(), action: onCredits)
                    }
                }
            }
            if let terms = screen.terms {
                ComputeSearchTerms(terms: terms, controller: controller)
            }
        }
        .signedInSheet(isPresented: $isRedeeming) {
            ComputeRedeemSheet(redeem: screen.redeem, controller: controller) { isRedeeming = false }
        }
    }

    private var readWords: KitReadWords {
        let failed = sidecarText("compute_balance_unread")
        let updateMillis = screen.updateMillis
        // the amounts are exact to their settlement, not to when they were read
        return KitReadWords(
            empty: "", failed: failed, notAllowed: failed,
            stale: { updateMillis == 0 ? sidecarStale($0) : ComputeBalanceWords.asOf(updateMillis) }
        )
    }

    /// What waits on the person: credit that ran low, and hosted files that
    /// will go.
    @ViewBuilder
    private var warnings: some View {
        if let state = ComputeBalanceWords.state(screen.stateId) {
            KitAttention(
                title: state,
                message: screen.atRiskEnclaveCount == 0
                    ? nil : sidecarText("compute_at_risk_enclaves", screen.atRiskEnclaveCount),
                actions: []
            )
        }
        // with a storage that this device reads, its own card says it
        // (StoragePlanEndPart)
        if host.ready == nil, 0 < screen.storageDaysLeft {
            KitAttention(
                title: sidecarText("compute_storage_delete_days", Int(screen.storageDaysLeft)),
                message: ComputeBalanceWords.time(screen.storageDeleteMillis),
                actions: onTakeout.map { [KitAction(label: sidecarText("takeout_title"), run: $0)] } ?? []
            )
        }
    }

    private var balance: some View {
        KitGroup {
            ComputeBalanceBar(bar: sidecarShell.computeBar, onStorage: onStorage)
            // the balance and its figures are one thing
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    Text(verbatim: KitMoney.text(nanoUsd: screen.balanceNanoUsd, form: .balance))
                        .font(themeManager.currentTheme.kitHeadingFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    if let words = ComputeBalanceWords.balance(screen) {
                        Text(verbatim: words)
                            .font(themeManager.currentTheme.kitDetailFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                }
                .accessibilityElement(children: .combine)
                .padding(.horizontal, KitSpace.edge)
                .padding(.vertical, KitSpace.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                KitFacts(facts: figures)
            }
        }
    }

    private var figures: [KitFact] {
        var facts = [KitFact(
            label: sidecarText("available"),
            value: KitMoney.text(nanoUsd: screen.availableNanoUsd, form: .balance)
        )]
        if screen.heldNanoUsd != 0 {
            facts.append(KitFact(
                label: sidecarText("compute_held"), value: KitMoney.text(nanoUsd: screen.heldNanoUsd, form: .balance)
            ))
        }
        return facts
    }

    private var pay: some View {
        let act = ComputeBalanceWords.pay(screen.payActId)
        return KitButtonPair(
            secondary: KitAction(label: sidecarText("compute_redeem_code"), isEnabled: controller != nil) {
                controller?.clearNotices()
                isRedeeming = true
            },
            primary: KitAction(label: act.label, isEnabled: plans != nil) {
                plans?.open(act.sheetId, actionId: "enclave")
            }
        )
    }

    /// The plan, and pay as you go, which there can be without one.
    @ViewBuilder
    private func plan(showsPaygoOff: Bool, canChange: Bool) -> some View {
        let paygo = screen.paygo.flatMap { ComputeBalanceWords.paygo($0, showsOff: showsPaygoOff) }
        if !screen.planName.isEmpty || paygo != nil || canChange {
            KitSection {
                KitGroup {
                    if !screen.planName.isEmpty {
                        KitRow(title: screen.planName, supporting: ComputeBalanceWords.plan(screen), end: .go()) {
                            plans?.open(
                                screen.planCredits == 0 ? SdkSidecarComputeSheetPlans : SdkSidecarComputeSheetNone,
                                actionId: "enclave"
                            )
                        }
                        if let words = ComputePlanWords.market(screen.planMarketId) {
                            let row = ComputePlanWords.opening(screen.planMarketId) {
                                plans?.controller?.manageRenewal(screen.planMarketId)
                            }
                            KitRow(title: words, end: row.end, isWhole: true, action: row.action)
                        }
                    }
                    if canChange {
                        KitRow(title: sidecarText("compute_change_title"), end: .go(), action: onChange)
                    }
                    if let paygo {
                        KitRow(
                            title: sidecarText("compute_tier_paygo"),
                            supporting: paygo,
                            end: screen.paygo?.stateId == SdkSidecarComputePaygoSuspended
                                ? .goStatus(.failed, "") : .go(),
                            action: onPaygo
                        )
                    }
                }
            }
        }
    }

    /// What is set aside, apart from what can be spent.
    @ViewBuilder
    private var reserves: some View {
        if !screen.reserves.isEmpty || screen.hasStorageKept {
            KitSection(title: sidecarText("compute_reserved")) {
                KitGroup {
                    ForEach(screen.reserves) { reserve in
                        KitRow(
                            title: reserve.name.isEmpty
                                ? sidecarText("compute_service_enclaves") : sidecarName(reserve.name),
                            supporting: ComputeBalanceWords.reserve(reserve),
                            end: .toggle(isOn: reserve.isRenewed) { controller?.setRenewed(reserve, isOn: $0) },
                            isEnabled: reserve.canChange && controller != nil,
                            isWhole: true
                        )
                    }
                    if screen.hasStorageKept {
                        ComputeStorageKeptRows(screen: screen)
                    }
                }
            }
        }
    }
}

/// The bar that led here, from the app's one read of it, and what it begins
/// with: the storage that the plan includes, which is used before the balance.
private struct ComputeBalanceBar: View {
    @ObservedObject var bar: ComputeBar

    let onStorage: (() -> Void)?

    var body: some View {
        let screen = bar.drawn
        // the balance under it is known: a bar that isn't would deny it
        if screen.isShown, screen.isLoading || screen.hasAmounts {
            ComputeBarParts(screen: screen)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: ComputeBarWords.label(screen)))
                .padding(.horizontal, KitSpace.edge)
                .padding(.vertical, KitSpace.m)
        }
        if screen.isShown, let words = ComputeBarWords.storage(screen) {
            KitRow(
                title: sidecarText("compute_storage_included"),
                supporting: sidecarText("compute_storage_first"),
                end: onStorage == nil ? .value(words) : .go(words),
                action: onStorage
            )
        }
    }
}

extension ComputeBalanceScreen {
    /// Not once it is known that this person, or this server, has no such list.
    var offersCredits: Bool { creditsShown.body != .notAllowed && creditsShown.body != .unavailable }

    /// Something is set aside for deleted files, or it ran out.
    var hasStorageKept: Bool { storageKeptNanoUsd != 0 || !isStorageFunded }
}

/// Draws again with what the plan sheets know.
private struct ComputePlansFollowing<Content: View>: View {
    @ObservedObject var plans: ComputePlans
    @ViewBuilder let content: (ComputePlansScreen?) -> Content

    var body: some View { content(plans.screen) }
}

/// What still renews beside the plan.
private struct ComputeRenewals: View {
    @ObservedObject var plans: ComputePlans

    var body: some View {
        if let screen = plans.screen {
            ComputeOtherRenewals(screen: screen, controller: plans.controller)
            ComputeManageFailed(screen: screen)
        }
    }
}

/// What is set aside for the last days of files that were deleted, and what
/// stops where it ran out (T7, T35).
struct ComputeStorageKeptRows: View {
    @Environment(\.computePlans) private var plans

    let screen: ComputeBalanceScreen

    var body: some View {
        if 0 < screen.storageKeptNanoUsd {
            KitRow(
                title: sidecarText("compute_storage_reserve"),
                supporting: sidecarText("compute_tier_retention"),
                end: .value(KitMoney.text(nanoUsd: screen.storageKeptNanoUsd, form: .balance)),
                isWhole: true
            )
        }
        if !screen.isStorageFunded {
            KitRow(title: sidecarText("compute_tier_paused"), end: .go(), isWhole: true) {
                plans?.open(SdkSidecarComputeSheetNone, actionId: "storage")
            }
        }
    }
}

// MARK: web search

/// The terms of web search, whole, and Accept while they aren't accepted.
private struct ComputeSearchTerms: View {
    let terms: ComputeBalanceScreen.Terms
    let controller: ComputeBalanceController?

    var body: some View {
        KitSection(title: sidecarText("compute_search_title")) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitPlainText(text: terms.text)
                if let words = ComputeBalanceWords.terms(terms) {
                    KitNote(text: words)
                }
                if terms.stateId == SdkSidecarComputeActionFailed {
                    KitOutcome(
                        terms.errorId == SdkSidecarComputeErrorTermsChanged
                            ? sidecarText("compute_search_terms_changed")
                            : sidecarText("compute_search_accept_failed")
                    )
                }
                if !terms.isCurrent, terms.canAccept {
                    KitButton(
                        action: KitAction(
                            label: sidecarText("compute_search_accept"), isEnabled: controller != nil
                        ) { controller?.accept(terms) },
                        isBusy: terms.stateId == SdkSidecarComputeActionSending
                    )
                }
            }
        }
    }
}

// MARK: a code

private struct ComputeRedeemSheet: View {
    @State private var code = ""

    let redeem: ComputeBalanceScreen.Redeem
    let controller: ComputeBalanceController?
    let onClose: () -> Void

    private var isDone: Bool { redeem.stateId == SdkSidecarComputeActionDone }
    private var isSending: Bool { redeem.stateId == SdkSidecarComputeActionSending }

    var body: some View {
        KitSheet(heading: sidecarText("compute_redeem_code")) {
            KitSection {
                if isDone {
                    KitPlainText(text: ComputeBalanceWords.redeemed(redeem))
                        .onAppear { KitAnnouncement.say(ComputeBalanceWords.redeemed(redeem)) }
                } else {
                    VStack(alignment: .leading, spacing: KitSpace.s) {
                        BurnerField(
                            label: sidecarText("compute_redeem_field"), text: $code, kind: .address,
                            isEnabled: !isSending, onSubmit: send
                        )
                        if redeem.stateId == SdkSidecarComputeActionFailed {
                            KitOutcome(ComputeBalanceWords.redeemError(redeem.errorId))
                        }
                    }
                }
            }
        } foot: {
            if isDone {
                KitButton(
                    action: KitAction(label: String(localized: "Done"), run: onClose), weight: .primary,
                    isFullWidth: true
                )
            } else {
                KitButton(
                    action: KitAction(
                        label: String(localized: "Redeem"), isEnabled: !isBlank && controller != nil, run: send
                    ),
                    weight: .primary,
                    isFullWidth: true,
                    isBusy: isSending
                )
            }
        }
    }

    private var isBlank: Bool { code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // the controller sends it once, however often it is pressed
    private func send() {
        if !isBlank, !isSending {
            controller?.redeem(code)
        }
    }
}
