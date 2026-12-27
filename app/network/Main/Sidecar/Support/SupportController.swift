//
//  SupportController.swift
//  URnetwork
//
//  The Support tab over the sdk's SidecarSupportViewController.
//

import Foundation
import URnetworkSdk

struct SupportScreen: SidecarScreenValue {
    struct File: Identifiable {
        let id: String
        let name: String
        let path: String
        let byteCount: Int64
        /// this device's logs, which have a row of their own and go while they
        /// are here, whatever the pictures' switch says
        var isDeviceLogs = false
    }

    /// The row "This device's logs", and the text that is shown.
    struct DeviceLogs: Equatable {
        /// an SdkSidecarSupportDeviceLogs*
        let stateId: String
        var partCount = 0
        var byteCount: Int64 = 0
        /// the message has room for one more file
        var canAdd = true
    }

    struct Row: SidecarRow {
        let id: String
        let version: Int64
        /// the item it belongs to, by support's number; "" while it has none
        let entry: String
        /// an SdkSidecarSupportSender*
        let senderId: String
        let agentName: String
        let showsSender: Bool
        let text: String
        let at: Date?
        let isUnread: Bool
        let files: [File]
        /// the events of the support bundle it carries, nil for none
        let bundleEventCount: Int64?
        let isItemEnd: Bool
        /// an SdkSidecarSupportStatus*
        let statusId: String
        let fixedVersion: String
        /// an SdkSidecarSupportOutbox*, "" for a message support has
        let outboxId: String
        let clientRef: String
        let canReply: Bool
        let canDelete: Bool
        let canResend: Bool
        let canDiscard: Bool
    }

    /// how many items stand at a status, an SdkSidecarSupportStatus*
    struct StatusCount {
        let statusId: String
        let count: Int
    }

    struct Attachments {
        var files: [File] = []
        var areFilesChecked = false
        var isBundleChecked = false
        var checkedCount = 0

        var pictures: [File] { files.filter { !$0.isDeviceLogs } }
        /// what goes with the message
        var going: [File] { files.filter { $0.isDeviceLogs || areFilesChecked } }
    }

    /// the support bundle whole, as support would read it
    struct Bundle {
        let shown: KitShown
        let eventCount: Int
        let omittedCount: Int
        let lines: [String]
    }

    struct Agents {
        var isKnown = false
        var mayWrite = false
        var mayAttach = false
        /// the network's policy keeps it off
        var isWriteOff = false
        var isAttachOff = false
        var isBusy = false
    }

    /// the erasure of the person's own record of an item they deleted
    struct Erasure {
        /// an SdkSidecarSupportErasure*
        let stateId: String
        let entry: String
        let isKeptByTeam: Bool
        /// it stopped for now, and this device goes on with it by itself
        var waits = false
        /// what this device couldn't read, which is still in the vault
        var unreadCount: Int64 = 0
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var rows = SidecarRows<Row>()
    /// the day each row stands under, empty where days don't show
    var days: [String: String] = [:]
    var showsFilters = false
    var unreadCount = 0
    /// the way to the oldest unread reply, an SdkSidecarSupportUnread*; empty
    /// for no link to it
    var unreadWayId = ""
    /// the row to go to; nil until the controller first asks for one
    var goal: KitWindowGoal?
    var statusCounts: [StatusCount] = []
    var filterStatusId = ""
    /// an SdkSidecarSupportBanner*
    var bannerId = ""
    /// an SdkSidecarSupportComposer*, and why it is closed
    var composerId = ""
    var closedReasonId = ""
    var canSend = false
    var isSending = false
    /// what the field holds, wherever `draftVersion` is another: the message
    /// was sent, or the last one came back
    var draft = ""
    var draftVersion: Int64 = 0
    var replyEntry = ""
    /// an SdkSidecarSupportRefused*
    var refusalId = ""
    var refusalDetail = ""
    var retryAt: Date?
    var notice: DisclosureText?
    var isNoticeBusy = false
    /// an SdkSidecarSupportNoticeError*
    var noticeErrorId = ""
    /// the message waits for the notice to be read
    var isNoticeWaiting = false
    var asksSecret = false
    var secretFileName = ""
    var attached = Attachments()
    var isAttaching = false
    var selection = Attachments()
    var isSelectionBusy = false
    /// an SdkSidecarSupportFileError*
    var selectionErrorId = ""
    var fileMaxCount = 0
    var bundle: Bundle?
    /// nil where the app has none to read
    var deviceLogs: DeviceLogs?
    var agents = Agents()
    /// the entries and the messages something is being done to
    var busyIds: Set<String> = []
    /// an SdkSidecarSupportAct*, and on what
    var failedActId = ""
    var failedId = ""
    var erasure: Erasure?
}

final class SupportController: SidecarScreenController, SupportWriter {
    private let support: SdkSidecarSupportViewController
    /// on the holder's queue
    private var isRunning = false

