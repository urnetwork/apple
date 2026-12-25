//
//  ModelProvidersView.swift
//  URnetwork
//
//  Model providers (DESIGN-UI T60): who the network's calls go to, who charged
//  past a budget, and whether to keep using them. A provider's calls stand
//  beside the list where there is room.
//

import SwiftUI
import URnetworkSdk

struct ModelProvidersView: View {
    /// the provider it opens at, "" for the list
    var provider = ""
    /// asks at once whether to stop it, and answers nothing
    var isStopAsked = false

    var body: some View {
        SidecarDetailScreen(
            open: { [provider, isStopAsked] in
                ModelProvidersController($0, provider: provider, isStopAsked: isStopAsked)
            },
            detailId: { $0.open?.id },
            onCloseDetail: { $0.closeProvider() }
        ) { screen, controller in
            ModelProviderList(screen: screen ?? ModelProvidersScreen(), controller: controller)
                .modifier(ModelProviderAsking(screen: screen, controller: controller, isOpen: screen?.open == nil))
        } detail: { screen, controller in
            if let open = screen.open {
                ModelProviderPage(screen: screen, provider: open, controller: controller)
                    .modifier(ModelProviderAsking(screen: screen, controller: controller, isOpen: true))
            }
        }
        // opened at a provider, it is another one
        .environment(\.sidecarPages, nil)
    }
}

enum ModelProviderWords {
    static func state(_ stateId: String) -> String {
        switch stateId {
        case SdkSidecarModelProviderPaused: return sidecarText("overrun_paused")
        case SdkSidecarModelProviderKept: return sidecarText("overrun_kept")
        case SdkSidecarModelProviderStopped: return sidecarText("bot_run_stopped")
        default: return sidecarText("overrun_active")
        }
    }

    static func answer(_ answerId: String) -> String {
        switch answerId {
        case SdkSidecarModelProviderStop: return sidecarText("overrun_stop")
        case SdkSidecarModelProviderResume: return sidecarText("overrun_resume")
        default: return sidecarText("overrun_keep")
        }
    }

    /// Why an answer wasn't taken.
    static func error(_ errorId: String) -> String {
        switch errorId {
        case SdkSidecarModelProviderErrorAnswered: return sidecarText("overrun_answered")
        case SdkSidecarComputeErrorOffline: return sidecarText("compute_pay_offline")
        default: return sidecarText("overrun_changed")
        }
    }

    /// The month's calls past a budget and their sum, whole.
    static func total(_ provider: ModelProvidersScreen.Provider) -> String {
        sidecarText(
            "overrun_total", Int(provider.overrunCount), KitMoney.text(nanoUsd: provider.overrunNanoUsd, form: .exact)
        )
    }

    /// What a budget is of: the agent by its name, or "Device" and the like.
    static func budget(_ call: ModelProvidersScreen.Overrun) -> String {
        switch call.budgetId.split(separator: "_").first {
        case nil: return sidecarText("overrun_reservation")
        case "agent": return call.agentName.isEmpty ? sidecarText("overrun_agent") : sidecarName(call.agentName)
        case "device": return String(localized: "Device")
        case "tagged": return sidecarText("overrun_tagged")
        case "ceiling": return sidecarText("overrun_ceiling")
        default: return sidecarText("overrun_policy")
        }
    }

    /// For how long a budget is, nil for the amount set aside for one call.
    static func period(_ budgetId: String) -> String? {
        guard !budgetId.isEmpty else { return nil }
        return budgetId.hasSuffix("_day") ? sidecarText("overrun_daily") : sidecarText("overrun_monthly")
    }

    /// The call's price and what its budget had left for it.
    static func notice(_ call: ModelProvidersScreen.Overrun) -> String {
        sidecarText(
            "overrun_notice",
            KitMoney.text(nanoUsd: call.nanoUsd, form: .exact),
            budget(call),
            KitMoney.text(nanoUsd: call.leftNanoUsd, form: .exact)
        )
    }

    /// What a call charged past which budget, and what served in place of what
    /// was asked for.
    static func charge(_ call: ModelProvidersScreen.Overrun, provider: String) -> String {
        [
            sidecarText(
                "overrun_charged",
                provider,
                KitMoney.text(nanoUsd: call.nanoUsd, form: .exact),
                KitMoney.text(nanoUsd: call.overrunNanoUsd, form: .exact),
                KitRules.facts([budget(call), period(call.budgetId)]) ?? ""
            ),
            call.askedModel.isEmpty ? nil : sidecarText("overrun_served", call.model, call.askedModel),
        ].compactMap { $0 }.joined(separator: "\n")
    }

    static func move(_ move: ModelProvidersScreen.Move) -> String {
        move.destination.isEmpty
            ? sidecarText("overrun_stops", move.model) : sidecarText("overrun_moves", move.model, move.destination)
    }
}

