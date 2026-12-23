//
//  BotDeliveries.swift
//  URnetwork
//
//  What runs would send although their review failed (DESIGN-UI T70, T71)
//  over the sdk's SidecarDeliveriesViewController.
//

import Foundation
import URnetworkSdk

/// Why the reviewer refused it, and what waits: a model's and the run's words.
struct BotVerdict {
    struct Reason {
        let criterion: String
        let finding: String
        let evidence: String
    }

    struct Field {
        let name: String
        let value: String
    }

    struct Section {
        let title: String
        let lines: [String]
    }

    struct Act {
        let kind: String
        let fields: [Field]
        let subject: String
        let text: [String]
        let sections: [Section]
    }

    /// an SdkSidecarReviewSeverity*
    let severityId: String
    let model: String
    let reasons: [Reason]
    let acts: [Act]
    /// the whole of it in one text, where its parts are not known
    let actText: String

    init(_ review: SdkSidecarDeliveryReview) {
        severityId = review.severity
        model = review.model
        reasons = sidecarValues(review.reasons?.len(), { review.reasons?.get($0) }) {
            .init(criterion: $0.criterion, finding: $0.finding, evidence: $0.evidence)
        }
        acts = sidecarValues(review.actions?.len(), { review.actions?.get($0) }) { act in
            .init(
                kind: act.kind,
                fields: sidecarValues(act.fields?.len(), { act.fields?.get($0) }) {
                    .init(name: $0.name, value: $0.value)
                },
                subject: act.subject,
                text: act.text.map(sidecarStrings) ?? [],
                sections: sidecarValues(act.sections?.len(), { act.sections?.get($0) }) {
                    .init(title: $0.title.isEmpty ? $0.name : $0.title, lines: $0.lines.map(sidecarStrings) ?? [])
                }
            )
        }
        actText = review.actionText
    }
}

struct BotDeliveriesScreen: SidecarScreenValue {
    struct Delivery: Identifiable {
        let id: String
        /// goes with the answer: another one is refused
        let revision: Int64
        let runId: String
        /// nil from an older core, whose request is only its text
        let review: BotVerdict?
        let text: String
        let expiresAt: Date?
        let canSend: Bool
        let canRefuse: Bool
        let isActing: Bool
        /// an SdkSidecarDeliveryProblem*
        let problemId: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var deliveries: [Delivery] = []
}

final class BotDeliveriesController: SidecarScreenController {
    private let deliveries: SdkSidecarDeliveriesViewController

    init?(_ source: SidecarSource) {
        guard let deliveries = source.sidecar.openDeliveriesViewController(source.api) else { return nil }
        self.deliveries = deliveries
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = deliveries.add(BotDeliveriesChanges(changed))
        return { sub?.close() }
    }

    func start() { deliveries.start() }
    func stop() { deliveries.stop() }
    func close() { deliveries.close() }

    func read(after held: BotDeliveriesScreen?) -> BotDeliveriesScreen? {
        guard let snapshot = deliveries.getSnapshot(), snapshot.version != held?.version else { return nil }
        return BotDeliveriesScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            deliveries: sidecarValues(snapshot.deliveries?.len(), { snapshot.deliveries?.get($0) }) {
                .init(
                    id: $0.key,
                    revision: $0.revision,
                    runId: $0.runId,
                    review: $0.review.map(BotVerdict.init),
                    text: $0.text,
                    expiresAt: sidecarDate(millis: $0.expiresAtMillis),
                    canSend: $0.canSend,
                    canRefuse: $0.canRefuse,
                    isActing: $0.acting,
                    problemId: $0.problem
                )
            }
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { deliveries.refresh() }
    func send(_ delivery: BotDeliveriesScreen.Delivery) { deliveries.send(delivery.id, revision: delivery.revision) }
    func refuse(_ delivery: BotDeliveriesScreen.Delivery) { deliveries.refuse(delivery.id, revision: delivery.revision) }
}

/// The controller's listener, on an sdk thread.
private final class BotDeliveriesChanges: NSObject, SdkSidecarDeliveriesListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func deliveriesChanged() {
        changed()
    }
}
