//
//  ComputePlanSheet.swift
//  URnetwork
//
//  T63 to T67 on one sheet over the signed-in app. Its foot has what is said
//  of the payment, why the button is off, and the button, so a price and a
//  refusal are always beside the press that they are about.
//

import SwiftUI
import URnetworkSdk

/// Shows the sheet that the controller has open, over what is in front: the
/// app, or a sheet of it that has these sheets too.
struct ComputePlansPresenting: ViewModifier {
    @ObservedObject var plans: ComputePlans

    let urApiService: UrApiServiceProtocol
    var isOverSheet = false

    @State private var id = UUID()

    func body(content: Content) -> some View {
        content.sidecarSheet(
            plans.screen.flatMap { $0.sheetId.isEmpty || !plans.opens(over: isOverSheet ? id : nil) ? nil : $0 },
            id: { $0.sheetId },
            onClose: { plans.controller?.dismiss() }
        ) { screen in
            ComputePlanSheet(screen: screen, enclaveWhy: plans.enclaveWhy, controller: plans.controller)
                .environment(\.computePlans, plans)
                .interactiveDismissDisabled(!screen.canDismiss)
                .modifier(ComputeSigningIn(plans: plans, urApiService: urApiService))
        }
        // pay as you go asks on a page of its own, with none of the sheets open
        .modifier(ComputeSigningIn(
            plans: plans, urApiService: urApiService,
            isInFront: plans.screen?.sheetId.isEmpty != false && plans.opens(over: isOverSheet ? id : nil)
        ))
        .onAppear {
            if isOverSheet { plans.sheetOpened(id) }
        }
        .onDisappear {
            if isOverSheet { plans.sheetClosed(id) }
        }
    }
}

/// The sign-in that what was pressed waits for: one that a guest adds, or the
/// account's own.
private struct ComputeSigningIn: ViewModifier {
    @EnvironmentObject private var deviceManager: DeviceManager
    @ObservedObject var plans: ComputePlans

    let urApiService: UrApiServiceProtocol
    var isInFront = true

    func body(content: Content) -> some View {
        content
            .signedInSheet(
                isPresented: isPresented(SdkSidecarComputeHandoffAddSignIn), onDismiss: { plans.signInEnded() }
            ) {
                GuestConversionSheet(urApiService: urApiService) {
                    plans.signInAdded()
                }
                #if os(macOS)
                .frame(minWidth: KitSpace.dialogWide, minHeight: 620)
                #endif
            }
            .signedInSheet(
                isPresented: isPresented(SdkSidecarComputeHandoffAccountSignIn), onDismiss: { plans.signInEnded() }
            ) {
                if let api = deviceManager.api {
                    AccountSignInSheet(
                        api: api, why: plans.signIn?.why ?? "", kept: { plans.signInAdded() },
                        dismiss: { plans.closeSignIn() }
                    )
                }
            }
    }

    private func isPresented(_ kindId: String) -> Binding<Bool> {
        Binding(
            get: { isInFront && plans.signIn?.kindId == kindId && plans.signIn?.isShown == true },
            set: { isShown in
                if !isShown { plans.closeSignIn() }
            }
        )
    }
}

struct ComputePlanSheet: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let screen: ComputePlansScreen
    /// why it opened for an enclave, where a tap elsewhere wasn't enough
    var enclaveWhy: String?
    let controller: ComputePlansController?

    var body: some View {
        if screen.launch?.needsTiers == true {
            // the enclave goes on by itself once the page is accepted
            ModelTiersSheet { controller?.cancelStart() }
        } else {
            KitSheet(heading: ComputePlanWords.title(screen), request: screen.launch.flatMap(ComputePlanWords.asked)) {
                if let enclaveWhy, let launch = screen.launch, launch.stateId != SdkSidecarComputeLaunchStarted {
                    KitPageNote(enclaveWhy)
                }
                ComputePlanBody(screen: screen, controller: controller, onCloud: openCloud, onPaygo: openPaygo)
            } foot: {
                ComputePlanFoot(screen: screen, controller: controller)
            }
        }
    }

    /// The setup in the person's own cloud account, which is a page of its
    /// own.
    private func openCloud() {
        let purposeId = screen.launch?.isIndexer == true ? SdkSidecarCloudForIndexer : SdkSidecarCloudForAgents
        controller?.dismiss()
        deepLinkRouter.open(.place(.account([
            .sidecar(.cloud(.setup(purposeId: purposeId, machineId: ""))),
        ])))
    }

    /// Pay as you go's own page, where its limit is raised.
    private func openPaygo() {
        controller?.dismiss()
        deepLinkRouter.open(.place(.account([.sidecar(.computeBalance(.paygo))])))
    }
}

