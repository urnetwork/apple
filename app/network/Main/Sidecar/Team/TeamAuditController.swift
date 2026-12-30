//
//  TeamAuditController.swift
//  URnetwork
//
//  The Team's audit log, newest first, and an Owner's webhooks (DESIGN-UI TM1),
//  as the sdk's controller has them (sidecar_team_audit_view_controller.go).
//

import Foundation
import URnetworkSdk

struct TeamAuditScreen: SidecarScreenValue {
    /// Who did it, or whom or what it was done to.
    struct Party {
        /// an SdkSidecarTeamAuditActor* for who did it, else the server's word
        let kindId: String
        let id: String
        /// the address of one of the Team's people, "" for none known
        let email: String
    }

    struct Event: SidecarRow {
        let id: String
        let version: Int64
        let at: Date
        /// what it was, an SdkSidecarTeamAudit*, "" for one the sdk doesn't
        /// know, which shows `actionId`
        let wordId: String
        let actor: Party
        /// the server's word for it, such as member.add
        let actionId: String
        let target: Party
        /// `target` is more than the network itself or who did it
        let isTargetShown: Bool
        /// the server's word for how it ended
        let resultId: String
        /// `wordId` says how it ended
        let isResultTold: Bool
    }

    struct Webhook: Identifiable {
        let id: String
        let url: String
        /// since when it has not answered, nil for one that answers
        let failingSince: Date?
    }

    /// A signed change that a shortened log decided (owners alone).
    struct Decided: Identifiable {
        let id: String
        /// an SdkSidecarTeamDecided*
        var kindId = ""
        var isTaken = false
        var deviceId = ""
        var deviceName = ""
        var personId = ""
        var personName = ""
        /// both "" for a recovery key
        var signerDeviceId = ""
        var signerPersonId = ""
        var signerDeviceName = ""
        var signerPersonName = ""
        var listDeviceId = ""
        var listDeviceName = ""
        var listPersonId = ""
        var listPersonName = ""
        var listedAt: Date?
    }

    /// A webhook added or removed.
    struct Change: Identifiable {
        let id: Int64
        let isRemoval: Bool
        let stateId: String
        let url: String
        let urlErrorId: String
        let canSend: Bool
        let sendReasonId: String
        /// what it signs each event with, given here alone
        let secret: TeamSecret?
        let refusal: TeamRefusal?

        var isSending: Bool { stateId == SdkSidecarTeamStepSending }
        /// it is there, or it may be: it is never sent again
        var isOver: Bool {
            stateId == SdkSidecarTeamStepDone
                || stateId == SdkSidecarTeamStepFailed && refusal?.id == SdkSidecarTeamErrorUnknown
        }
    }

    var holdsOnceGiven: Bool { change?.secret != nil }

    var version: Int64 = 0
    var shown = KitShown.loading
    var events = SidecarRows<Event>()
    /// the day of each event, an SdkSidecarDay* or a month as "2026-11"
    var days: [String: String] = [:]

    /// nil while there is nothing that a shortened log decided
    var decidedShown: KitShown?
    var decided: [Decided] = []

    /// nil for a role that has no webhooks
    var webhooksShown: KitShown?
    var webhooks: [Webhook] = []
    var webhooksReasonId = ""
    var isWebhooksFull = false
    var change: Change?
}

final class TeamAuditController: SidecarScreenController {
    private let audit: SdkSidecarTeamAuditViewController

    init?(_ source: SidecarSource) {
        guard let audit = source.sidecar.openTeamAuditViewController(source.api) else { return nil }
        self.audit = audit
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = audit.add(TeamAuditChanges(changed))
        return { sub?.close() }
    }

    /// The events' days are this device's.
    func start() {
        let zone = TimeZone.current
        audit.setTimeZone(zone.identifier, offsetSeconds: zone.secondsFromGMT())
        audit.start()
    }

    func stop() { audit.stop() }
    func close() { audit.close() }