private struct ModelProviderList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: ModelProvidersScreen
    let controller: ModelProvidersController?

    var body: some View {
        KitScreen(title: sidecarText("overrun_title")) {
            if screen.open == nil {
                ModelProviderFailure(screen: screen, controller: controller)
            }
            KitRead(
                shown: screen.shown,
                words: .page(empty: sidecarText("overrun_none"), failed: sidecarText("overrun_unread")),
                skeletonCount: 6,
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                providers
            }
        }
    }

    @ViewBuilder
    private var providers: some View {
        if screen.stoppedCount == 0, !screen.providers.isEmpty {
            KitPageNote(sidecarText("overrun_none"))
        }
        KitFolds(groups: Self.groups(screen.providers), totalCount: screen.providers.count, selectedId: screen.open?.id) {
            row($0)
        }
        if !screen.canAnswer {
            KitPageNote(sidecarText("overrun_admins"))
        }
        if !screen.verifiedHardware.isEmpty {
            KitSection(title: sidecarText("overrun_hardware"), note: sidecarText("overrun_never")) {
                KitGroup {
                    ForEach(screen.verifiedHardware, id: \.self) { KitRow(title: $0) }
                }
            }
        }
    }

    /// The providers by their state, what needs the person first. One of a
    /// state that this app doesn't know stands with those in use.
    static func groups(_ providers: [ModelProvidersScreen.Provider]) -> [KitFoldGroup<ModelProvidersScreen.Provider>] {
        let states = [
            SdkSidecarModelProviderPaused, SdkSidecarModelProviderStopped, SdkSidecarModelProviderKept,
            SdkSidecarModelProviderInUse,
        ]
        return states.map { stateId in
            KitFoldGroup(
                id: stateId,
                title: ModelProviderWords.state(stateId),
                rows: providers.filter {
                    $0.stateId == stateId || (stateId == SdkSidecarModelProviderInUse && !states.contains($0.stateId))
                },
                isUrgent: stateId == SdkSidecarModelProviderPaused
            )
        }
    }

    private func row(_ provider: ModelProvidersScreen.Provider) -> some View {
        KitRow(
            title: provider.name,
            supporting: ModelWords.lines(
                [ModelProviderWords.state(provider.stateId)],
                provider.overrunCount == 0 ? nil : ModelProviderWords.total(provider)
            ),
            end: .go(),
            isSelected: provider.id == besideId,
            isWhole: true,
            pill: ModelTierWords.pill(provider.tierId)
        ) { controller?.open(provider) }
    }
}

/// One provider: its state, who decided it, what can be decided now, and its
/// calls that went past a budget.
private struct ModelProviderPage: View {
    let screen: ModelProvidersScreen
    let provider: ModelProvidersScreen.Provider
    let controller: ModelProvidersController?

    var body: some View {
        let words = KitReadWords.page(
            empty: sidecarText("overrun_calls_none"), failed: sidecarText("overrun_calls_unread")
        )
        KitWindowList(
            rows: screen.overruns,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { call in
            KitRow(
                title: call.model,
                supporting: ModelProviderWords.charge(call, provider: provider.name),
                end: sidecarDate(millis: call.settleMillis).map { .value(sidecarWhen($0)) } ?? .none,
                isWhole: true
            )
        } head: {
            ModelProviderFailure(screen: screen, controller: controller)
            KitSection {
                if provider.isQuestion, screen.canAnswer {
                    ModelProviderQuestion(provider: provider, controller: controller)
                } else {
                    standing
                }
            }
            if provider.overrunCount != 0 {
                KitSectionTitle(text: ModelProviderWords.total(provider))
            }
            KitRead(shown: screen.overrunsShown, words: words, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: provider.name)
    }

    /// Its state with who decided and when, and the answers there are when
    /// nothing is asked. Neither of two is drawn as the recommended one.
    private var standing: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            KitStatus(
                dot: dot,
                words: KitRules.facts([
                    ModelProviderWords.state(provider.stateId),
                    provider.answeredBy.isEmpty ? nil : sidecarName(provider.answeredBy),
                    sidecarDate(millis: provider.answerMillis).map { sidecarWhen($0) },
                ]) ?? ""
            )
            if !screen.canAnswer {
                KitNote(text: sidecarText("overrun_admins"))
            } else {
                if provider.isStopUnknown {
                    KitNote(text: sidecarText("overrun_stop_unknown"))
                }
                HStack(spacing: KitSpace.m) {
                    ForEach(answers, id: \.self) { answerId in
                        KitButton(
                            action: KitAction(
                                label: ModelProviderWords.answer(answerId),
                                isEnabled: controller != nil && !provider.isSending
                            ) { controller?.ask(provider, answerId) },
                            weight: .secondary,
                            isFullWidth: true
                        )
                    }
                }
            }
        }
    }

    private var answers: [String] {
        [
            provider.canStop ? SdkSidecarModelProviderStop : nil,
            provider.canKeep ? SdkSidecarModelProviderKeep : nil,
            provider.canResume ? SdkSidecarModelProviderResume : nil,
        ].compactMap { $0 }
    }

    private var dot: KitDot {
        switch provider.stateId {
        case SdkSidecarModelProviderPaused: return .caution
        case SdkSidecarModelProviderStopped: return .idle
        default: return .good
        }
    }
}

