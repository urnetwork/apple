//
//  BotDeliveryCard.swift
//  URnetwork
//
//  A delivery that waits although its review failed (DESIGN-UI T71): what
//  waits and why, whole, before the buttons that decide it.
//

import SwiftUI
import URnetworkSdk

struct BotDeliveryCard: View {
    @State private var isWhole = false

    let delivery: BotDeliveriesScreen.Delivery
    let controller: BotDeliveriesController?
    /// nil where the run is what shows
    let onOpenRun: ((String) -> Void)?

    var body: some View {
        KitPinned(name: sidecarText("delivery_request"), request: AnyHashable("\(delivery.id) \(delivery.revision)")) {
            if let review = delivery.review {
                BotVerdictCard(verdict: review)
            } else {
                KitCode(text: delivery.text, isWords: true)
            }
        } acts: {
            KitAttention(
                title: sidecarText("delivery_review_failed"),
                message: BotLines.joined([
                    delivery.review?.acts.first.flatMap { KitRules.facts([$0.kind, $0.subject]) },
                    delivery.expiresAt.map { sidecarText("delivery_dropped_at", BotRunWords.clock($0)) },
                ]),
                actions: actions
            )
            if let problem {
                KitNote(text: problem)
                    .onAppear { KitAnnouncement.say(problem) }
            }
        }
        .sidecarSheet(isWhole ? delivery : nil, id: \.id, onClose: { isWhole = false }) { delivery in
            KitSheet(heading: sidecarText("delivery_request")) {
                KitSection {
                    KitCode(text: delivery.text, isWords: true)
                }
            } foot: {}
        }
    }

    /// Only "Send anyway" waits for the end of the request.
    var actions: [KitAction] {
        let canAct = !delivery.isActing && controller != nil
        var actions = [
            KitAction(label: sidecarText("delivery_review_dont_send"), isEnabled: delivery.canRefuse && canAct) {
                controller?.refuse(delivery)
            },
            KitAction(
                label: sidecarText("delivery_review_send_anyway"), isEnabled: delivery.canSend && canAct, needsAll: true
            ) {
                controller?.send(delivery)
            },
        ]
        if let onOpenRun, !delivery.runId.isEmpty {
            actions.append(KitAction(label: sidecarText("delivery_review_open")) { onOpenRun(delivery.runId) })
        }
        actions.append(KitAction(label: sidecarText("delivery_request")) { isWhole = true })
        return actions
    }

    private var problem: String? {
        switch delivery.problemId {
        case "": return nil
        case SdkSidecarDeliveryProblemChanged: return sidecarText("delivery_changed")
        case SdkSidecarDeliveryProblemOffline:
            return String(localized: "Couldn't load. Check your connection and try again.")
        default: return sidecarText("connected_apps_unconfirmed")
        }
    }
}
