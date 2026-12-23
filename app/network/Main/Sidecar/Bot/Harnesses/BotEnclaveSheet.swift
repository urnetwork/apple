//
//  BotEnclaveSheet.swift
//  URnetwork
//
//  Creates a remote harness (DESIGN-UI T3): an enclave for the person's
//  agents, with its machine, its seller and the month set aside, then the
//  exact terms the device answered, and the text of what its holder could do,
//  whole, before it starts. No seller is ever chosen for the person.
//

import SwiftUI
import URnetworkSdk

struct BotEnclaveSheet: View {
    @EnvironmentObject private var host: SidecarHost
    @EnvironmentObject private var deviceManager: DeviceManager

    let onClose: () -> Void

    var body: some View {
        // in a personal network its one person is its owner
        let claims = deviceManager.parsedJwt
        let memberId = (claims?.memberId ?? claims?.userId)?.idStr ?? ""
        let networkId = host.ready?.account.networkId ?? ""
        SidecarScreen(open: { BotEnclaveController($0, networkId: networkId, memberId: memberId) }) { screen, controller in
            BotEnclavePage(screen: screen, controller: controller, onClose: onClose)
        }
    }
}

private struct BotEnclavePage: View {
    /// it was open: once the controller has none, the sheet is done
    @State private var wasOpen = false
    @State private var isCloudShown = false

    let screen: BotEnclaveScreen?
    let controller: BotEnclaveController?
    let onClose: () -> Void

    private var isPlans: Bool {
        guard let sheetId = screen?.sheetId else { return false }
        return sheetId != SdkSidecarComputeSheetNone && sheetId != SdkSidecarComputeSheetTask
    }

    var body: some View {
        Group {
            if isPlans {
                plans
            } else {
                launch
            }
        }
        .interactiveDismissDisabled(screen?.canDismiss == false)
        .onChange(of: screen?.sheetId ?? "") { sheetId in
            if sheetId != SdkSidecarComputeSheetNone {
                wasOpen = true
            } else if wasOpen {
                onClose()
            }
        }
        .signedInSheet(isPresented: $isCloudShown) {
            KitSheet(heading: sidecarText("cloud_setup_entry")) {
                BotEnclaveAhead()
            } foot: {
                KitButton(
                    action: KitAction(label: String(localized: "Close")) { isCloudShown = false }, isFullWidth: true
                )
            }
        }
    }

    private var launch: some View {
        KitSheet(heading: sidecarText("cloud_kind_agents_enclave")) {
            if let screen, let launch = screen.launch {
                if launch.stateId == SdkSidecarComputeLaunchStarted {
                    EmptyView()
                } else if let terms = launch.terms {
                    BotEnclaveReview(terms: terms, disclosure: launch.disclosure, controller: controller)
                } else if launch.shown.body == .skeleton {
                    KitSection { KitSkeleton(count: 3) }
                } else if launch.shown.body != .content, screen.sellers.isEmpty {
                    KitSection {
                        KitMessage(
                            text: sidecarText("compute_launch_unread"),
                            action: launch.shown.canRetry
                                ? KitAction(label: String(localized: "Retry")) { controller?.refresh() } : nil,
                            isInCard: true
                        )
                    }
                    BotOwnCloudRow { isCloudShown = true }
                } else {
                    BotEnclaveChoice(screen: screen, launch: launch, controller: controller) { isCloudShown = true }
                }
            } else {
                KitSection { KitSkeleton(count: 3) }
            }
        } foot: {
            BotEnclaveFoot(screen: screen, controller: controller, onClose: close)
        }
    }

    /// What pays for the month where the balance doesn't hold it (T63). The
    /// choice is kept.
    private var plans: some View {
        KitSheet(heading: sidecarText("compute_plans_title")) {
            BotEnclaveAhead()
        } foot: {
            KitButton(action: KitAction(label: sidecarText("bot_run_not_now"), run: close), isFullWidth: true)
        }
    }