    private let lock = NSLock()
    /// the snapshot's when it was last read
    private var draftVersion: Int64 = 0
    /// what it was as a message came from before, until the snapshot has that
    private var restoredVersion: Int64?

    let isForm = false

    init?(_ source: SidecarSource) {
        guard let support = source.sidecar.openSupportViewController(source.api) else { return nil }
        self.support = support
        if let directory = SupportPictures.shared.directory {
            support.setFileRoot(directory.path)
        }
        support.setDeviceLogsHost(SupportDeviceLogs())
        let kept = SupportDraft.shared.take(by: self)
        if !kept.isEmpty {
            restore(kept)
        }
    }

    func restore(_ message: String) {
        lock.withLock { restoredVersion = draftVersion }
        support.restore(message)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = support.add(SupportChanges(changed))
        return { sub?.close() }
    }

    func start() {
        isRunning = true
        SupportDraft.shared.goOn(self)
        support.start()
    }

    /// The message outlives this controller, which may close now: the Mac
    /// makes a tab's screens again at each visit.
    func stop() {
        isRunning = false
        SupportDraft.shared.keep(support.save(), of: self)
        support.stop()
    }

    func close() {
        if isRunning {
            // its Sidecar ended under it
            isRunning = false
            SupportDraft.shared.keep(support.save(), of: self)
        }
        support.close()
        SupportPictures.shared.release(by: self)
    }

    func read(after held: SupportScreen?) -> SupportScreen? {
        let screen = sidecarRead(after: held, from: SupportScreen(), since: support.getSnapshotSince) { next, snapshot in
            Self.read(snapshot, into: &next)
        }
        if let screen {
            let files = screen.attached.files + screen.selection.files
            SupportPictures.shared.hold(
                Set(files.map(\.path)), by: self,
                isSettled: hasRestored(at: screen.draftVersion) && !screen.isSending && !screen.isSelectionBusy
            )
        }
        return screen
    }

    /// Whether the snapshot has the message from before. Until then it names
    /// none of that message's pictures.
    private func hasRestored(at version: Int64) -> Bool {
        lock.withLock {
            draftVersion = version
            if let restoredVersion, restoredVersion < version {
                self.restoredVersion = nil
            }
            return restoredVersion == nil
        }
    }