    func read(after held: TeamAuditScreen?) -> TeamAuditScreen? {
        sidecarRead(after: held, from: TeamAuditScreen(), since: audit.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.webhooksShown = snapshot.showWebhooks ? KitShown(snapshot.webhooksRead) : nil
            next.decidedShown = snapshot.showDecided ? KitShown(snapshot.decidedRead) : nil
            next.decided = sidecarValues(snapshot.decided?.len(), { snapshot.decided?.get($0) }, Self.decided)
            next.webhooks = sidecarValues(snapshot.webhooks?.len(), { snapshot.webhooks?.get($0) }) {
                .init(id: $0.id_, url: $0.url, failingSince: sidecarDate(millis: $0.failMillis))
            }
            next.webhooksReasonId = snapshot.webhooksReasonId
            next.isWebhooksFull = snapshot.webhooksFull
            next.change = snapshot.change.map {
                .init(
                    id: $0.id_,
                    isRemoval: $0.actId == SdkSidecarTeamWebhookRemove,
                    stateId: $0.stateId,
                    url: $0.url,
                    urlErrorId: $0.urlErrorId,
                    canSend: $0.canSend,
                    sendReasonId: $0.sendReasonId,
                    secret: TeamSecret($0.secret),
                    refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage)
                )
            }
            guard next.events.apply(snapshot.list, row: { index in
                snapshot.rows?.get(index).map(Self.event)
            }) else { return false }
            // each day counts its events from the first
            var rest = next.events.rows[...]
            next.days = [:]
            for (day, count) in sidecarValues(
                snapshot.days?.len(), { snapshot.days?.get($0) }, { ($0.day, max(0, $0.count)) }
            ) {
                for event in rest.prefix(count) {
                    next.days[event.id] = day
                }
                rest = rest.dropFirst(count)
            }
            return true
        }
    }

    private static func event(_ row: SdkSidecarTeamAuditRow) -> TeamAuditScreen.Event {
        .init(
            id: row.key,
            version: row.version,
            at: Date(timeIntervalSince1970: Double(row.eventMillis) / 1000),
            wordId: row.wordId,
            actor: .init(kindId: row.actorKindId, id: row.actorId, email: row.actorName),
            actionId: row.actionId,
            target: .init(kindId: row.targetKindId, id: row.targetId, email: row.targetName),
            isTargetShown: row.targetShown,
            resultId: row.resultId,
            isResultTold: row.resultTold
        )
    }

    private static func decided(_ row: SdkSidecarTeamAuditDecidedRow) -> TeamAuditScreen.Decided {
        .init(
            id: row.key, kindId: row.kindId, isTaken: row.took,
            deviceId: row.deviceId, deviceName: row.deviceName, personId: row.personId, personName: row.personName,
            signerDeviceId: row.signerDeviceId, signerPersonId: row.signerPersonId,
            signerDeviceName: row.signerDeviceName, signerPersonName: row.signerPersonName,
            listDeviceId: row.listDeviceId, listDeviceName: row.listDeviceName,
            listPersonId: row.listPersonId, listPersonName: row.listPersonName,
            listedAt: sidecarDate(millis: row.listMillis)
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { audit.refresh() }
    func loadOlder() { audit.loadOlder() }
    func loadNewer() { audit.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { audit.setAtNewest(isAtNewest) }
    func openAddWebhook() { audit.openAddWebhook() }
    func askRemoval(_ webhook: TeamAuditScreen.Webhook) { audit.openRemoveWebhook(webhook.id) }
    func set(_ change: TeamAuditScreen.Change, url: String) { audit.setWebhookUrl(change.id, webhookUrl: url) }
    func leaveUrl(_ change: TeamAuditScreen.Change) { audit.leaveWebhookUrl(change.id) }
    func confirm(_ change: TeamAuditScreen.Change) { audit.confirmChange(change.id) }
    func close(_ change: TeamAuditScreen.Change) { audit.closeChange(change.id) }
}

/// The controller's listener, on an sdk thread.
private final class TeamAuditChanges: NSObject, SdkSidecarTeamAuditViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamAuditChanged() {
        changed()
    }
}