    private func close() {
        controller?.dismiss()
        onClose()
    }
}

/// The compute screens' own, which that track draws.
private struct BotEnclaveAhead: View {
    var body: some View {
        KitSection {
            KitMessage(text: sidecarText("sidecar_state_unavailable"), isInCard: true)
        }
    }
}

// MARK: the choice

private struct BotEnclaveChoice: View {
    @State private var search = ""

    let screen: BotEnclaveScreen
    let launch: BotEnclaveScreen.Launch
    let controller: BotEnclaveController?
    let onCloud: () -> Void

    var body: some View {
        if !screen.enclaves.isEmpty {
            KitSection {
                KitGroup {
                    ForEach(screen.enclaves) { enclave in
                        KitRow(
                            title: enclave.name,
                            supporting: enclave.reservedUntil.map {
                                sidecarText(
                                    "compute_tier_reserved", $0.formatted(date: .abbreviated, time: .omitted),
                                    BotEnclaveWords.money(enclave.reserveLeftNanoUsd)
                                )
                            },
                            end: enclave.isRunning
                                ? .value(sidecarText("programs_section_running")) : .choice(isChosen: enclave.isChosen),
                            isWhole: true,
                            action: enclave.isRunning ? nil : {
                                controller?.choose(enclaveId: enclave.isChosen ? "" : enclave.id)
                            }
                        )
                    }
                }
            }
        }
        if launch.restartId.isEmpty {
            KitSection {
                BotAnswerField(label: sidecarText("compute_launch_name"), held: launch.name) {
                    controller?.setName($0)
                }
            }
            if 1 < screen.shapes.count {
                KitSection(title: sidecarText("compute_launch_machine")) {
                    KitChoice(
                        label: sidecarText("compute_launch_machine"),
                        options: screen.shapes.map { KitOption(id: $0, label: $0) },
                        selected: launch.shape,
                        onSelect: { controller?.setShape($0) }
                    )
                }
            }
            if 0 < launch.shapeMoreNanoUsd {
                KitNote(text: sidecarText("compute_tier_more", BotEnclaveWords.money(launch.shapeMoreNanoUsd)))
            }
        }
        KitSection(title: KitRules.facts([sidecarText("compute_launch_sellers"), launch.shape])) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                sellers
            }
        }
        if !screen.sellers.contains(where: { !$0.cloud.isEmpty }) {
            BotOwnCloudRow(onOpen: onCloud)
        }
        if 0 < launch.reserveNanoUsd || !launch.provider.isEmpty {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("compute_launch_reserve"),
                        supporting: launch.reserveNanoUsd == 0 ? nil : sidecarText(
                            "compute_tier_reserve", BotEnclaveWords.money(launch.reserveNanoUsd)
                        ),
                        end: .toggle(isOn: launch.isReserved) { controller?.setReserved($0) },
                        isWhole: true
                    )
                }
                KitNote(text: sidecarText("compute_tier_return"))
            }
        }
    }

    @ViewBuilder
    private var sellers: some View {
        if launch.isLarge || !launch.search.isEmpty || !search.isEmpty {
            KitSearch(text: $search, label: sidecarText("compute_sellers_search"))
                .onChange(of: search) { controller?.search($0) }
        }
        if screen.sellers.isEmpty {
            KitMessage(text: sidecarText("compute_launch_no_sellers"), isInCard: true)
        } else {
            LazyVStack(spacing: 0) {
                KitRows(rows: screen.sellers) { seller in
                    KitRow(
                        title: seller.cloud.isEmpty
                            ? seller.provider : KitRules.facts([seller.label, seller.cloudHolder]) ?? "",
                        supporting: BotEnclaveWords.seller(seller),
                        end: seller.cloud.isEmpty ? .choice(isChosen: seller.isChosen) : .go(),
                        isWhole: true
                    ) {
                        if seller.cloud.isEmpty {
                            controller?.choose(seller)
                        } else {
                            onCloud()
                        }
                    }
                }
            }
        }
        if screen.sellers.count < launch.sellerCount {
            KitButton(
                action: KitAction(label: sidecarText("compute_sellers_more")) { controller?.showMoreSellers() },
                weight: .text
            )
        }
    }
}

