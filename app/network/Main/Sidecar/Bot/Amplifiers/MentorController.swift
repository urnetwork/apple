//
//  MentorController.swift
//  URnetwork
//
//  A stronger model beside an agent's own, or the default for them all, over
//  the sdk's SidecarMentorViewController (DESIGN-UI T28).
//

import Foundation
import URnetworkSdk

struct MentorScreen: SidecarScreenValue {
    /// A pair that the signed picker suggests, with its figures.
    struct Suggestion {
        let model: String
        /// how much more finished work the pair gives, "" for no figure
        let tag: String
        /// nobody measured it
        let isProjected: Bool
        let reason: String
        let tests: String
        let price: String
        /// an SdkSidecarModelTier*
        let tierId: String
    }

    /// What a choice comes to, before it is accepted.
    struct Terms {
        let model: String
        let price: String
        /// the privacy labels of the mentor and of the agent's own model, ""
        /// for the default
        let label: String
        let workerLabel: String
        /// their SdkSidecarModelTier*
        let tierId: String
        let workerTierId: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// "" for the default
    var agentName = ""
    var worker = ""
    /// goes with a choice
    var revision: Int64 = 0
    /// SdkSidecarMentorNone for none by choice, "" for an agent that follows
    /// the default
    var mentor = ""
    var defaultMentor = ""
    var suggestion: Suggestion?
    /// the choice that waits to be accepted
    var terms: Terms?
    var review = BotReview()
    /// what no check shows of the machines the mentor runs on, "" for nothing
    var mentorNote = ""

    /// "" for none
    var shownMentor: String {
        let model = mentor.isEmpty ? defaultMentor : mentor
        return model == SdkSidecarMentorNone ? "" : model
    }
    var followsDefault: Bool { mentor.isEmpty && !agentName.isEmpty }
}

final class MentorController: SidecarScreenController {
    private let mentor: SdkSidecarMentorViewController

    /// `agentId` is "" for the default.
    init?(_ source: SidecarSource, agentId: String) {
        let opened = agentId.isEmpty
            ? source.sidecar.openMentorViewController(source.api)
            : source.sidecar.openAgentMentorViewController(source.api, agentId: agentId)
        guard let opened else { return nil }
        mentor = opened
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = mentor.add(MentorChanges(changed))
        return { sub?.close() }
    }

    func start() { mentor.start() }
    func stop() { mentor.stop() }
    func close() { mentor.close() }

    func read(after held: MentorScreen?) -> MentorScreen? {
        guard let snapshot = mentor.getSnapshot(), snapshot.version != held?.version else { return nil }
        return MentorScreen(
            version: snapshot.version, shown: KitShown(snapshot.read), agentName: snapshot.agent,
            worker: snapshot.worker, revision: snapshot.revision, mentor: snapshot.mentor,
            defaultMentor: snapshot.defaultMentor,
            suggestion: snapshot.suggestion.map {
                .init(
                    model: $0.model, tag: $0.tag, isProjected: $0.projected, reason: $0.reason, tests: $0.tests,
                    price: $0.price, tierId: $0.tierId
                )
            },
            terms: snapshot.terms.map {
                .init(
                    model: $0.model, price: $0.price, label: $0.label, workerLabel: $0.workerLabel, tierId: $0.tierId,
                    workerTierId: $0.workerTierId
                )
            },
            review: BotReview(snapshot.review),
            mentorNote: snapshot.mentorNote
        )
    }

    // MARK: what the person does. Each returns at once

    /// Reads the choice again, or a disclosure's text that could not be read.
    func refresh() { mentor.refresh() }
    /// Pairs `model`, or SdkSidecarMentorNone, with what the page of `revision`
    /// showed. It is done at once unless something has to be accepted first.
    func choose(_ model: String, revision: Int64) { mentor.choose(revision, model: model) }
    func accept(_ review: BotReview, _ ask: BotReview.Ask, _ isAccepted: Bool) {
        mentor.accept(review.version, key: ask.id, accepted: isAccepted)
    }
    func save(_ reviewVersion: Int64) { mentor.save(reviewVersion) }
    /// Leaves the choice that waits: the mentor in force stands.
    func back() { mentor.back() }
}

/// The controller's listener, on an sdk thread.
private final class MentorChanges: NSObject, SdkSidecarMentorListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func mentorChanged() {
        changed()
    }
}