    private static func read(_ snapshot: SdkSidecarSupportSnapshot, into next: inout SupportScreen) -> Bool {
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.showsFilters = snapshot.showsFilters
        next.unreadCount = snapshot.counts?.unreadCount ?? 0
        next.unreadWayId = snapshot.unread?.directionId ?? ""
        next.goal = snapshot.scrollVersion == 0
            ? nil
            : KitWindowGoal(rowId: snapshot.scrollKey, ask: Int(snapshot.scrollVersion))
        next.statusCounts = statusCounts(snapshot.counts)
        next.filterStatusId = snapshot.filterStatusId
        next.bannerId = snapshot.bannerId
        next.composerId = snapshot.composerId
        next.closedReasonId = snapshot.closedReasonId
        next.canSend = snapshot.canSend
        next.isSending = snapshot.sending
        next.draft = snapshot.draft
        next.draftVersion = snapshot.draftVersion
        next.replyEntry = snapshot.replyEntry
        next.refusalId = snapshot.refusalId
        next.refusalDetail = snapshot.refusalDetail
        next.retryAt = sidecarDate(millis: snapshot.retryAtMillis)
        next.notice = snapshot.notice.map { DisclosureText($0) }
        next.isNoticeBusy = snapshot.noticeBusy
        next.noticeErrorId = snapshot.noticeErrorId
        next.isNoticeWaiting = snapshot.noticeWaits
        next.asksSecret = snapshot.asksSecret
        next.secretFileName = snapshot.secretFileName
        next.attached = .init(snapshot.attached)
        next.isAttaching = snapshot.attachOpen
        next.selection = .init(snapshot.selection)
        next.isSelectionBusy = snapshot.selectionBusy
        next.selectionErrorId = snapshot.selectionErrorId
        next.fileMaxCount = snapshot.fileMaxCount
        next.bundle = snapshot.bundle.map {
            .init(
                shown: KitShown($0.read),
                eventCount: Int($0.eventCount),
                omittedCount: Int($0.omittedCount),
                lines: $0.text.components(separatedBy: "\n")
            )
        }
        next.deviceLogs = snapshot.deviceLogs.map {
            .init(stateId: $0.stateId, partCount: $0.partCount, byteCount: $0.byteCount, canAdd: $0.canAdd)
        }
        next.agents = snapshot.agents.map {
            .init(
                isKnown: $0.known,
                mayWrite: $0.mayWrite,
                mayAttach: $0.mayAttach,
                isWriteOff: $0.networkWriteOff,
                isAttachOff: $0.networkAttachOff,
                isBusy: $0.busy
            )
        } ?? .init()
        next.busyIds = Set(snapshot.busyIds.map(sidecarStrings) ?? [])
        next.failedActId = snapshot.failedActId
        next.failedId = snapshot.failedId
        next.erasure = snapshot.erasure.flatMap {
            $0.stateId == SdkSidecarSupportErasureNone
                ? nil
                : .init(
                    stateId: $0.stateId, entry: $0.entry, isKeptByTeam: $0.teamKeepsRow, waits: $0.waits,
                    unreadCount: $0.unreadCount
                )
        }
        guard next.rows.apply(snapshot.list, row: { snapshot.rows?.get($0).map(SupportScreen.Row.init) }) else {
            return false
        }
        next.days = snapshot.showsDays ? SupportDays.names(next.rows.rows.map { (id: $0.id, at: $0.at) }) : [:]
        return true
    }