/// A cloud account of the person's own, which has its own setup.
private struct BotOwnCloudRow: View {
    let onOpen: () -> Void

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(title: sidecarText("cloud_setup_entry"), end: .go(), action: onOpen)
            }
        }
    }
}

// MARK: the terms

/// The terms the device answered. The button starts these and nothing else.
private struct BotEnclaveReview: View {
    let terms: BotEnclaveScreen.Terms
    let disclosure: BotEnclaveScreen.Disclosure?
    let controller: BotEnclaveController?

    var body: some View {
        KitSection {
            KitGroup {
                KitFacts(facts: BotEnclaveWords.facts(terms))
            }
            if !terms.regionClaim.isEmpty {
                KitNote(text: sidecarText("compute_holder_claim", terms.regionClaim))
            }
            KitNote(text: BotEnclaveWords.holder(terms.provider))
        }
        if let disclosure {
            KitSection(title: sidecarText("support_notice_version", disclosure.id, String(disclosure.version))) {
                lines([disclosure.label, disclosure.asks, disclosure.summary])
            }
            if !disclosure.exposed.isEmpty {
                KitSection(title: sidecarText("bot_run_exposed")) {
                    lines(disclosure.exposed)
                }
            }
            if !disclosure.privateLines.isEmpty {
                KitSection(title: sidecarText("bot_run_private")) {
                    lines(disclosure.privateLines)
                }
            }
            Color.clear
                .frame(height: 0)
                .accessibilityHidden(true)
                .task(id: "\(disclosure.id) \(disclosure.version)") { controller?.shown(disclosure) }
        }
    }

    private func lines(_ lines: [String]) -> some View {
        KitGroup {
            ForEach(Array(lines.filter { !$0.isEmpty }.enumerated()), id: \.offset) { _, line in
                KitCardText(text: line, isLarge: true)
            }
        }
    }
}

/// What came of it, why the button is off, and the one button.
private struct BotEnclaveFoot: View {
    let screen: BotEnclaveScreen?
    let controller: BotEnclaveController?
    let onClose: () -> Void

    var body: some View {
        let button = screen?.button ?? .init()
        let isStarted = screen?.launch?.stateId == SdkSidecarComputeLaunchStarted
        VStack(spacing: KitSpace.s) {
            if let status = BotEnclaveWords.status(screen?.launch) {
                KitPlainText(text: status)
                    .onAppear { KitAnnouncement.say(status) }
            }
            if !button.actId.isEmpty, !button.isReady, !button.isBusy,
               let reason = BotEnclaveWords.reason(button.reasonId) {
                KitNote(text: reason)
            }
            if !button.actId.isEmpty {
                KitButton(
                    action: KitAction(
                        label: BotEnclaveWords.act(button.actId), isEnabled: button.isReady && controller != nil
                    ) { controller?.proceed(button) },
                    weight: .primary,
                    isFullWidth: true,
                    isBusy: button.isBusy
                )
            }
            KitButton(
                action: KitAction(
                    label: isStarted ? String(localized: "Done") : sidecarText("bot_run_not_now"), run: onClose
                ),
                weight: .text
            )
        }
    }
}

enum BotEnclaveWords {
    /// The operator that has a disclosure of its own.
    private static let cathedral = "cathedral"

    /// What a person pays is shown to the last digit.
    static func money(_ nanoUsd: Int64) -> String {
        KitMoney.text(nanoUsd: nanoUsd, form: .exact)
    }

    static func hour(_ nanoUsd: Int64) -> String {
        sidecarText("compute_tier_per_hour", money(nanoUsd))
    }