/// A provider that waits for an answer: what happened, and the two answers.
/// Keep using is taken at once. A stop first names what it changes.
struct ModelProviderQuestion: View {
    let provider: ModelProvidersScreen.Provider
    let controller: ModelProvidersController?
    /// opens the provider's page, nil on it
    var onDetails: (() -> Void)?

    var body: some View {
        KitAttention(
            title: provider.stateId == SdkSidecarModelProviderPaused
                ? sidecarText("overrun_pause_title", provider.name) : sidecarText("overrun_title_admin", provider.name),
            message: KitRules.facts([
                provider.latest.map(ModelProviderWords.notice),
                provider.isStopUnknown ? sidecarText("overrun_stop_unknown") : nil,
            ]),
            actions: [
                provider.canKeep ? action(SdkSidecarModelProviderKeep) : nil,
                provider.canStop ? action(SdkSidecarModelProviderStop) : nil,
                onDetails.map { KitAction(label: sidecarText("burner_details"), run: $0) },
            ].compactMap { $0 }
        )
    }

    private func action(_ answerId: String) -> KitAction {
        KitAction(
            label: ModelProviderWords.answer(answerId), isEnabled: controller != nil && !provider.isSending
        ) { controller?.ask(provider, answerId) }
    }
}

/// Why the last answer wasn't taken, until the person has read it.
private struct ModelProviderFailure: View {
    let screen: ModelProvidersScreen
    let controller: ModelProvidersController?

    var body: some View {
        if !screen.errorId.isEmpty, screen.review == nil {
            KitSection {
                KitMessage(
                    text: ModelProviderWords.error(screen.errorId),
                    action: KitAction(label: String(localized: "Got it")) { controller?.clearError() },
                    isInCard: true
                )
            }
        }
    }
}

/// The question before an answer, by the revision that is shown: a stop first
/// names each model that moves, and each that stops.
struct ModelProviderAsking: ViewModifier {
    let screen: ModelProvidersScreen?
    let controller: ModelProvidersController?
    let isOpen: Bool

    func body(content: Content) -> some View {
        content
            .sidecarSheet(isOpen ? screen?.review : nil, id: { _ in "answer" }, onClose: { controller?.cancelAnswer() }) {
                ModelProviderReviewSheet(review: $0, controller: controller)
            }
    }
}

private struct ModelProviderReviewSheet: View {
    let review: ModelProvidersScreen.Review
    let controller: ModelProvidersController?

    private var isStop: Bool { review.answerId == SdkSidecarModelProviderStop }

    var body: some View {
        KitSheet(
            heading: isStop
                ? sidecarText("overrun_stop_ask", review.name) : sidecarText("overrun_resume_ask", review.name)
        ) {
            KitPageNote(
                isStop ? sidecarText("overrun_effects", review.name) : sidecarText("overrun_keep_effect", review.name)
            )
            if !review.moves.isEmpty {
                KitSection {
                    KitGroup {
                        ForEach(Array(review.moves.enumerated()), id: \.offset) { _, move in
                            KitRow(title: ModelProviderWords.move(move), isWhole: true)
                        }
                    }
                }
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                if review.isChanged {
                    KitOutcome(sidecarText("overrun_changed"))
                }
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { controller?.cancelAnswer() },
                    primary: KitAction(
                        label: ModelProviderWords.answer(review.answerId), isEnabled: controller != nil
                    ) { controller?.answer(review) },
                    isBusy: review.isSending
                )
            }
        }
    }
}

/// The providers on the compute balance's page (T7): what waits on the person,
/// those that charged past a budget again, and the way to all of them. Nothing
/// where the network has none.
struct ModelProviderCards: View {
    /// opens T60 at a provider, "" for the list
    let open: (_ provider: String) -> Void

    var body: some View {
        SidecarScreen(open: { ModelProvidersController($0) }) { screen, controller in
            if let screen, !screen.providers.isEmpty {
                cards(screen, controller)
                    .modifier(ModelProviderAsking(screen: screen, controller: controller, isOpen: true))
            }
        }
    }

    @ViewBuilder
    private func cards(_ screen: ModelProvidersScreen, _ controller: ModelProvidersController?) -> some View {
        let asked = screen.canAnswer ? screen.providers.filter(\.isQuestion) : []
        let told = screen.providers.filter { ($0.isQuestion && !screen.canAnswer) || 0 < $0.sinceAnswerCount }
        VStack(spacing: 0) {
            ModelProviderFailure(screen: screen, controller: controller)
            ForEach(asked) { provider in
                KitSection {
                    ModelProviderQuestion(provider: provider, controller: controller) { open(provider.id) }
                }
            }
            KitSection {
                KitGroup {
                    ForEach(told) { provider in
                        KitRow(
                            title: provider.name,
                            supporting: provider.isQuestion
                                ? sidecarText("overrun_asked", provider.name)
                                : sidecarText(
                                    "overrun_since", sidecarText("overrun_kept"), Int(provider.sinceAnswerCount)
                                ),
                            end: .go(),
                            isWhole: true
                        ) { open(provider.id) }
                    }
                    KitRow(title: sidecarText("overrun_title"), end: .go()) { open("") }
                }
            }
        }
    }
}
