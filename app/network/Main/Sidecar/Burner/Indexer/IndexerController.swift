//
//  IndexerController.swift
//  URnetwork
//
//  The mail indexer as plain values: the ways to have one, and the one that
//  stands (DESIGN-UI B10, B11; sdk,
//  sidecar_mail_indexer_view_controller.go).
//

import Foundation
import URnetworkSdk

struct IndexerScreen: SidecarScreenValue {
    /// The computer that can hold the network's storage.
    struct Store {
        let shown: KitShown
        let sidecarId: String
        let name: String
        let freeBytes: Int64
        let task: BurnerTask
    }

    struct Machine: Identifiable {
        /// its enclave
        let id: String
        let name: String
        /// the core's, "" for one it could not say
        let state: String
        let isUnreachable: Bool
        let stopCause: String
        let shape: String
        let provider: String
        let label: String
        /// 0 for not known
        let monthNanoUsd: Int64
        let keeperId: String
        let keeperName: String
        let reservedUntil: Date?
        let isReserveRenewed: Bool
        let isReserveKnown: Bool
        let task: BurnerTask
        /// an SdkSidecarModelTier*, and whether it is off, so that the enclave
        /// gets no new work
        let tierId: String
        let isTierOff: Bool
    }

    /// A device that answers searches.
    struct Searcher: Identifiable {
        /// its sidecar
        let id: String
        let name: String
        /// online, unreachable or busy; "" for not known
        let state: String
        let isOwn: Bool
        let memberId: String
        let member: String
        let isAllowed: Bool
        let task: BurnerTask
    }

    /// What the device says it would do, to confirm by its number.
    struct Review {
        /// 0 until the device answered
        let number: Int64
        /// an SdkSidecarMailIndexer* review
        let kind: String
        let name: String
        let provider: String
        /// who else can read the mail there, an SdkSidecarMailReaders*, where it is
        /// let into the person's own; "" for nobody
        let readersId: String
        let label: String
        let shape: String
        let isOn: Bool
        let keeperId: String
        /// the core's own words, in English
        let terms: String
        /// 0 for none, or not known
        let commitmentNanoUsd: Int64
        let canConfirm: Bool
        let errorId: String
        let task: BurnerTask
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarMailIndexer* value: only None offers another
    var indexer = ""
    /// an SdkSidecarBurnerAsk* value
    var ask = ""
    /// the same where the network keeps its own storage, so only a computer of its
    /// own receives mail at any hour; "" elsewhere
    var computerAsk = ""
    /// mail is off for the whole network, which is said in place of everything
    /// else; who can turn it on, an SdkSidecarBurnerAsk* value, "" while that
    /// isn't known; and whether it was on before
    var isMailOff = false
    var mailOffAsk = ""
    var isMailTurnedOff = false
    /// what every member is told, nil where no computer in a cloud receives the
    /// mail
    var notice: IndexerNotice?
    /// an SdkSidecarMailSaved* value, "" while it isn't known
    var savedMailId = ""
    var canShareMail = false
    var optionsShown = KitShown.loading
    /// SdkSidecarMailIndexer* ways, in their order
    var options: [String] = []
    var store: Store?
    var receiver = ""
    var hasProblem = false
    var isStorageFull = false
    var domains: [String] = []
    var machines: [Machine] = []
    var canChange = false
    var mailboxTask = BurnerTask()
    var searchShown = KitShown.loading
    var searchers: [Searcher] = []
    var review: Review?
}

extension IndexerScreen {
    /// The person lets it read their saved mail.
    var isMailShared: Bool { savedMailId == SdkSidecarMailSavedShared }
    /// Letting it into the mail waits until it is known who can read it there
    /// (canShareMail). Taking that back doesn't.
    var canStopMail: Bool { canShareMail || canChange && !mailboxTask.isRunning }

    /// Only an Owner can set one up, whoever else could elsewhere.
    var needsOwner: Bool { computerAsk == SdkSidecarBurnerAskOwner }
    var needsAdmin: Bool { computerAsk.isEmpty && ask == SdkSidecarBurnerAskAdmin }
}

final class IndexerController: SidecarScreenController {
    private let indexer: SdkSidecarMailIndexerViewController