    static func seller(_ seller: BotEnclaveScreen.Seller) -> String? {
        KitRules.facts([
            hour(seller.hourNanoUsd),
            seller.moreNanoUsd == 0 ? nil : sidecarText("compute_tier_more", money(seller.moreNanoUsd)),
            seller.regionClaim.isEmpty ? nil : sidecarText("compute_holder_claim", seller.regionClaim),
            seller.cloud.isEmpty ? holder(seller.provider) : cloud(seller.cloudLineId),
        ])
    }

    /// What whoever holds the machine could do.
    static func holder(_ provider: String) -> String {
        provider == cathedral ? sidecarText("compute_holder_cathedral") : sidecarText("compute_holder_notice")
    }

    private static func cloud(_ lineId: String) -> String {
        switch lineId {
        case SdkSidecarComputeCloudChecked: return sidecarText("compute_cloud_checked")
        case SdkSidecarComputeCloudPartlyChecked: return sidecarText("compute_cloud_partly_checked")
        default: return sidecarText("cloud_region_holder")
        }
    }

    static func facts(_ terms: BotEnclaveScreen.Terms) -> [KitFact] {
        var facts = [
            KitFact(label: sidecarText("compute_launch_name"), value: terms.name),
            KitFact(label: sidecarText("compute_launch_machine"), value: terms.shape),
            KitFact(label: sidecarText("compute_launch_sellers"), value: KitRules.facts([
                terms.provider, terms.label, terms.provider == cathedral ? nil : sidecarText("models_holder"),
            ]) ?? ""),
            KitFact(label: sidecarText("compute_launch_price"), value: hour(terms.hourNanoUsd)),
        ]
        if terms.isReserved {
            facts.append(KitFact(label: sidecarText("compute_launch_reserve"), value: money(terms.reserveNanoUsd)))
        }
        return facts
    }

    static func act(_ actId: String) -> String {
        switch actId {
        case SdkSidecarComputeActRetry: return String(localized: "Retry")
        case SdkSidecarComputeActAcknowledge: return sidecarText("bot_run_understand")
        case SdkSidecarComputeActStart: return sidecarText("settings_calendar_start")
        default: return String(localized: "Continue")
        }
    }

    static func reason(_ reasonId: String) -> String? {
        switch reasonId {
        case SdkSidecarComputeReasonNameNeeded: return sidecarText("compute_launch_name_needed")
        case SdkSidecarComputeReasonChooseSeller: return sidecarText("compute_launch_seller")
        case SdkSidecarComputeReasonNoSellers: return sidecarText("compute_launch_no_sellers")
        case SdkSidecarComputeReasonDisclosure: return sidecarText("compute_launch_read_first")
        case SdkSidecarComputeReasonMayNotBuy: return sidecarText("compute_may_not_buy")
        case SdkSidecarComputeReasonSalesClosed, SdkSidecarComputeReasonNoCredits:
            return sidecarText("compute_sales_closed")
        default: return nil
        }
    }

    static func status(_ launch: BotEnclaveScreen.Launch?) -> String? {
        guard let launch else { return nil }
        if launch.stateId == SdkSidecarComputeLaunchStarted {
            return sidecarText("compute_launch_started", launch.name)
        }
        switch launch.errorId {
        case SdkSidecarComputeErrorNone: return nil
        case SdkSidecarComputeErrorTermsChanged: return sidecarText("compute_launch_changed")
        case SdkSidecarComputeErrorOffline: return sidecarText("compute_pay_offline")
        case SdkSidecarComputeErrorBusy: return sidecarText("compute_redeem_rate_limited")
        case SdkSidecarComputeErrorMayNotBuy: return sidecarText("compute_may_not_buy")
        case SdkSidecarComputeErrorSalesClosed: return sidecarText("compute_sales_closed")
        default: return sidecarText("compute_launch_failed")
        }
    }
}