/// A sheet's inside, without its foot.
struct ComputePlanBody: View {
    let screen: ComputePlansScreen
    let controller: ComputePlansController?
    let onCloud: () -> Void
    let onPaygo: () -> Void

    var body: some View {
        if let storage = screen.storage, !screen.isPaymentOnly {
            ComputeStorageCost(storage: storage)
        }
        if let launch = screen.launch {
            ComputeEnclaveView(screen: screen, launch: launch, controller: controller, onCloud: onCloud)
        } else if screen.isPaymentOnly || screen.isUnsettled {
            ComputePayment(screen: screen, controller: controller)
        } else if isDone, let balance = screen.purchase.balanceNanoUsd {
            // credit came: the balance as it is now, where the amount to buy was
            KitSection {
                KitGroup { ComputeBalanceNow(nanoUsd: balance) }
            }
        } else if screen.plans.isEmpty {
            unread
        } else {
            if screen.hasPageLeft {
                KitPageNote(sidecarText("compute_pay_left_page"))
            }
            sheet
        }
        if isDone {
            ComputeOtherRenewals(screen: screen, controller: controller)
        }
        ComputeManageFailed(screen: screen)
        if screen.raisesCap, screen.canBuy, !screen.isPaymentOnly {
            // pay as you go reached its limit
            KitSection {
                KitGroup {
                    KitRow(title: sidecarText("compute_paygo_raise"), end: .go(), isWhole: true, action: onPaygo)
                }
            }
        }
    }

    private var isDone: Bool { screen.purchase.stateId == SdkSidecarComputePurchaseDone }

    @ViewBuilder
    private var unread: some View {
        if screen.shown.body == .skeleton {
            KitSection { KitSkeleton(count: 3) }
        } else if screen.isReadFailureShown {
            KitSection {
                KitMessage(
                    text: sidecarText("compute_plans_failed"),
                    action: screen.shown.canRetry
                        ? KitAction(label: String(localized: "Retry")) { controller?.refresh() } : nil,
                    isInCard: true
                )
            }
        }
    }

    @ViewBuilder
    private var sheet: some View {
        switch screen.sheetId {
        case SdkSidecarComputeSheetPlans:
            ComputePlanChoice(screen: screen, controller: controller)
        case SdkSidecarComputeSheetUpgrade:
            ComputePlanUpgrade(screen: screen, controller: controller)
        case SdkSidecarComputeSheetCredits:
            ComputeCredits(screen: screen, controller: controller)
        case SdkSidecarComputeSheetRenewal:
            ComputePlanInForce(screen: screen, controller: controller)
        case SdkSidecarComputeSheetRequest:
            ComputePlanRequest(screen: screen)
        default:
            EmptyView()
        }
    }
}

extension ComputePlansScreen {
    /// A payment took money, or may have, and did not go through: nothing is
    /// sold beside it.
    var isUnsettled: Bool {
        button.actId == SdkSidecarComputeActCheck && purchase.stateId == SdkSidecarComputePurchaseFailed
    }

    /// Whether the plans' read is told as failed. Once money moved, or may
    /// have, the payment is what is told.
    var isReadFailureShown: Bool {
        shown.body != .skeleton && shown.body != .content
            && (purchase.moneyMovedId.isEmpty || purchase.moneyMovedId == SdkSidecarComputeMoneyNo)
    }

    /// Nothing is left to decide on the sheet.
    var isSettled: Bool {
        switch purchase.stateId {
        case SdkSidecarComputePurchaseDone, SdkSidecarComputePurchaseCrediting, SdkSidecarComputePurchaseStorePending:
            return true
        default:
            return requestStateId == SdkSidecarComputeRequestSent || sheetId == SdkSidecarComputeSheetStorage
                || launch?.stateId == SdkSidecarComputeLaunchStarted
        }
    }
}

// MARK: the foot

/// What is said of the payment, why the button is off, and the one button.
struct ComputePlanFoot: View {
    @State private var isCopied = false

    let screen: ComputePlansScreen
    let controller: ComputePlansController?

