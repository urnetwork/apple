//
//  ComputePaygoView.swift
//  URnetwork
//
//  Pay as you go over the compute balance (DESIGN-UI T7): how it stands, its
//  limits, and what this build may do about it. It is turned on on the card
//  company's page, with the limits asked here first, and off by a question.
//

import SwiftUI
import URnetworkSdk

struct ComputePaygoView: View {
    @Environment(\.computePlans) private var plans

    var body: some View {
        if let plans {
            ComputePaygoFollowing(plans: plans)
        } else {
            KitScreen(title: sidecarText("compute_tier_paygo")) {}
        }
    }
}

private struct ComputePaygoFollowing: View {
    @ObservedObject var plans: ComputePlans

    /// the limits as the person typed them, while they are asked
    @State private var typed: [String: String] = [:]
    @State private var isOnScreen = false

    private struct Visit: Equatable {
        let controllerId: ObjectIdentifier?
        let isOpen: Bool
        let isOnScreen: Bool
    }

    #if os(iOS)
    private static let didBecomeActive = UIApplication.didBecomeActiveNotification
    #else
    private static let didBecomeActive = NSApplication.didBecomeActiveNotification
    #endif

    var body: some View {
        let controller = plans.controller
        let held = plans.screen?.paygo ?? .init()
        // what an earlier visit read isn't how it stands
        let paygo = held.isOpen ? held : .init()
        let page = ComputePaygoPage(paygo, acts: controller)
        KitScreen(title: sidecarText("compute_tier_paygo")) {
            KitSection {
                KitRead(
                    shown: paygo.shown, words: .init(empty: "", failed: sidecarText("compute_balance_unread")),
                    skeletonCount: 3, isInCard: true, onRetry: { controller?.refresh() }
                ) {
                    ComputePaygoStanding(page: page)
                }
            }
            if paygo.shown.body == .content, page.state != nil {
                ComputePaygoChanges(page: page)
            }
        }
        .sidecarSheet(
            ComputePaygoQuestion(paygo, acts: controller),
            // with its state: one that was put away as it was sent shows again
            // with what came of it
            id: { _ in paygo.ask.kindId + " " + paygo.ask.stateId },
            onClose: { controller?.askPaygo("") }
        ) {
            ComputePaygoSheet(question: $0, typed: $typed) { controller?.setPaygoLimit($0, $1) }
        }
        .kitOnChange(of: paygo.ask.stateId == SdkSidecarComputeActionDone) { isDone in
            if isDone {
                controller?.askPaygo("")
            }
        }
        .kitOnChange(of: paygo.ask.kindId) { _ in typed = [:] }
        // once it is sent, the fields have what was sent, not what was typed too late to go with it
        .kitOnChange(of: paygo.ask.stateId == SdkSidecarComputeActionSending) { _ in typed = [:] }
        .onAppear { isOnScreen = true }
        .onDisappear {
            isOnScreen = false
            ComputePaygoVisit.left(acts: controller)
        }
        .task(id: Visit(
            controllerId: controller.map(ObjectIdentifier.init), isOpen: held.isOpen, isOnScreen: isOnScreen
        )) {
            if isOnScreen {
                ComputePaygoVisit.shown(held, acts: controller)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Self.didBecomeActive)) { _ in
            ComputePaygoVisit.returned(held, acts: controller)
        }
    }
}

/// How it stands and what it does.
private struct ComputePaygoStanding: View {
    let page: ComputePaygoPage

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if let state = page.state {
                ComputeNotice(text: state, isFailed: page.isSuspended)
                    .kitOnChange(of: state) { KitAnnouncement.say($0) }
                if let refused = page.refused {
                    ComputeNotice(text: refused, isFailed: true)
                        .onAppear { KitAnnouncement.say(refused) }
                }
                if page.pay != nil, let signIn = page.signIn {
                    KitPlainNote(text: signIn)
                }
                if let pay = page.pay {
                    KitButton(action: pay, weight: .primary, isBusy: page.isPageOpening)
                }
                if let rule = page.rule {
                    KitPlainNote(text: rule)
                }
            }
        }
    }
}

/// Its limits as they are, and what can be done here.
private struct ComputePaygoChanges: View {
    let page: ComputePaygoPage

    var body: some View {
        if !page.limits.isEmpty {
            KitSection {
                KitGroup {
                    ForEach(page.limits, id: \.label) { KitRow(title: $0.label, end: .value($0.value), isWhole: true) }
                }
            }
        }
        if page.pay == nil, let signIn = page.signIn {
            KitPageNote(signIn)
        }
        if let setUp = page.setUp {
            KitSection { KitButton(action: setUp, weight: page.pay == nil ? .primary : .secondary, isFullWidth: true) }
        }
        if let turnOff = page.turnOff {
            KitSection { KitGroup { row(turnOff) } }
        }
        if let web = page.web {
            KitSection { KitGroup { row(web) } }
        }
        if let reason = page.reason {
            KitPageNote(reason)
        }
        if let billing = page.billing {
            KitSection { KitGroup { row(billing, isBusy: page.isPageOpening) } }
        }
        if let failed = page.pageFailed {
            KitOutcome(failed)
        }
    }

    private func row(_ act: KitAction, isBusy: Bool = false) -> some View {
        KitRow(
            title: act.label, end: isBusy ? .busy : .go(), isEnabled: act.isEnabled && !isBusy, isWhole: true,
            action: act.run
        )
    }
}

private struct ComputePaygoSheet: View {
    let question: ComputePaygoQuestion
    @Binding var typed: [String: String]
    let onLimit: (_ limitId: String, _ text: String) -> Void

    var body: some View {
        KitSheet(heading: question.title) {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.l) {
                    if let notice = question.notice {
                        ComputeNotice(text: notice, isFailed: question.isFailed)
                    }
                    if let text = question.text {
                        KitPlainText(text: text)
                    }
                    ForEach(question.fields) { field in
                        BotFormField(
                            label: field.label, value: field.text(typed: typed), kind: .amount, note: field.note,
                            isEnabled: !question.isSending
                        ) {
                            typed[field.id] = $0
                            onLimit(field.id, $0)
                        }
                    }
                    if let blocks = question.blocks {
                        KitPlainNote(text: blocks)
                    }
                }
            }
        } foot: {
            ComputeQuestionButtons(cancel: question.close, send: question.send, isSending: question.isSending)
        }
        .interactiveDismissDisabled(question.isSending)
        .kitOnChange(of: question.notice) {
            if let said = $0 {
                KitAnnouncement.say(said)
            }
        }
    }
}
