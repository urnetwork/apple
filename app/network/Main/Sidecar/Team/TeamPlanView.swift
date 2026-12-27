//
//  TeamPlanView.swift
//  URnetwork
//
//  The Team plan (DESIGN-UI A4): what it adds, the ways to pay for it, what
//  the person should know first, and the one button. Once the plan is on, the
//  same page has the Team's seats and who bills them (TeamSeatsView).
//

import SwiftUI
import URnetworkSdk

struct TeamPlanView: View {
    let open: SidecarAccountOpen

    @EnvironmentObject private var deviceManager: DeviceManager
    @EnvironmentObject private var balance: SubscriptionBalanceViewModel
    @ObservedObject private var storeTest = StoreTestBuild.shared

    var body: some View {
        let isBeta = storeTest.isOn
        let guestId = ComputePlans.guestId(claim: deviceManager.parsedJwt?.guestMode, balance: balance)
        // the same controller after a resize: a payment goes on. Another once the
        // store said that this is a test build, which sells nothing
        SidecarScreen(
            pageId: AnyHashable([AnyHashable(TeamRoute.plan), AnyHashable(isBeta)]),
            on: .signIn { TeamPlanController($0, isBeta: isBeta, guestId: guestId) }
        ) { screen, controller in
            TeamPlanPage(screen: screen ?? TeamPlanScreen(), controller: controller)
                .modifier(TeamPlanHandoffs(
                    handoffs: screen?.handoffs ?? [], isPlanOn: screen?.isPlanOn == true, guestId: guestId,
                    controller: controller, openMove: { open(.storage(.moveTo(.team))) }
                ))
        }
        .id(isBeta)
    }
}

/// Does what the controller asks of the store, the browser and the sign-in.
private struct TeamPlanHandoffs: ViewModifier {
    @Environment(\.openURL) private var openURL
    @Environment(\.sidecarSignIn) private var signIn
    @EnvironmentObject private var balance: SubscriptionBalanceViewModel
    @EnvironmentObject private var connect: ConnectViewModel
    @EnvironmentObject private var host: SidecarHost

    let handoffs: [ComputePlansScreen.Handoff]
    let isPlanOn: Bool
    let guestId: String
    let controller: TeamPlanController?
    /// a Team's storage lies with us: the page that moves the person's there
    let openMove: () -> Void

    /// that page is open over this one
    @State private var isAtMove = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                controller?.setGuest(guestId)
                if isAtMove {
                    // back from it, where the settings may have moved
                    isAtMove = false
                    controller?.refresh()
                }
                run(handoffs)
            }
            .kitOnChange(of: handoffs.map(\.id)) { _ in run(handoffs) }
            // a guest who added a sign-in can go on
            .onChange(of: guestId) { controller?.setGuest($0) }
            .onChange(of: isPlanOn) { isOn in
                if isOn {
                    // the rest of the app learns of the plan
                    Task { await balance.fetchSubscriptionBalance() }
                    if host.state.isTeamUnpaid {
                        // what was refused for as long as nobody had paid
                        host.retry()
                    }
                }
            }
    }

    private func run(_ handoffs: [ComputePlansScreen.Handoff]) {
        guard let controller else { return }
        for handoff in handoffs where controller.take(handoff.id) {
            if handoff.kindId == SdkSidecarComputeHandoffAddSignIn {
                // answered by who the person is after it
                signIn?.addSignIn()
                continue
            }
            if handoff.kindId == SdkSidecarTeamHandoffOpenMove {
                // answered by where the storage is after it
                isAtMove = true
                openMove()
                continue
            }
            let work = ComputeHandoffs(
                target: controller, store: controller.store, productIds: TeamPlanController.productIds,
                app: .init(openURL: openURL, balance: balance, connect: connect)
            )
            // each on its own: the store's sheet may stay open for long
            Task { await work.run(handoff) }
        }
    }
}

private struct TeamPlanPage: View {
    let screen: TeamPlanScreen
    let controller: TeamPlanController?