    var body: some View {
        let button = screen.button
        VStack(spacing: KitSpace.s) {
            ComputeSaid(said: ComputePlanWords.said(screen), isPageOpen: screen.purchase.isPageOpen)
            if let remedy = screen.launch.flatMap(ComputePlanWords.remedy) {
                KitButton(
                    action: KitAction(label: remedy.label, isEnabled: controller != nil) {
                        controller?.open(remedy.sheetId, actionId: "enclave")
                    },
                    weight: .text
                )
            }
            // right over the button, however long the terms are
            if let readersId = screen.launch?.terms?.mailReadersId, !readersId.isEmpty {
                IndexerReadersWarning(readersId: readersId)
                KitPlainNote(text: sidecarText("burner_indexer_receives_now"))
            }
            // that there is no seller stands in the place of the list
            if !button.actId.isEmpty, !button.isReady, !button.isBusy, button.reasonId != screen.launch?.sellersReasonId,
               let reason = ComputePlanWords.reason(button.reasonId) {
                KitNote(text: reason)
            }
            if button.actId == SdkSidecarComputeActPlan, let plan = screen.takesOver {
                KitNote(text: ComputePlanWords.takesOver(plan))
            }
            if button.chargesNow {
                KitNote(text: sidecarText("compute_tier_charge_now"))
            }
            if button.signsInFirst {
                // why a guest is asked for a sign-in, before the press that asks
                KitNote(text: sidecarText("compute_pay_guest"))
            }
            if button.signsInToAccountFirst, button.actId != SdkSidecarComputeActAccountSignIn {
                KitNote(text: sidecarText("compute_buy_sign_in"))
            }
            if button.actId == SdkSidecarComputeActCheck {
                check
            } else {
                if !screen.purchase.otherChoiceId.isEmpty {
                    checkFailed
                }
                actions
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        let button = screen.button
        if !button.actId.isEmpty {
            KitButton(
                action: KitAction(
                    label: ComputePlanWords.button(button, sheetId: screen.sheetId),
                    isEnabled: button.isReady && controller != nil,
                    // an enclave's terms, and who could read what runs there
                    needsAll: true
                ) { controller?.proceed(button) },
                weight: .primary,
                isFullWidth: true,
                isBusy: button.isBusy
            )
        }
        if !screen.purchase.url.isEmpty {
            KitButton(
                action: KitAction(label: isCopied ? String(localized: "Copied") : String(localized: "Copy link")) {
                    KitCopy.copy(screen.purchase.url)
                    isCopied = true
                },
                weight: .text
            )
        }
        KitButton(
            action: KitAction(label: screen.isSettled ? String(localized: "Done") : String(localized: "Not now")) {
                controller?.dismiss()
            },
            weight: .text
        )
    }

    /// Why the last look at a payment didn't answer.
    @ViewBuilder
    private var checkFailed: some View {
        if !screen.purchase.checkErrorId.isEmpty {
            KitNote(
                text: ComputePlanWords.error(screen.purchase.checkErrorId) ?? sidecarText("compute_pay_check_failed")
            )
        }
    }

    /// After a payment that is not confirmed yet nothing is left to do here,
    /// so Done leads, and looking again only reads.
    @ViewBuilder
    private var check: some View {
        let button = screen.button
        if screen.purchase.moneyMovedId == SdkSidecarComputeMoneyYes {
            KitNote(text: sidecarText("compute_pay_no_second_charge"))
        }
        checkFailed
        KitButton(
            action: KitAction(label: String(localized: "Done")) { controller?.dismiss() },
            weight: .primary,
            isFullWidth: true
        )
        KitButton(
            action: KitAction(
                label: sidecarText("compute_pay_check"), isEnabled: button.isReady && controller != nil
            ) { controller?.proceed(button) },
            weight: .text,
            isBusy: button.isBusy
        )
    }
}

/// Said aloud too, once each time that it changes.
struct ComputeSaid: View {
    let said: ComputePlanWords.Said
    let isPageOpen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            if let money = said.money {
                KitPlainText(text: money)
            }
            if let why = said.why {
                // a page that still takes money is told as plainly as what came
                if said.money == nil || isPageOpen {
                    KitPlainText(text: why)
                } else {
                    KitNote(text: why)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .onAppear { announce(said) }
        .onChange(of: said) { announce($0) }
    }

    private func announce(_ said: ComputePlanWords.Said) {
        let words = [said.money, said.why].compactMap { $0 }
        if !words.isEmpty {
            KitAnnouncement.say(words.joined(separator: " "))
        }
    }
}