    init?(_ source: SidecarSource) {
        guard let indexer = source.sidecar.openMailIndexerViewController(source.api) else { return nil }
        self.indexer = indexer
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = indexer.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { indexer.start() }
    func stop() { indexer.stop() }
    func close() { indexer.close() }

    /// A handful of rows, so its snapshot is always whole.
    func read(after held: IndexerScreen?) -> IndexerScreen? {
        guard let snapshot = indexer.getSnapshot(), snapshot.version != held?.version else { return nil }
        var next = IndexerScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.indexer = snapshot.indexer
        next.ask = snapshot.ask
        next.computerAsk = snapshot.computerAsk
        next.isMailOff = snapshot.mailOff
        next.mailOffAsk = snapshot.mailOffAsk
        next.isMailTurnedOff = snapshot.mailTurnedOff
        next.notice = snapshot.notice.map(IndexerNotice.init)
        next.savedMailId = snapshot.savedMail
        next.canShareMail = snapshot.canShareMail
        next.optionsShown = KitShown(snapshot.optionsRead)
        next.options = burnerValues(snapshot.options?.len()) { snapshot.options?.get($0)?.id_ }
        next.store = snapshot.store.map {
            .init(
                shown: KitShown($0.read),
                sidecarId: $0.sidecarId,
                name: $0.name,
                freeBytes: $0.freeBytes,
                task: BurnerTask($0.task)
            )
        }
        next.receiver = snapshot.receiver
        next.hasProblem = snapshot.receiverProblem
        next.isStorageFull = snapshot.storageFull
        next.domains = burnerValues(snapshot.domains?.len()) { snapshot.domains?.get($0) }
        next.machines = burnerValues(snapshot.machines?.len()) { snapshot.machines?.get($0).map(Self.machine) }
        next.canChange = snapshot.canChange
        next.mailboxTask = BurnerTask(snapshot.mailboxTask)
        next.searchShown = KitShown(snapshot.searchRead)
        next.searchers = burnerValues(snapshot.search?.len()) { index in
            snapshot.search?.get(index).map {
                .init(
                    id: $0.sidecarId,
                    name: $0.name,
                    state: $0.state,
                    isOwn: $0.own,
                    memberId: $0.memberId,
                    member: $0.member,
                    isAllowed: $0.allowed,
                    task: BurnerTask($0.task)
                )
            }
        }
        next.review = snapshot.review.map(Self.review)
        return next
    }

    private static func machine(_ machine: SdkSidecarMailIndexerMachine) -> IndexerScreen.Machine {
        .init(
            id: machine.enclaveId,
            name: machine.name,
            state: machine.state,
            isUnreachable: machine.unreachable,
            stopCause: machine.stopCause,
            shape: machine.shape,
            provider: machine.provider,
            label: machine.label.isEmpty ? machine.badge : machine.label,
            monthNanoUsd: machine.monthNanoUsd,
            keeperId: machine.keeperId,
            keeperName: machine.keeperName,
            reservedUntil: sidecarDate(millis: machine.reservedUntilMillis),
            isReserveRenewed: machine.reserveRenews,
            isReserveKnown: machine.reserveKnown,
            task: BurnerTask(machine.task),
            tierId: machine.tierId,
            isTierOff: machine.tierOff
        )
    }

    private static func review(_ review: SdkSidecarMailIndexerReview) -> IndexerScreen.Review {
        .init(
            number: review.number,
            kind: review.kind,
            name: review.name,
            provider: review.provider,
            readersId: review.readers,
            label: review.label,
            shape: review.shape,
            isOn: review.on,
            keeperId: review.keeperId,
            terms: review.terms,
            commitmentNanoUsd: review.commitmentKnown ? review.commitmentNanoUsd : 0,
            canConfirm: review.canConfirm,
            errorId: review.errorId,
            task: BurnerTask(review.task)
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { indexer.refresh() }
    /// `sidecarId` names the computer the person saw.
    func setUpStore(_ sidecarId: String) { indexer.setUpStore(sidecarId) }
    func reviewStop(_ enclaveId: String) { indexer.reviewStop(enclaveId) }
    func reviewDelete(_ enclaveId: String) { indexer.reviewDelete(enclaveId) }
    func reviewKeeper(_ enclaveId: String, _ sidecarId: String) { indexer.reviewKeeper(enclaveId, sidecarId: sidecarId) }
    func reviewMailbox(_ isOn: Bool) { indexer.reviewMailbox(isOn) }
    func confirm(_ number: Int64) { indexer.confirm(number) }
    func closeReview() { indexer.closeReview() }
    func setReserve(_ enclaveId: String, _ isOn: Bool) { indexer.setReserve(enclaveId, on: isOn) }
    func allowSearch(_ memberId: String, _ isAllowed: Bool) { indexer.allowSearch(memberId, allow: isAllowed) }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailIndexerListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailIndexerChanged() { changed() }
}
