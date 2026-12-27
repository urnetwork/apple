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
    @Environment(\.openURL) private var openURL

    let request: BotRequestsScreen.Request
    let controller: BotRequestAnswering?
    /// the page of a provider key, nil where it can't be opened
    var onKey: ((_ keyId: String) -> Void)?
    /// the page of the connected services with what is asked for, nil where it
    /// can't be opened
    var onConnect: ((BotServiceAsk) -> Void)?
    /// opens the compute balance, where credit is added
    let onCredit: () -> Void
    /// opens the whole of what is accepted
    let onDisclosure: () -> Void

    /// the page of who can read the work, over the card
    @State private var isReadingTiers = false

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
            KitPinned(request: asked(message())) {
                KitAttention(title: title, message: message(), actions: [])
                    .kitAsked(request.settings.isEmpty)
                if !request.settings.isEmpty {
                    SettingsToConfirmRows(settings: request.settings)
                        .kitAsked()
                }
                KitGroup {
                    // it answers nothing: the person comes back, and tries
                    // again
                    if let stop = request.keyStop, !stop.keyId.isEmpty, let onKey {
                        KitRow(title: ProviderKeysWords.mend(stop), end: .go(), isWhole: true) { onKey(stop.keyId) }
                    }
                    if isLimit, let page = PlansWords.page(request.usageUrl) {
                        KitRow(title: sidecarText("plans_manage_usage"), end: .go()) { openURL(page) }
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
        case SdkSidecarRunRequestModelTiers:
            // the run goes on by itself once the page is accepted
            KitAttention(title: sidecarText("model_tiers_waits"), actions: [
                KitAction(label: sidecarText("model_tiers_see")) { isReadingTiers = true },
            ] + (request.canCancel ? [cancel] : []))
                .modelTiersSheet(isNeeded: isReadingTiers, onAccepted: { isReadingTiers = false }) {
                    isReadingTiers = false
                }
        case SdkSidecarRunRequestConnect where request.connect != nil && onConnect != nil:
            if let ask = request.connect {
                BotServiceAskCard(
                    ask: ask,
                    decline: KitAction(
                        label: sidecarText("bot_run_not_now"), isEnabled: cancel.isEnabled, run: cancel.run
                    )
                ) { onConnect?(ask) }
            }
        default:
            // one that can't be read, or that this build doesn't know, is
            // answered elsewhere
            KitAttention(
                title: title, message: message(sidecarText("bot_run_request_elsewhere")),
                actions: request.canCancel ? [cancel] : []
            )
        }
    }

    private func asked(_ message: String?) -> AnyHashable {
        AnyHashable([request.id, title, message ?? ""] + request.settings.flatMap(SettingsToConfirmWords.asked))
    }

    /// its model's tier was switched off while it ran
    private static let tierReason = "tier"

    private var isLimit: Bool { request.purposeId == SdkSidecarRunPurposePlanLimit }

    private var title: String {
        if request.reasonId == Self.tierReason {
            return sidecarText("model_tiers_run_stopped")
        }
        if isLimit {
            return sidecarText("plan_limit_title", sidecarName(request.plan))
        }
        if let stop = request.keyStop {
            return ProviderKeysWords.stop(stop)
        }
        if let title = Self.title(request) {
            return title
        }
        return request.title.isEmpty ? sidecarText("bot_run_request_title") : request.title
    }

    /// The title of a question that the harness asks for itself about a model,
    /// in the person's language; nil for any other, whose own title stands.
    static func title(_ request: BotRequestsScreen.Request) -> String? {
        switch request.purposeId {
        case SdkSidecarRunPurposeModelFailure:
            // a run on another device doesn't say which model it was
            return request.model.isEmpty
                ? sidecarText("bot_run_model_stopped_unnamed")
                : sidecarText("bot_run_model_stopped", sidecarName(request.model))
        case SdkSidecarRunPurposeModel: return sidecarText("bot_run_another_model")
        case SdkSidecarRunPurposeProvider: return sidecarText("bot_run_another_provider")
        case SdkSidecarRunPurposeProviderScope:
            return request.provider.isEmpty || request.model.isEmpty
                ? nil : sidecarText("bot_run_provider_for", sidecarName(request.provider), sidecarName(request.model))
        case SdkSidecarRunPurposePaidModel: return sidecarText("bot_run_choose_paid")
        case SdkSidecarRunPurposeSettings: return sidecarText("settings_confirm_run_title")
        default: return nil
        }
    }

    /// Why the model failed, in the person's language; nil for
    /// a cause that this app has no words for, or another question.
    static func cause(_ request: BotRequestsScreen.Request) -> String? {
        request.purposeId == SdkSidecarRunPurposeModelFailure ? BotRunWords.failed(request.codeId) : nil
    }

    private func message(_ last: String? = nil) -> String? {
        // its own words are the terminal's: the settings say it here
        guard request.purposeId != SdkSidecarRunPurposeSettings else { return nil }
        let parts = [
            request.isUntrusted ? sidecarText("bot_run_untrusted_text") : nil,
            // of a key the title says it, in the person's language, and of a
            // model that failed its cause does
            Self.cause(request) ?? (request.message.isEmpty || request.keyStop != nil ? nil : request.message),
            request.purposeId == SdkSidecarRunPurposeModelFailure && !request.buyer.isEmpty
                ? sidecarText("bot_run_credit_from", sidecarName(request.buyer)) : nil,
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
        return [
            reset,
            request.retryAt.map { sidecarText("plans_retry_at", request.planCompany, PlansWords.time($0)) },
            sidecarText("plan_limit_nothing_yet"),
        ].compactMap { $0 }.joined(separator: "\n")
    }

    private var cancel: KitAction {
        KitAction(
            label: String(localized: "Cancel"), isEnabled: request.canCancel && !request.isSending && controller != nil
        ) { controller?.cancel(request.id) }
    }

    private func choices(_ options: [BotRequestsScreen.Option]) -> some View {
        BotRequestChoices(
            options: options, purposeId: request.purposeId, hasReset: request.resetAt != nil, isEnabled: canAnswer
        ) { option in
            Self.press(option, onCredit: onCredit) { controller?.choose(request.id, $0) }
        }
    }

    /// Adding credit answers nothing: the question stands until the person is
    /// back from the balance, and tries again.
    static func press(
        _ option: BotRequestsScreen.Option, onCredit: () -> Void, onChoose: (_ option: String) -> Void
    ) {
        if option.choiceId == SdkSidecarRunChoiceAddCredit {
            onCredit()
        } else {
            onChoose(option.option)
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
        case SdkSidecarRunPurposeSettings: return option.choiceId != SdkSidecarRunChoiceStop
        default: return true
        }
    }

    /// An answer the app has words for; else the program's own, as the sdk wrote
    /// them out.
    static func words(
        _ option: BotRequestsScreen.Option, purposeId: String = "", hasReset: Bool = true
    ) -> String {
        switch option.choiceId {
        case SdkSidecarRunChoicePaidModel:
            // without one it leads to the list of them
            guard let price = option.price else { return sidecarText("bot_run_choose_paid") }
            return sidecarText(
                "plan_limit_paid", sidecarName(price.model),
                BotRunWords.price(price.inputNanoUsd), BotRunWords.price(price.outputNanoUsd)
            )
        case SdkSidecarRunChoiceLocalModel: return sidecarText("bot_run_use_local")
        case SdkSidecarRunChoiceRetry:
            return purposeId == SdkSidecarRunPurposePlanLimit
                ? sidecarText("plans_try_again") : String(localized: "Retry")
        case SdkSidecarRunChoiceAnotherModel: return sidecarText("bot_run_another_model")
        case SdkSidecarRunChoiceAnotherProvider: return sidecarText("bot_run_another_provider")
        case SdkSidecarRunChoiceAddCredit: return sidecarText("compute_add_credit")
        case SdkSidecarRunChoiceRaiseBudget: return sidecarText("bot_run_raise_budget")
        case SdkSidecarRunChoiceOnce: return sidecarText("approval_word_once")
        case SdkSidecarRunChoiceAlways: return String(localized: "Always")
        case SdkSidecarRunChoiceWaitForReset: return sidecarText(hasReset ? "plan_limit_wait" : "plan_limit_wait_unknown")
        case SdkSidecarRunChoiceStop: return sidecarText("bot_run_stop")
        case SdkSidecarRunChoiceConfirmSettings: return sidecarText("settings_confirm_do")
        case SdkSidecarRunChoiceSteer: return sidecarText("plan_steer")
        case SdkSidecarRunChoiceSendAnyway: return sidecarText("delivery_review_send_anyway")
        default: return option.label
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
    /// the company said when its limit ends
    let hasReset: Bool
    let isEnabled: Bool
    let onPress: (BotRequestsScreen.Option) -> Void

    var body: some View {
        ForEach(Array(options.enumerated()), id: \.offset) { _, option in
            KitRow(
                title: BotRequestCard.words(option, purposeId: purposeId, hasReset: hasReset),
                end: .go(),
                isEnabled: isEnabled && (isEndSeen || !BotRequestCard.decides(option, purposeId: purposeId)),
                isWhole: true,
                pill: ModelTierWords.pill(option.tierId)
            ) { onPress(option) }
        }
    }
}
