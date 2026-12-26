//
//  ComputeRefundSheet.swift
//  URnetwork
//
//  Giving what is left of a credit back (DESIGN-UI T7): to the card it was
//  paid with, asked with the amount, or by the store that sold it, on the
//  store's own page. The controller says every amount and what came of it.
//

import SwiftUI
import URnetworkSdk

/// Who gives a credit back. Nil for one that nobody does.
enum ComputeRefundWay: Equatable {
    case card
    case store(ComputeRefundStore)

    init?(_ credit: ComputeBalanceScreen.Credit) {
        switch credit.refundById {
        case SdkSidecarComputeRefundByCard: self = .card
        case SdkSidecarComputeRefundByAppStore: self = .store(.appStore)
        case SdkSidecarComputeRefundByGooglePlay: self = .store(.googlePlay)
        default: return nil
        }
    }

    /// What a tap on the credit's row does: the card's question is the
    /// controller's, and the store's page the app's own.
    func opening(
        _ credit: ComputeBalanceScreen.Credit, acts: ComputeRefundActs?,
        onStore: @escaping (ComputeRefundStore) -> Void
    ) -> () -> Void {
        switch self {
        case .card: return { acts?.openRefund(credit.id) }
        case .store(let store): return { onStore(store) }
        }
    }
}

/// A store that alone gives back what it sold, on whatever device that was.
enum ComputeRefundStore: String, CaseIterable {
    case appStore
    case googlePlay

    var text: String {
        switch self {
        case .appStore: return sidecarText("compute_refund_app_store")
        case .googlePlay: return sidecarText("compute_refund_google_play")
        }
    }

    var label: String {
        switch self {
        case .appStore: return sidecarText("compute_refund_app_store_open")
        case .googlePlay: return sidecarText("compute_refund_google_play_open")
        }
    }

    var page: String {
        switch self {
        case .appStore: return SdkSidecarComputeRefundAppStoreUrl
        case .googlePlay: return SdkSidecarComputeRefundGooglePlayUrl
        }
    }
}

/// What the question asks the controller for.
protocol ComputeRefundActs: AnyObject {
    func openRefund(_ creditId: String)
    func sendRefund(_ revision: String)
    func closeRefund()
}

/// The question as it is drawn in each of its states.
struct ComputeRefundPage {
    /// what came of it, over the amounts
    var notice: String?
    var isFailed = false
    /// the amounts, or once it is done what went back
    var texts: [String] = []
    /// gives it back, nil while nothing can be sent
    var send: KitAction?
    var isSending = false
    /// puts the question away
    let close: KitAction

    /// what a screen reader says as it comes
    let said: String?

    init(_ refund: ComputeBalanceScreen.Refund, acts: ComputeRefundActs?) {
        let amount = KitMoney.text(nanoUsd: refund.nanoUsd, form: .balance)
        let isDone = refund.stateId == SdkSidecarComputeActionDone
        let isUnknown = refund.stateId == SdkSidecarComputeActionUnknown
        let canSend = !isDone && !refund.revision.isEmpty
        isSending = refund.stateId == SdkSidecarComputeActionSending
        isFailed = refund.stateId == SdkSidecarComputeActionFailed
        if isDone {
            texts = [sidecarText("compute_refund_done", amount)]
        } else if isUnknown {
            notice = sidecarText("compute_refund_unknown")
        } else if isFailed {
            notice = Self.failed(refund.errorId)
        }
        if canSend {
            texts = [
                sidecarText("compute_refund_card", amount),
                refund.staysNanoUsd <= 0 ? nil : sidecarText(
                    "compute_refund_stays", KitMoney.text(nanoUsd: refund.staysNanoUsd, form: .balance)
                ),
                refund.afterNanoUsd.map {
                    sidecarText("compute_refund_after", KitMoney.text(nanoUsd: $0, form: .balance))
                },
            ].compactMap { $0 }
            // the one on the screen: the controller refuses an older one
            send = KitAction(
                label: isUnknown ? String(localized: "Try again") : sidecarText("compute_refund_act", amount),
                isEnabled: acts != nil
            ) { acts?.sendRefund(refund.revision) }
        }
        close = KitAction(
            label: isDone || (isFailed && !canSend) ? String(localized: "Done") : String(localized: "Cancel")
        ) { acts?.closeRefund() }
        said = isDone ? texts.first : notice
    }

    private static func failed(_ errorId: String) -> String {
        switch errorId {
        case SdkSidecarComputeErrorOfferChanged: return sidecarText("compute_refund_changed")
        case SdkSidecarComputeErrorNotRefundable: return sidecarText("compute_refund_none")
        case SdkSidecarComputeErrorMayNotRefund: return sidecarText("compute_refund_not_allowed")
        default: return sidecarText("compute_refund_failed")
        }
    }
}

struct ComputeRefundSheet: View {
    let refund: ComputeBalanceScreen.Refund
    let acts: ComputeRefundActs?

    var body: some View {
        let page = ComputeRefundPage(refund, acts: acts)
        KitSheet(heading: sidecarText("compute_refund_title")) {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    if let notice = page.notice {
                        ComputeRefundNotice(text: notice, isFailed: page.isFailed)
                    }
                    ForEach(page.texts, id: \.self) { KitPlainText(text: $0) }
                }
            }
        } foot: {
            if let send = page.send {
                ComputeRefundButtons(cancel: page.close, send: send, isSending: page.isSending)
            } else {
                KitButton(action: page.close, weight: .primary, isFullWidth: true)
            }
        }
        .kitOnChange(of: page.said) {
            if let said = $0 {
                KitAnnouncement.say(said)
            }
        }
    }
}

private struct ComputeRefundNotice: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    let isFailed: Bool

    var body: some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitBodyFont)
            .foregroundColor(isFailed ? KitTone.danger.textColor : themeManager.currentTheme.textColor)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Cancel and the refund. With a keyboard the focus starts on Cancel, so that
/// Return alone gives nothing back.
private struct ComputeRefundButtons: View {
    let cancel: KitAction
    let send: KitAction
    let isSending: Bool

    #if os(macOS)
    @FocusState private var isCancelFocused: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            KitEqualColumns(gap: KitSpace.s) {
                cancelButton
                sendButton
            }
            VStack(spacing: KitSpace.s) {
                sendButton
                cancelButton
            }
        }
        .defaultFocus($isCancelFocused, true)
    }

    private var cancelButton: some View {
        KitButton(action: cancel, isFullWidth: true)
            .focused($isCancelFocused)
            .keyboardShortcut(.cancelAction)
    }

    private var sendButton: some View {
        KitButton(action: send, weight: .primary, isFullWidth: true, isBusy: isSending)
    }
    #else
    var body: some View {
        KitButtonPair(secondary: cancel, primary: send, isBusy: isSending)
    }
    #endif
}

struct ComputeRefundStoreSheet: View {
    @Environment(\.openURL) private var openURL

    let store: ComputeRefundStore
    let onClose: () -> Void

    /// Its one button puts the sheet away and opens the store's page.
    static func action(
        _ store: ComputeRefundStore, onClose: @escaping () -> Void, open: @escaping (URL) -> Void
    ) -> KitAction {
        KitAction(label: store.label) {
            onClose()
            if let url = URL(string: store.page) {
                open(url)
            }
        }
    }

    var body: some View {
        KitSheet(heading: sidecarText("compute_refund")) {
            KitSection {
                KitPlainText(text: store.text)
            }
        } foot: {
            KitButton(
                action: Self.action(store, onClose: onClose) { openURL($0) }, weight: .primary, isFullWidth: true
            )
        }
    }
}
