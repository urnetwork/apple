//
//  OutboxController.swift
//  URnetwork
//
//  What the person wrote and isn't done with, as plain values (sdk,
//  sidecar_mail_outbox.go). The home's row and the Outbox read the same.
//

import Foundation
import URnetworkSdk

struct OutboxScreen: SidecarScreenValue {
    struct Message: SidecarRow {
        let id: String
        let version: Int64
        /// an SdkSidecarMailOutbox* value
        let state: String
        let recipients: [String]
        let recipientCount: Int
        let subject: String
    }

    var version: Int64 = 0
    var count = 0
    /// the most pressing of its states
    var state = ""
    var messages = SidecarRows<Message>()
    /// they are there after the app closes
    var isKept = false
}

final class OutboxController: SidecarScreenController {
    private let outbox: SdkSidecarMailOutboxViewController

    init?(_ source: SidecarSource) {
        guard let outbox = source.sidecar.openMailOutboxViewController(source.api) else { return nil }
        self.outbox = outbox
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = outbox.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { outbox.start() }
    func stop() { outbox.stop() }
    func close() { outbox.close() }

    func read(after held: OutboxScreen?) -> OutboxScreen? {
        guard let snapshot = outbox.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? OutboxScreen(), snapshot) { return next }
        return outbox.getSnapshotSince(0).flatMap { Self.next(OutboxScreen(), $0) }
    }

    private static func next(_ held: OutboxScreen, _ snapshot: SdkSidecarMailOutboxSnapshot) -> OutboxScreen? {
        var next = held
        next.version = snapshot.version
        next.count = snapshot.count
        next.state = snapshot.state
        next.isKept = snapshot.kept
        let fits = next.messages.apply(snapshot.list) { index in
            snapshot.rows?.get(index).map {
                .init(
                    id: $0.key,
                    version: $0.version,
                    state: $0.state,
                    recipients: $0.recipients.map(sidecarStrings) ?? [],
                    recipientCount: $0.recipientCount,
                    subject: $0.subject
                )
            }
        }
        return fits ? next : nil
    }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailOutboxListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailOutboxChanged() { changed() }
}

/// Where a message of the Outbox stands.
enum OutboxWords {
    static func state(_ state: String) -> String {
        switch state {
        case SdkSidecarMailOutboxNotSent:
            return sidecarText("burner_not_sent")
        case SdkSidecarMailOutboxProblem:
            return sidecarText("burner_state_problem")
        case SdkSidecarMailOutboxUnconfirmed:
            return sidecarText("burner_state_unconfirmed")
        case SdkSidecarMailOutboxWaiting:
            return String(localized: "Waiting for approval")
        case SdkSidecarMailOutboxOnApproval:
            return String(localized: "Waiting for approval")
        case SdkSidecarMailOutboxDraft:
            return sidecarText("burner_state_draft")
        case SdkSidecarMailOutboxSending:
            return sidecarText("burner_state_sending")
        case SdkSidecarMailOutboxOnWay:
            return sidecarText("burner_state_on_way")
        case SdkSidecarMailOutboxCancelled:
            return sidecarText("burner_state_cancelled")
        case SdkSidecarMailOutboxSent:
            return sidecarText("burner_state_sent")
        default:
            // it may have gone: never read as one that didn't
            return sidecarText("burner_state_maybe_sent")
        }
    }

    static func tone(_ state: String) -> KitTone {
        switch state {
        case SdkSidecarMailOutboxNotSent, SdkSidecarMailOutboxProblem:
            return .danger
        case SdkSidecarMailOutboxDraft, SdkSidecarMailOutboxSending, SdkSidecarMailOutboxOnWay,
            SdkSidecarMailOutboxCancelled:
            return .neutral
        case SdkSidecarMailOutboxSent:
            return .good
        default:
            return .caution
        }
    }
}
