//
//  BotReviewerController.swift
//  URnetwork
//
//  Whether another model reviews what agents send, and which (DESIGN-UI T69):
//  for all of them, one agent, one program, or a template before it is
//  installed, as the sdk's controller has it.
//

import Foundation
import URnetworkSdk

/// Whose reviewer it is.
enum BotReviewerOf: Hashable {
    case everyone
    case agent(String)
    case program(String)
    /// of a template: what is accepted goes back to its page, and nothing is
    /// saved
    case template
}

struct BotReviewerScreen: SidecarScreenValue {
    struct Choice {
        let isOn: Bool
        /// SdkSidecarReviewerAuto or a model
        let model: String
    }

    /// The choice before it is saved, and what it costs.
    struct Terms {
        let choice: Choice
        /// the core's words for it
        let summary: String
        /// the most one check costs, 0 where it isn't known
        let checkNanoUsd: Int64
        /// what the provider sees
        let label: String
        /// an SdkSidecarModelTier*
        let tierId: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// nil for one that follows the default
    var choice: Choice?
    var terms: Terms?
    var review = BotReview()
    // of a template, once it is accepted
    var acceptedModel = ""
    var acceptedQuote = ""
}

final class BotReviewerController: SidecarScreenController {
    private let reviewer: SdkSidecarReviewerViewController

    init?(_ source: SidecarSource, of: BotReviewerOf) {
        let sidecar = source.sidecar
        let reviewer: SdkSidecarReviewerViewController?
        switch of {
        case .everyone: reviewer = sidecar.openReviewerViewController(source.api)
        case .agent(let name): reviewer = sidecar.openAgentReviewerViewController(source.api, agent: name)
        case .program(let programId):
            reviewer = sidecar.openProgramReviewerViewController(source.api, programId: programId)
        case .template: reviewer = sidecar.openTemplateReviewerViewController(source.api, model: "")
        }
        guard let reviewer else { return nil }
        self.reviewer = reviewer
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = reviewer.add(BotReviewerChanges(changed))
        return { sub?.close() }
    }

    func start() { reviewer.start() }
    func stop() { reviewer.stop() }
    func close() { reviewer.close() }

    func read(after held: BotReviewerScreen?) -> BotReviewerScreen? {
        guard let snapshot = reviewer.getSnapshot() else { return nil }
        return BotReviewerScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            choice: snapshot.choice.map(BotReviewerScreen.Choice.init),
            terms: snapshot.terms.flatMap { terms in
                terms.choice.map {
                    .init(
                        choice: BotReviewerScreen.Choice($0), summary: terms.summary,
                        checkNanoUsd: terms.checkNanoUsd, label: terms.label, tierId: terms.tierId
                    )
                }
            },
            review: BotReview(snapshot.review),
            acceptedModel: snapshot.acceptedModel,
            acceptedQuote: snapshot.acceptedQuote
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { reviewer.refresh() }
    /// SdkSidecarReviewerAuto, SdkSidecarReviewerNone or a model. What it means
    /// is shown before it is saved.
    func choose(_ reviewerId: String) { reviewer.choose(reviewerId) }
    func accept(_ review: BotReview, _ ask: BotReview.Ask, _ isAccepted: Bool) {
        reviewer.accept(review.version, key: ask.id, accepted: isAccepted)
    }
    func save(_ reviewVersion: Int64) { reviewer.save(reviewVersion) }
    /// From the terms to the choice in force.
    func back() { reviewer.back() }
}

private final class BotReviewerChanges: NSObject, SdkSidecarReviewerListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func reviewerChanged() {
        changed()
    }
}

private extension BotReviewerScreen.Choice {
    init(_ choice: SdkSidecarReviewerChoice) {
        self.init(isOn: choice.on, model: choice.model)
    }
}