    private static func statusCounts(_ counts: SdkSidecarSupportCounts?) -> [SupportScreen.StatusCount] {
        guard let counts else { return [] }
        return [
            (SdkSidecarSupportStatusReceived, counts.receivedCount),
            (SdkSidecarSupportStatusInProgress, counts.inProgressCount),
            (SdkSidecarSupportStatusFixed, counts.fixedCount),
            (SdkSidecarSupportStatusNotPlanned, counts.notPlannedCount),
            (SdkSidecarSupportStatusClosed, counts.closedCount),
        ]
        .filter { 0 < $0.1 }
        .map { .init(statusId: $0.0, count: $0.1) }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { support.refresh() }
    func loadOlder() { support.loadOlder() }
    func loadNewer() { support.loadNewer() }
    func showUnread() { support.showUnread() }
    func setInView(_ inView: KitWindowInView) { support.setVisible(inView.firstId, lastKey: inView.lastId) }
    func setAtNewest(_ isAtNewest: Bool) { support.setAtNewest(isAtNewest) }
    func setFilter(_ statusId: String) { support.setFilter(statusId) }
    func search(_ query: String) { support.search(query) }
    func markSeen(_ row: SupportScreen.Row) { support.markSeen(row.id) }

    func setDraft(_ text: String) { support.setDraft(text) }
    func sendMessage() { support.send() }
    func sendAnyway() { support.sendAnyway() }
    func keepEditing() { support.keepEditing() }
    func reply(to entry: String) { support.reply(to: entry) }
    func clearReply() { support.clearReply() }

    func delete(entry: String) { support.delete(entry) }
    func resend(_ clientRef: String) { support.resend(clientRef) }
    func discard(_ clientRef: String) { support.discard(clientRef) }
    /// Of the item it was offered for, whichever delete ended last.
    func eraseRecord(of erasure: SupportScreen.Erasure) { support.eraseRecord(erasure.entry) }
    func closeErasure() { support.closeErasure() }

    func openedNotice(_ text: DisclosureText) {
        support.openedNotice(text.textVersion, textRevision: text.textRevision, locale: text.locale)
    }
    func acknowledge(_ text: DisclosureText) {
        support.acknowledgeNotice(text.textVersion, textRevision: text.textRevision, locale: text.locale)
    }
    func closeNotice() { support.closeNotice() }

    func openAttach() { support.openAttach() }
    func closeAttach() { support.closeAttach() }
    func attach() { support.attach() }
    func addFile(_ file: URL) { support.addFile(file.lastPathComponent, path: file.path) }
    func removeFile(_ file: SupportScreen.File) { support.removeFile(file.id) }
    func setFilesChecked(_ isChecked: Bool) { support.setFilesChecked(isChecked) }
    func setBundleChecked(_ isChecked: Bool) { support.setBundleChecked(isChecked) }
    func removeBundle() { support.removeBundle() }
    func readBundle() { support.readBundle() }
    func closeBundle() { support.closeBundle() }
    /// Reads them and shows them: nothing goes before the person saw it all.
    func readDeviceLogs() { support.readDeviceLogs() }
    func deviceLogsPart(_ index: Int) -> String { support.deviceLogsPart(index) }
    func addDeviceLogs() { support.addDeviceLogs() }
    func closeDeviceLogs() { support.closeDeviceLogs() }
    func removeDeviceLogs() { support.removeDeviceLogs() }
    func setAgents(mayWrite: Bool, mayAttach: Bool) { support.setAgents(mayWrite, mayAttach: mayAttach) }
}

/// The controller's listener, on an sdk thread.
private final class SupportChanges: NSObject, SdkSidecarSupportViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func supportChanged() {
        changed()
    }
}

private extension SupportScreen.Row {
    init(_ row: SdkSidecarSupportRow) {
        id = row.key
        version = row.version
        entry = row.entry
        senderId = row.senderId
        agentName = row.agentName
        showsSender = row.showsSender
        text = row.text
        at = sidecarDate(millis: row.atMillis)
        isUnread = row.unread
        files = SupportScreen.files(row.files)
        bundleEventCount = row.hasBundle ? row.bundleEventCount : nil
        isItemEnd = row.endsItem
        statusId = row.statusId
        fixedVersion = row.fixedVersion
        outboxId = row.outboxId
        clientRef = row.clientRef
        canReply = row.canReply
        canDelete = row.canDelete
        canResend = row.canResend
        canDiscard = row.canDiscard
    }
}

private extension SupportScreen {
    static func files(_ list: SdkSidecarSupportFileList?) -> [File] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            .init(
                id: $0.key, name: $0.name, path: $0.path, byteCount: $0.byteCount, isDeviceLogs: $0.deviceLogs
            )
        }
    }
}

private extension SupportScreen.Attachments {
    init(_ attached: SdkSidecarSupportAttachments?) {
        self.init(
            files: SupportScreen.files(attached?.files),
            areFilesChecked: attached?.filesChecked ?? false,
            isBundleChecked: attached?.bundleChecked ?? false,
            checkedCount: attached?.checkedCount ?? 0
        )
    }
}
