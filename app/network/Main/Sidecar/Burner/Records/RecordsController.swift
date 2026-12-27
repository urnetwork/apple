//
//  RecordsController.swift
//  URnetwork
//
//  The mail records as plain values: every domain with what it needs, and one
//  domain's records, set up and policy (DESIGN-UI B21, B22; sdk,
//  sidecar_mail_records_view_controller.go).
//

import Foundation
import URnetworkSdk

struct RecordsScreen: SidecarScreenValue {
    struct Domain: SidecarRow {
        /// the domain
        let id: String
        let version: Int64
        /// an SdkSidecarMailDomain* value
        let promptId: String
        let fixCount: Int
        let device: String
        let checkedAt: Date?

        init(_ domain: SdkSidecarMailDomainRow) {
            id = domain.key
            version = domain.version
            promptId = domain.promptId
            fixCount = domain.fixCount
            device = domain.device
            checkedAt = sidecarDate(millis: domain.checkedMillis)
        }
    }

    struct Record: SidecarRow {
        let id: String
        let version: Int64
        /// SdkSidecarMailRecord* values: what it is for, and how it stands
        let purposeId: String
        let stateId: String
        let owner: String
        let type: String
        let want: String
        let have: String
        let canCopy: Bool

        init(_ record: SdkSidecarMailDnsRecord) {
            id = record.key
            version = record.version
            purposeId = record.purposeId
            stateId = record.stateId
            owner = record.owner
            type = record.type
            want = record.want
            have = record.have
            canCopy = record.canCopy
        }

        /// What setting it changes.
        var asked: [String] { [id, owner, type, want, have] }
    }

    /// One change of the last 30 days.
    struct Event: Identifiable {
        /// its place in the list
        let id: Int
        let purposeId: String
        /// an SdkSidecarMailRecordEvent* value, or the state a check found
        let actionId: String
        let stage: String
        let happenedAt: Date?
    }

    /// The mail host of the person's domain, to allow.
    struct Host {
        /// an SdkSidecarMailHost* value
        let state: String
        let reviewId: String
        let name: String
        let owner: String
        let disclosureId: String
    }

    struct Policy {
        let isManaged: Bool
        let isLeaving: Bool
        let stage: String
        let since: Date?
        /// an SdkSidecarMailPolicyHold* value
        let holdId: String
        let holdCount: Int
        let holdNetwork: String
    }

    /// One step up of the policy, to approve.
    struct PolicyStep {
        let isLoading: Bool
        let id: String
        let owner: String
        let current: String
        let next: String
        /// the record to set, once it is approved
        let record: String
    }

    struct Page {
        var domain: Domain
        var canFix = false
        var canChange = false
        var records = SidecarRows<Record>()
        /// they are many, and `query` is what the shown ones match
        var canSearch = false
        var query = ""
        var events: [Event] = []
        var needsSetUp = false
        var canAddDelivery = false
        var host: Host?
        var policy: Policy?
        var step: PolicyStep?
        var canStopManaging = false
    }

    /// The step of Fix that shows.
    struct Fix {
        /// The one key this step puts back, and which it is of how many.
        struct Key {
            let record: Record
            let number: Int
            let count: Int
        }

        let shown: KitShown
        let id: String
        /// a key is a step of its own, before the changes
        let key: Key?
        let canReplace: Bool
        /// what is applied together, once no key is left
        let changes: [Record]
        let canApply: Bool

        /// All that this step's yes decides, which has to have been on the
        /// screen: the one key, then the changes. Nil where it asks nothing,
        /// as while it is read.
        var asked: [String]? {
            if let key {
                return [id, "key", "\(key.number)", "\(key.count)"] + key.record.asked
            }
            guard canApply, shown.body == .content else { return nil }
            return [id, "changes"] + changes.flatMap(\.asked)
        }
    }

    /// The records to set at the domain's DNS host.
    struct Copy {
        /// the SdkSidecarMailRecordsAct* value they are of
        let act: String
        let isLoading: Bool
        let provider: String
        let applyUrl: String
        let applyHost: String
        let records: [Record]
    }

