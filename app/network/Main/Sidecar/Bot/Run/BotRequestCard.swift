//
//  BotRequestCard.swift
//  URnetwork
//
//  What a run waits for the person to say: a choice, a yes or no, a word, or a
//  notice to read (DESIGN-UI T22); a plan at its limit (T23); a provider key
//  that can't be used; and a delivery that did not pass its review (T70). An
//  answer is chosen by its words and a paid model by its price, so none is cut.
//

import SwiftUI
import URnetworkSdk

struct BotRequestCard: View {
    let request: BotRequestsScreen.Request
    let controller: BotRequestAnswering?
    /// the page of a provider key, nil where it can't be opened
    var onKey: ((_ keyId: String) -> Void)?
    /// opens the whole of what is accepted
    let onDisclosure: () -> Void

    private var canAnswer: Bool { request.canAnswer && !request.isSending && controller != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if request.purposeId == SdkSidecarRunPurposeDeliveryReview {
                review
            } else {
                asked
            }
            BotNotTaken(reasonId: request.failedReasonId)
        }
    }

    // MARK: what is asked

    @ViewBuilder
    private var asked: some View {
        switch request.kindId {
        case SdkSidecarRunRequestSelect:
            // the answers scroll with the words, and Cancel alone stands
            KitPinned(request: AnyHashable([request.id, title, message() ?? ""])) {
                KitAttention(title: title, message: message(), actions: [])
                    .kitAsked()
                KitGroup {
                    // it answers nothing: the person comes back, and tries
                    // again
                    if let stop = request.keyStop, !stop.keyId.isEmpty, let onKey {
                        KitRow(title: ProviderKeysWords.mend(stop), end: .go(), isWhole: true) { onKey(stop.keyId) }
                    }
                    choices(request.options)
                    if request.canAlwaysWait {
                        KitRow(
                            title: sidecarText("plan_limit_always_wait"),
                            end: .toggle(isOn: request.isAlwaysWait) {
                                controller?.setAlwaysWait(plan: request.plan, $0)
                            }
                        )
                    }
                }
                if request.hasAlwaysWaitFailed {
                    KitNote(text: BotRunWords.notTaken(""))
                }
            } acts: {
                if request.canCancel {
                    KitActions(actions: [cancel], menuLabel: title)
                }
            }
        case SdkSidecarRunRequestConfirm:
            KitAttention(title: title, message: message(), actions: [
                KitAction(label: sidecarText("yes"), isEnabled: canAnswer, needsAll: true) {
                    controller?.confirm(request.id, true)
                },
            ], refuse: KitAction(label: sidecarText("no"), isEnabled: canAnswer) {
                controller?.confirm(request.id, false)
            })
        case SdkSidecarRunRequestInput:
            KitPinned {
                KitAttention(title: title, message: message(), actions: [])
                BotAnswerField(
                    label: request.placeholder.isEmpty ? sidecarText("bot_thr_reply") : request.placeholder,
                    held: request.text,
                    isEnabled: !request.isSending
                ) { controller?.setText(request.id, $0) }
            } acts: {
                KitActions(
                    actions: [
                        KitAction(label: String(localized: "Send"), isEnabled: canAnswer) { controller?.sendText(request.id) },
                        cancel,
                    ],
                    menuLabel: title
                )
            }
        case SdkSidecarRunRequestDisclosure:
            KitAttention(title: title, message: message(sidecarText("bot_run_notice_asks")), actions: [
                KitAction(label: sidecarText("bot_run_read_notice"), isEnabled: !request.isSending, run: onDisclosure),
                KitAction(label: sidecarText("bot_run_not_now"), isEnabled: cancel.isEnabled, run: cancel.run),
            ])
        default:
            // a connection is made on its own page, and one this build doesn't
            // know is answered elsewhere
            KitAttention(
                title: title, message: message(sidecarText("bot_run_request_elsewhere")),
                actions: request.canCancel ? [cancel] : []
            )
        }
    }

    private var isLimit: Bool { request.purposeId == SdkSidecarRunPurposePlanLimit }

    private var title: String {
        if isLimit {
            return sidecarText("plan_limit_title", sidecarName(request.plan))
        }
        if let stop = request.keyStop {
            return ProviderKeysWords.stop(stop)
        }
        return request.title.isEmpty ? sidecarText("bot_run_request_title") : request.title
    }

    private func message(_ last: String? = nil) -> String? {
        let parts = [
            request.isUntrusted ? sidecarText("bot_run_untrusted_text") : nil,
            // of a key the title says it, in the person's language
            request.message.isEmpty || request.keyStop != nil ? nil : request.message,
            isLimit ? limit : nil,
            request.keyStop.flatMap { ProviderKeysWords.said($0.providerText, by: $0.name) },
            // before Retry, which can cost a second time
            request.maybeCharged ? sidecarText("bot_run_maybe_charged") : nil,
            last,
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }

    private var limit: String {
        let reset = request.resetAt.map { sidecarText("plan_limit_resets", BotRunWords.clock($0)) }
            ?? sidecarText("plan_limit_resets_unknown")
        return reset + "\n" + sidecarText("plan_limit_nothing_yet")
    }

    private var cancel: KitAction {
        KitAction(
            label: String(localized: "Cancel"), isEnabled: request.canCancel && !request.isSending && controller != nil
        ) { controller?.cancel(request.id) }
    }

    private func choices(_ options: [BotRequestsScreen.Option]) -> some View {
        BotRequestChoices(options: options, purposeId: request.purposeId, isEnabled: canAnswer) {
            controller?.choose(request.id, $0)
        }
    }

    /// Choosing it decides for the person, as Yes and "Send anyway" do, so it
    /// waits until the end of what is asked was on the screen. What only stops
    /// or tries again doesn't, nor what a limit of a plan or a key offers: its
    /// words are the app's own, and each answer has its price.
    static func decides(_ option: BotRequestsScreen.Option, purposeId: String) -> Bool {
        switch purposeId {
        case SdkSidecarRunPurposePlanLimit, SdkSidecarRunPurposeProviderKey: return false
        case SdkSidecarRunPurposeDeliveryReview:
            return option.choiceId != SdkSidecarRunChoiceRetry && option.choiceId != SdkSidecarRunChoiceStop
        default: return true
        }
    }

    /// An answer the app has words for; else the program's own.
    static func words(_ option: BotRequestsScreen.Option) -> String {
        switch option.choiceId {
        case SdkSidecarRunChoicePaidModel:
            // without one it leads to the list of them
            guard let price = option.price else { return sidecarText("bot_run_choose_paid") }
            return sidecarText(
                "plan_limit_paid", sidecarName(price.model),
                BotRunWords.price(price.inputNanoUsd), BotRunWords.price(price.outputNanoUsd)
            )
        case SdkSidecarRunChoiceLocalModel: return sidecarText("bot_run_use_local")
        case SdkSidecarRunChoiceRetry: return String(localized: "Retry")
        case SdkSidecarRunChoiceWaitForReset: return sidecarText("plan_limit_wait")
        case SdkSidecarRunChoiceStop: return sidecarText("bot_run_stop")
        case SdkSidecarRunChoiceSteer: return sidecarText("plan_steer")
        case SdkSidecarRunChoiceSendAnyway: return sidecarText("delivery_review_send_anyway")
        default: return option.option
        }
    }

    // MARK: what the run made did not pass its review (T70)

    @ViewBuilder
    private var review: some View {
        KitPinned(request: AnyHashable([request.id, request.message])) {
            KitAttention(
                title: sidecarText("delivery_review_failed"), message: sidecarText("delivery_review_reading"),
                actions: []
            )
            if let review = request.review {
                BotVerdictCard(verdict: review)
                    .kitAsked()
            } else {
                KitCode(text: request.message, isWords: true)
                    .kitAsked()
            }
            KitGroup {
                choices(Self.reviewOrder(request.options))
            }
        } acts: {}
    }

    /// T70's order. One that this app doesn't know stands first, in its own
    /// words.
    static func reviewOrder(_ options: [BotRequestsScreen.Option]) -> [BotRequestsScreen.Option] {
        let known = [SdkSidecarRunChoiceSendAnyway, SdkSidecarRunChoiceRetry, SdkSidecarRunChoiceStop]
        return options.filter { !known.contains($0.choiceId) }
            + known.flatMap { choiceId in options.filter { $0.choiceId == choiceId } }
    }
}

/// The answers among the words of what is asked.
private struct BotRequestChoices: View {
    @Environment(\.kitIsEndSeen) private var isEndSeen

    let options: [BotRequestsScreen.Option]
    let purposeId: String
    let isEnabled: Bool
    let onChoose: (String) -> Void

    var body: some View {
        ForEach(Array(options.enumerated()), id: \.offset) { _, option in
            KitRow(
                title: BotRequestCard.words(option),
                end: .go(),
                isEnabled: isEnabled && (isEndSeen || !BotRequestCard.decides(option, purposeId: purposeId)),
                isWhole: true
            ) { onChoose(option.option) }
        }
    }
}
