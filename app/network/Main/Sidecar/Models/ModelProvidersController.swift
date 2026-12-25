//
//  ModelProvidersController.swift
//  URnetwork
//
//  The model providers over the sdk's SidecarModelProvidersViewController: who
//  the network's calls go to, who charged past a budget, and what the network
//  does about it (DESIGN-UI T60).
//

import Foundation
import URnetworkSdk

struct ModelProvidersScreen: SidecarScreenValue {
    struct Provider: Identifiable {
        let id: String
        let name: String
        /// an SdkSidecarModelProvider* state
        let stateId: String
        /// somebody has to answer whether to keep it
        let isQuestion: Bool
        let canKeep: Bool
        let canStop: Bool
        let canResume: Bool
        /// the answer to it is on its way
        let isSending: Bool
        /// the person decides, and this device can't tell what a stop would do
        let isStopUnknown: Bool
        /// who answered last, "" when this device can't name them, and when, 0
        /// for no answer
        let answeredBy: String
        let answerMillis: Int64
        /// the calls of the last 30 days that went past a budget, and what
        /// went past it
        let overrunCount: Int64
        let overrunNanoUsd: Int64
        /// how many came since the last answer
        let sinceAnswerCount: Int64
        let latest: Overrun?
        /// an SdkSidecarModelTier*
        let tierId: String
    }

    /// A call that went past its budget.
    struct Overrun: SidecarRow {
        let id: String
        let version: Int64
        let settleMillis: Int64
        /// what it charged, what of that went past the budget, and what the
        /// budget had left for it
        let nanoUsd: Int64
        let overrunNanoUsd: Int64
        let leftNanoUsd: Int64
        /// "agent_day" and the like, "" when it passed what was set aside for
        /// the call
        let budgetId: String
        /// "" for one this device can't name
        let agentName: String
        let model: String
        /// the model asked for where another served, else ""
        let askedModel: String
    }

    /// Where a model's calls go when its provider stops, "" when the model
    /// stops too.
    struct Move {
        let model: String
        let destination: String
    }

    /// The question before a stop or a use again.
    struct Review {
        /// names all that is shown of it
        let revision: String
        let name: String
        /// SdkSidecarModelProviderStop or SdkSidecarModelProviderResume
        let answerId: String
        /// the provider is not as it was when this opened
        let isChanged: Bool
        let isSending: Bool
        let moves: [Move]
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// the person decides for the network, else its admins do
    var canAnswer = false
    var providers: [Provider] = []
    /// how many are paused or stopped
    var stoppedCount = 0
    /// the companies whose calls run in verified hardware, which never charge
    /// past a budget
    var verifiedHardware: [String] = []
    var open: Provider?
    var overrunsShown = KitShown.loading
    var overruns = SidecarRows<Overrun>()
    var review: Review?
    /// why the last answer was not taken, "" for none
    var errorId = ""
}

final class ModelProvidersController: SidecarScreenController {
    private let providers: SdkSidecarModelProvidersViewController
    private var provider: String
    /// waits for the provider to be read
    private var isStopAsked: Bool

    /// `provider` is the one that the page opens at, "" for the list.
    init?(_ source: SidecarSource, provider: String = "", isStopAsked: Bool = false) {
        guard let providers = source.sidecar.openModelProvidersViewController(source.api) else { return nil }
        self.providers = providers
        self.provider = provider
        self.isStopAsked = isStopAsked
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = providers.add(ModelProvidersChanges(changed))
        return { sub?.close() }
    }

    func start() {
        providers.start()
        if !provider.isEmpty {
            // once: the person can go back from it
            providers.openProvider(provider)
            provider = ""
        }
    }

    func stop() { providers.stop() }
    func close() { providers.close() }

    func read(after held: ModelProvidersScreen?) -> ModelProvidersScreen? {
        sidecarRead(after: held, from: ModelProvidersScreen(), since: providers.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.canAnswer = snapshot.canAnswer
            next.providers = sidecarValues(
                snapshot.rows?.len(), { snapshot.rows?.get($0) }, ModelProvidersScreen.Provider.init
            )
            next.stoppedCount = snapshot.stoppedCount
            next.verifiedHardware = snapshot.verifiedHardware.map(sidecarStrings) ?? []
            next.review = snapshot.review.map(ModelProvidersScreen.Review.init)
            next.errorId = snapshot.errorId
            next.overrunsShown = KitShown(snapshot.overrunsRead)
            let open = snapshot.open.map(ModelProvidersScreen.Provider.init)
            if open?.id != next.open?.id {
                // another provider's calls are not this one's
                next.overruns = .init()
            }
            next.open = open
            if isStopAsked, let open, next.shown.body == .content {
                // once, and only the question: the sdk refuses it where the
                // person has no such answer
                isStopAsked = false
                providers.ask(open.id, answer: SdkSidecarModelProviderStop)
            }
            return next.overruns.apply(snapshot.window) { index in
                snapshot.overruns?.get(index).map(ModelProvidersScreen.Overrun.init)
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { providers.refresh() }
    func open(_ provider: ModelProvidersScreen.Provider) { providers.openProvider(provider.id) }
    func closeProvider() { providers.closeProvider() }
    func loadOlder() { providers.loadOlder() }
    func loadNewer() { providers.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { providers.setAtNewest(isAtNewest) }
    /// Takes Keep using at once, and shows what the others do first.
    func ask(_ provider: ModelProvidersScreen.Provider, _ answerId: String) { providers.ask(provider.id, answer: answerId) }
    /// Gives the answer under review, by what was shown of it.
    func answer(_ review: ModelProvidersScreen.Review) { providers.answer(review.revision) }
    func cancelAnswer() { providers.cancelAnswer() }
    func clearError() { providers.clearError() }
}

/// The controller's listener, on an sdk thread.
final class ModelProvidersChanges: NSObject, SdkSidecarModelProvidersViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func modelProvidersViewChanged() {
        changed()
    }
}

private extension ModelProvidersScreen.Provider {
    init(_ row: SdkSidecarModelProviderRow) {
        self.init(
            id: row.key, name: row.name, stateId: row.state, isQuestion: row.question, canKeep: row.canKeep,
            canStop: row.canStop, canResume: row.canResume, isSending: row.sending, isStopUnknown: row.stopUnknown,
            answeredBy: row.answeredBy, answerMillis: row.answerMillis, overrunCount: row.overrunCount,
            overrunNanoUsd: row.overrunNanoUsd, sinceAnswerCount: row.sinceAnswerCount,
            latest: row.latest.map(ModelProvidersScreen.Overrun.init), tierId: row.tierId
        )
    }
}

extension ModelProvidersScreen.Overrun {
    init(_ row: SdkSidecarModelOverrunRow) {
        self.init(
            id: row.key, version: row.version, settleMillis: row.settleMillis, nanoUsd: row.amountNanoUsd,
            overrunNanoUsd: row.overrunNanoUsd, leftNanoUsd: row.leftNanoUsd, budgetId: row.budget,
            agentName: row.agentName, model: row.model, askedModel: row.askedModel
        )
    }
}

private extension ModelProvidersScreen.Review {
    init(_ review: SdkSidecarModelProviderReview) {
        self.init(
            revision: review.revision, name: review.name, answerId: review.answer, isChanged: review.changed,
            isSending: review.sending,
            moves: sidecarValues(review.moves?.len(), { review.moves?.get($0) }) {
                .init(model: $0.model, destination: $0.destination)
            }
        )
    }
}