    /// What another device began of turning the mail on and never finished.
    struct Unfinished: Equatable {
        /// what `startAgain` is given
        var id = ""
        /// "" where its name isn't known
        var device = ""
        var canStartAgain = false
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarNetworkMail* value
    var mailState = ""
    var canTurnOn = false
    /// an Owner or Admin turned it off for the whole network, and `canTurnOn` is
    /// theirs alone
    var isTurnedOff = false
    var canTurnOff = false
    /// the network's own domains, whose MX records are in the person's DNS
    var ownDomains: [String] = []
    var unfinished: Unfinished?
    /// mail on this device alone, an SdkSidecarMailHere* value, and whether
    /// another device receives, an SdkSidecarMailOthers* one
    var hereState = ""
    var others = ""
    var canTurnOffHere = false
    var canTurnOnHere = false
    /// the device that has the mail doesn't receive now, and this one can in its
    /// place once the person confirmed that it is gone for good
    var canReceiveHere = false
    /// when mail starts to come in here, nil for nothing to wait for
    var startsAt: Date?
    var receiverName = ""
    var isChecking = false
    var canCheck = false
    var domains = SidecarRows<Domain>()
    var canSearch = false
    var page: Page?
    var fix: Fix?
    var copy: Copy?
    /// an SdkSidecarMailRecordsAct* value
    var act = ""
    var task = BurnerTask()

    var isBusy: Bool { task.isRunning }
    func isRunning(_ act: String) -> Bool { self.act == act && task.isRunning }
    var isTurningHere: Bool {
        isRunning(SdkSidecarMailRecordsActHereOff) || isRunning(SdkSidecarMailRecordsActHereOn)
    }
    var isReceivingHere: Bool { isRunning(SdkSidecarMailRecordsActReceiveHere) }

    /// All that a question about the mail says. One that was asked before any
    /// of it changed isn't answered any more.
    var asked: [String] {
        [mailState, "\(isTurnedOff)", hereState, others, "\(canReceiveHere)", unfinished?.id ?? "", unfinished?.device ?? ""] + ownDomains
    }
}

final class RecordsController: SidecarScreenController {
    private let records: SdkSidecarMailRecordsViewController

    /// `domain` is "" for the list of them.
    init?(_ source: SidecarSource, domain: String = "") {
        guard let records = source.sidecar.openMailRecordsViewController(source.api) else { return nil }
        self.records = records
        if !domain.isEmpty {
            records.showDomain(domain)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = records.add(RecordsChanged(changed))
        return { sub?.close() }
    }

    func start() { records.start() }
    func stop() { records.stop() }
    func close() { records.close() }

    func read(after held: RecordsScreen?) -> RecordsScreen? {
        guard let snapshot = records.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? RecordsScreen(), snapshot) { return next }
        return records.getSnapshotSince(0).flatMap { Self.next(RecordsScreen(), $0) }
    }

    private static func next(_ held: RecordsScreen, _ snapshot: SdkSidecarMailRecordsSnapshot) -> RecordsScreen? {
        var next = held
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.mailState = snapshot.mailState
        next.canTurnOn = snapshot.canTurnOn
        next.isTurnedOff = snapshot.turnedOff
        next.canTurnOff = snapshot.canTurnOff
        next.ownDomains = snapshot.ownDomains.map(sidecarStrings) ?? []
        next.unfinished = snapshot.unfinished.map {
            .init(id: $0.id_, device: $0.device, canStartAgain: $0.canStartAgain)
        }
        next.hereState = snapshot.hereState
        next.others = snapshot.others
        next.canTurnOffHere = snapshot.canTurnOffHere
        next.canTurnOnHere = snapshot.canTurnOnHere
        next.canReceiveHere = snapshot.canReceiveHere
        next.startsAt = sidecarDate(millis: snapshot.startsAtMillis)
        next.receiverName = snapshot.receiver?.name ?? ""
        next.isChecking = snapshot.checking
        next.canCheck = snapshot.canCheck
        next.canSearch = snapshot.canSearch
        next.fix = snapshot.fix.map { fix in
            .init(
                shown: KitShown(fix.read),
                id: fix.id_,
                key: fix.key.map { .init(record: .init($0), number: fix.keyNumber, count: fix.keyCount) },
                canReplace: fix.canReplace,
                changes: list(fix.changes),
                canApply: fix.canApply
            )
        }
        next.copy = snapshot.copyRecords.map {
            .init(
                act: $0.act,
                isLoading: $0.loading,
                provider: $0.provider,
                applyUrl: $0.applyUrl,
                applyHost: $0.applyHost,
                records: list($0.rows)
            )
        }
        next.act = snapshot.act
        next.task = BurnerTask(snapshot.task)
        if let page = snapshot.page, let domain = page.domain {
            guard let nextPage = Self.page(held.page, page, domain) else { return nil }
            next.page = nextPage
        } else {
            next.page = nil
        }
        let fits = next.domains.apply(snapshot.domainList) { snapshot.domains?.get($0).map(RecordsScreen.Domain.init) }
        return fits ? next : nil
    }

