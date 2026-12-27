//
//  TeamDomainsController.swift
//  URnetwork
//
//  The Team's domains (DESIGN-UI TM9), as the sdk's controller has them
//  (sidecar_team_domains_view_controller.go).
//

import Foundation
import URnetworkSdk

struct TeamDomainsScreen: SidecarScreenValue {
    struct Domain: Identifiable {
        /// the domain itself
        let id: String
        /// an SdkSidecarTeamDomain*
        let stateId: String
        let checkedAt: Date?
        let droppedAt: Date?
        let records: [Record]
        let isRecordsUnread: Bool
        /// how the names that sign the Team's mail are set, an
        /// SdkSidecarTeamMail*, and the ways to choose from, none where the
        /// domain has no such choice
        let mailWayId: String
        let mailWayIds: [String]
        /// the zone was ours at the domain's name servers when last looked
        let isZoneSet: Bool
    }

    struct Record: Identifiable {
        /// an SdkSidecarTeamRecord*
        let useId: String
        /// TXT, CNAME or NS
        let type: String
        let name: String
        let value: String

        var id: [String] { [type, name, value] }
    }

    struct Form: Identifiable {
        let id: Int64
        let stateId: String
        let domain: String
        let domainErrorId: String
        let canSend: Bool
        let sendReasonId: String
        let refusal: TeamRefusal?

        var isSending: Bool { stateId == SdkSidecarTeamStepSending }
    }

    /// A check of a domain's records, or its removal.
    struct Act: Identifiable {
        let id: Int64
        let domain: String
        let stateId: String
        let refusal: TeamRefusal?

        var isSending: Bool { stateId == SdkSidecarTeamStepSending }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var domains: [Domain] = []
    /// every domain is here, not the verified ones alone
    var isWhole = true
    /// why nothing here can be changed, "" where it can
    var changeReasonId = ""
    var isFull = false
    var form: Form?
    var check: Act?
    var removal: Act?

    var canChange: Bool { changeReasonId.isEmpty }
}

final class TeamDomainsController: SidecarScreenController {
    private let domains: SdkSidecarTeamDomainsViewController

    init?(_ source: SidecarSource) {
        guard let domains = source.sidecar.openTeamDomainsViewController(source.api) else { return nil }
        self.domains = domains
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = domains.add(TeamDomainsChanges(changed))
        return { sub?.close() }
    }

    func start() { domains.start() }
    func stop() { domains.stop() }
    func close() { domains.close() }

    func read(after held: TeamDomainsScreen?) -> TeamDomainsScreen? {
        guard let snapshot = domains.getSnapshotSince(held?.version ?? 0) else { return nil }
        var next = TeamDomainsScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.domains = sidecarValues(snapshot.domains?.len(), { snapshot.domains?.get($0) }) { row in
            .init(
                id: row.domain,
                stateId: row.stateId,
                checkedAt: sidecarDate(millis: row.checkMillis),
                droppedAt: sidecarDate(millis: row.dropMillis),
                records: sidecarValues(row.records?.len(), { row.records?.get($0) }) {
                    .init(useId: $0.useId, type: $0.type, name: $0.name, value: $0.value)
                },
                isRecordsUnread: row.recordsUnread,
                mailWayId: row.mailWayId,
                mailWayIds: row.mailWayIds.map(sidecarStrings) ?? [],
                isZoneSet: row.zoneSet
            )
        }
        next.isWhole = snapshot.whole
        next.changeReasonId = snapshot.changeReasonId
        next.isFull = snapshot.full
        next.form = snapshot.form.map {
            .init(
                id: $0.id_,
                stateId: $0.stateId,
                domain: $0.domain,
                domainErrorId: $0.domainErrorId,
                canSend: $0.canSend,
                sendReasonId: $0.sendReasonId,
                refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage)
            )
        }
        next.check = snapshot.check.map(TeamDomainsScreen.Act.init)
        next.removal = snapshot.removal.map(TeamDomainsScreen.Act.init)
        return next
    }

    // MARK: what the person does. Each returns at once

    func refresh() { domains.refresh() }

    func openAdd() { domains.openAdd() }
    func set(_ form: TeamDomainsScreen.Form, domain: String) { domains.setDomain(form.id, domain: domain) }
    func leaveDomain(_ form: TeamDomainsScreen.Form) { domains.leaveDomain(form.id) }
    func add(_ form: TeamDomainsScreen.Form) { domains.add(form.id) }
    func close(_ form: TeamDomainsScreen.Form) { domains.closeAdd(form.id) }

    func check(_ domain: TeamDomainsScreen.Domain) { domains.checkNow(domain.id) }
    /// Changes only what is shown here.
    func set(_ domain: TeamDomainsScreen.Domain, mailWayId: String) { domains.setMailWay(domain.id, wayId: mailWayId) }
    func askRemoval(_ domain: TeamDomainsScreen.Domain) { domains.openRemoval(domain.id) }
    func confirm(_ removal: TeamDomainsScreen.Act) { domains.confirmRemoval(removal.id) }
    func close(_ removal: TeamDomainsScreen.Act) { domains.cancelRemoval(removal.id) }
}

private extension TeamDomainsScreen.Act {
    init(_ act: SdkSidecarTeamDomainAct) {
        id = act.id_
        domain = act.domain
        stateId = act.stateId
        refusal = TeamRefusal(id: act.errorId, message: act.errorMessage)
    }
}

/// The controller's listener, on an sdk thread.
private final class TeamDomainsChanges: NSObject, SdkSidecarTeamDomainsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamDomainsChanged() {
        changed()
    }
}