    var body: some View {
        KitScreen(title: screen.isPlanOn ? sidecarText("team_billing") : sidecarText("team_plan_info")) {
            KitRead(
                shown: screen.shown,
                words: TeamWords.read(screen.shown, failed: sidecarText("team_plan_failed")),
                skeletonCount: 5,
                onRetry: { controller?.refresh() }
            ) {
                if screen.isPlanOn {
                    TeamSeatsView(screen: screen, controller: controller)
                } else {
                    TeamPlanAbout(isTeam: screen.isTeam, isComing: isComing, isStorageOwn: isStorageOwn)
                }
                if screen.isUnsettled {
                    TeamPlanUnsettled(screen: screen, controller: controller)
                } else {
                    TeamPlanOffer(screen: screen, controller: controller)
                }
                if screen.manageStateId == SdkSidecarComputeActionFailed {
                    KitSection { KitNote(text: sidecarText("compute_manage_failed")) }
                }
                KitRequestEnd()
            }
        }
        .kitFoot(isShown: screen.shown.body == .content && isFootShown, request: asked) {
            TeamPlanFoot(screen: screen, controller: controller)
        }
        .sidecarSheet(
            screen.change.isOnSheet ? screen.change : nil, id: { "\($0.seats)" }, onClose: { controller?.closeChange() }
        ) { change in
            TeamSeatsSheet(change: change, usedSeats: screen.seats?.used ?? 0, controller: controller)
        }
    }

    /// No store sells it yet: there is no price and no button.
    private var isComing: Bool { screen.button.reasonId == SdkSidecarTeamReasonComingSoon }

    /// The person's storage is on their own devices, and can't be moved yet.
    private var isStorageOwn: Bool {
        screen.button.actId.isEmpty && screen.button.reasonId == SdkSidecarComputeReasonOwnStorage
    }

    private var isFootShown: Bool {
        !screen.button.actId.isEmpty || !screen.purchase.stateId.isEmpty
            || (!screen.isPlanOn && !isComing && !isStorageOwn && TeamPlanWords.reason(screen.button.reasonId) != nil)
    }

    /// All that the press agrees to, which has to have been on the screen.
    private var asked: AnyHashable? {
        guard screen.isOffer else { return nil }
        return AnyHashable(
            [screen.button.offerId, TeamPlanWords.button(screen.button, termId: screen.termId)]
                + screen.notes.compactMap(TeamPlanWords.note)
        )
    }
}

/// What the plan adds to a network.
private struct TeamPlanAbout: View {
    let isTeam: Bool
    let isComing: Bool
    /// it says why nothing is sold, and nothing of making a Team
    let isStorageOwn: Bool

    var body: some View {
        KitSection(title: isComing ? sidecarText("coming_soon") : nil) {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                if isStorageOwn {
                    KitPlainText(text: sidecarText("plan_own_storage"))
                }
                if isTeam {
                    KitPlainText(text: sidecarText("team_plan_none"))
                } else if !isStorageOwn {
                    KitPlainText(text: sidecarText("team_create_features"))
                    KitPlainText(text: sidecarText("team_create_continuity"))
                }
            }
        }
    }
}

/// The ways to pay, how many seats, and what to know before the payment.
private struct TeamPlanOffer: View {
    let screen: TeamPlanScreen
    let controller: TeamPlanController?