    private static func page(
        _ held: RecordsScreen.Page?,
        _ page: SdkSidecarMailDomainPage,
        _ domain: SdkSidecarMailDomainRow
    ) -> RecordsScreen.Page? {
        var next = held ?? RecordsScreen.Page(domain: .init(domain))
        next.domain = .init(domain)
        next.canFix = page.canFix
        next.canChange = page.canChange
        next.canSearch = page.canSearch
        next.query = page.query
        next.events = burnerValues(page.events?.len()) { index in
            page.events?.get(index).map {
                .init(
                    id: index,
                    purposeId: $0.purposeId,
                    actionId: $0.actionId,
                    stage: $0.stage,
                    happenedAt: sidecarDate(millis: $0.timeMillis)
                )
            }
        }
        next.needsSetUp = page.needsSetUp
        next.canAddDelivery = page.canAddDelivery
        next.host = page.host.map {
            .init(state: $0.state, reviewId: $0.reviewId, name: $0.host, owner: $0.owner, disclosureId: $0.disclosureId)
        }
        next.policy = page.policy.map {
            .init(
                isManaged: $0.managed,
                isLeaving: $0.leaving,
                stage: $0.stage,
                since: sidecarDate(millis: $0.sinceMillis),
                holdId: $0.holdId,
                holdCount: $0.holdCount,
                holdNetwork: $0.holdNetwork
            )
        }
        next.step = page.step.map {
            .init(
                isLoading: $0.loading,
                id: $0.id_,
                owner: $0.owner,
                current: $0.current,
                next: $0.next,
                record: $0.record
            )
        }
        next.canStopManaging = page.canStopManaging
        let fits = next.records.apply(page.recordList) { page.records?.get($0).map(RecordsScreen.Record.init) }
        return fits ? next : nil
    }

    private static func list(_ records: SdkSidecarMailDnsRecordList?) -> [RecordsScreen.Record] {
        burnerValues(records?.len()) { records?.get($0).map(RecordsScreen.Record.init) }
    }

    // MARK: what the person does. Each returns at once

    func retry() { records.refresh() }
    func checkNow() { records.checkNow() }
    /// For the whole network, for the first time or again.
    func turnOn() { records.turnOnMail() }
    func turnOff() { records.turnOffMail() }
    /// On this device alone.
    func turnOnHere() { records.turnOnHere() }
    /// In the place of a device that is gone for good, whose mail and addresses
    /// don't come along.
    func receiveHere() { records.receiveHere() }
    func turnOffHere() { records.turnOffHere() }
    /// This device in the place of the one that `id` is of.
    func startAgain(_ id: String) { records.startAgain(id) }
    func searchDomains(_ query: String) { records.searchDomains(query) }
    func loadMoreDomains() { records.loadMoreDomains() }
    func searchRecords(_ query: String) { records.searchRecords(query) }
    func loadMoreRecords() { records.loadMoreRecords() }

    func openFix() { records.openFix() }
    func closeFix() { records.closeFix() }
    func applyFix(_ id: String) { records.applyFix(id) }
    func replaceKey(_ key: String, of fixId: String) { records.replaceKey(fixId, key: key) }
    /// Leaves the key as it is, and goes on to what is left.
    func skipKey(_ key: String, of fixId: String) { records.skipKey(fixId, key: key) }

    /// `reviewId` names what the person read of the host.
    func allowHost(_ reviewId: String) { records.allowHost(reviewId) }
    func setUp(_ domain: String, withDelivery: Bool) { records.setUpDomain(domain, withDelivery: withDelivery) }
    func addDelivery(_ domain: String) { records.addDelivery(domain) }
    func closeCopy() { records.closeCopy() }
    /// The DNS host's own page opened: the check waits for the person's return.
    func openedProvider() { records.openedProvider() }

    func closeStep() { records.closeStep() }
    func copyStep(_ id: String) { records.copyStep(id) }
    func protect(_ domain: String) { records.protectDomain(domain) }
    func manage(_ domain: String) { records.manageDomain(domain) }
    func stopManaging(_ domain: String) { records.stopManaging(domain) }
}