    var body: some View {
        if !screen.terms.isEmpty {
            KitSection(title: screen.isPlanOn ? sidecarText("team_seats_add") : nil) {
                KitGroup {
                    ForEach(screen.terms) { term in
                        KitRow(
                            title: TeamPlanWords.term(term.id),
                            supporting: TeamPlanWords.price(term, isFurther: screen.isPlanOn),
                            end: .choice(isChosen: term.isChosen),
                            isEnabled: !screen.isBuying && controller != nil,
                            isWhole: true,
                            action: { controller?.choose(term) }
                        )
                    }
                    if screen.buySeatsLeast < screen.buySeatsMost {
                        TeamSeatsStepper(
                            seats: screen.buySeats, range: screen.buySeatsLeast...screen.buySeatsMost,
                            isEnabled: !screen.isBuying && controller != nil
                        ) { controller?.setSeats($0) }
                    }
                }
            }
            if 0 < screen.seatStorageByteCount {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("plan_storage_seat", sidecarSize(screen.seatStorageByteCount)),
                            supporting: [
                                TeamPlanWords.storage(screen.storageByteCount), sidecarText("plan_storage_beyond"),
                            ].compactMap { $0 }.joined(separator: "\n"),
                            isWhole: true
                        )
                    }
                }
            }
        }
        if !screen.notes.isEmpty {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    ForEach(screen.notes) { note in
                        if let words = TeamPlanWords.note(note) {
                            KitPlainText(text: words)
                        }
                    }
                }
            }
            ForEach(screen.notes.filter(\.isEndedByPerson)) { note in
                KitSection {
                    KitGroup {
                        let row = ComputePlanWords.opening(note.marketId) { controller?.manageRenewal(note.marketId) }
                        KitRow(
                            title: String(localized: "Pro"), supporting: TeamPlanWords.market(note.marketId),
                            end: row.end, isWhole: true, action: row.action
                        )
                    }
                }
            }
        }
    }
}

/// A payment that took money, or may have, and did not go through: who can
/// help, and paying a second time, which only the person asks for.
private struct TeamPlanUnsettled: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let screen: TeamPlanScreen
    let controller: TeamPlanController?

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(title: String(localized: "Support"), end: .go()) {
                    deepLinkRouter.open(.place(.support([])))
                }
                if screen.purchase.moneyMovedId == SdkSidecarComputeMoneyUnknown {
                    KitRow(
                        title: sidecarText("compute_pay_again"), supporting: sidecarText("compute_pay_again_note"),
                        end: .go(), isWhole: true
                    ) { controller?.payAgain(screen.purchase) }
                }
            }
        }
    }
}

/// What is said of the payment, why nothing is sold, and the one button.
private struct TeamPlanFoot: View {
    @State private var isCopied = false

    let screen: TeamPlanScreen
    let controller: TeamPlanController?

    var body: some View {
        let button = screen.button
        VStack(spacing: KitSpace.s) {
            ComputeSaid(said: TeamPlanWords.said(screen), isPageOpen: false)
            if screen.isOffer, !TeamPlanWords.isTold(screen) {
                KitNote(text: sidecarText("team_change_not_shown"))
            }
            if button.actId.isEmpty, !screen.isPlanOn, let reason = TeamPlanWords.reason(button.reasonId) {
                KitNote(text: reason)
            }
            if button.actId == SdkSidecarTeamActMove {
                // the storage moves before anything is paid
                KitNote(text: sidecarText("team_storage_first"))
            }
            if button.signsInFirst {
                // why a guest is asked for a sign-in, before the press that asks
                KitNote(text: sidecarText("compute_pay_guest"))
            }
            if screen.purchase.moneyMovedId == SdkSidecarComputeMoneyYes, button.actId == SdkSidecarComputeActCheck {
                KitNote(text: sidecarText("compute_pay_no_second_charge"))
            }
            if !button.actId.isEmpty {
                KitButton(
                    action: KitAction(
                        label: TeamPlanWords.button(button, termId: screen.termId),
                        isEnabled: button.isReady && controller != nil
                            && (!screen.isOffer || TeamPlanWords.isTold(screen)),
                        // the notes say what the payment ends and what can't be undone
                        needsAll: screen.isOffer
                    ) { controller?.proceed(button) },
                    weight: button.actId == SdkSidecarComputeActCheck ? .secondary : .primary,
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
                KitButton(
                    action: KitAction(label: String(localized: "Not now")) { controller?.cancelPurchase() },
                    weight: .text
                )
            }
        }
        .kitOnChange(of: screen.purchase.url) { _ in isCopied = false }
    }
}
