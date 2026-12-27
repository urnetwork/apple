//
//  MailListController.swift
//  URnetwork
//
//  A list of mail as plain values: every inbox together, one inbox, a group's
//  or a category's (DESIGN-UI B3, B4, B14, B20; sdk,
//  sidecar_mail_list_view_controller.go).
//

import Foundation
import URnetworkSdk

/// Which list a screen shows.
enum MailPlace: Hashable {
    /// every inbox and group together, the categories left out (Q-UI-7)
    case allInboxes
    /// one inbox; a group's names its repository
    case inbox(address: String, groupRepoId: String)
    /// every address of a category, by its label
    case category(label: String)
}

/// A message in a list. It is someone's mail, so it is never printed.
struct MailRow: SidecarRow, CustomStringConvertible {
    let id: String
    let version: Int64
    /// the sender's own claim, and the address that it is beside
    let senderName: String
    let senderAddress: String
    let senderInitial: String
    let senderColor: Int
    let subject: String
    let snippet: String
    let date: Date?
    let isUnread: Bool
    let isFlagged: Bool
    let attachmentCount: Int
    /// the inbox it is in, "" in a list of one address
    let inboxName: String
    /// an SdkSidecarMailLabel* value
    let label: String
    let code: String
    let codeText: String
    /// in Spam alone: an SdkSidecarMailSpam* value, and a whole percent, -1
    /// where that isn't known
    let spamReason: String
    let spamPercent: Int
    /// the model that found it, "" for none or an unknown one
    let spamModelName: String
    let isSpamReported: Bool
    /// Not spam is offered: the person didn't say themselves that it is
    let canNotSpam: Bool
    /// the rule that left its list with it, an SdkSidecarMailRule* name, ""
    /// for none
    let unsubscribedRuleId: String

    init(_ row: SdkSidecarMailRow) {
        id = row.key
        version = row.version
        senderName = row.senderName
        senderAddress = row.senderAddress
        senderInitial = row.senderInitial
        senderColor = row.senderColor
        subject = row.subject
        snippet = row.snippet
        date = sidecarDate(millis: row.timeMillis)
        isUnread = row.unread
        isFlagged = row.flagged
        attachmentCount = row.attachmentCount
        inboxName = row.inboxName
        label = row.label
        code = row.code
        codeText = row.codeText
        spamReason = row.spamReason
        spamPercent = row.spamPercent
        spamModelName = row.spamModelName
        isSpamReported = row.spamReported
        canNotSpam = row.canNotSpam
        unsubscribedRuleId = row.unsubscribedRuleId
    }

    var description: String { "MailRow" }
}

/// What became of a change to a message, until it is dismissed.
struct MailNotice: Equatable {
    let number: Int64
    /// an SdkSidecarMailChange* value, and an SdkSidecarMailNotice* one
    let change: String
    let state: String
    let isUndo: Bool
    let canUndo: Bool
    let isNotLearned: Bool
    /// it is in Spam and can be reported: nothing is without the person's answer
    let asksReport: Bool
    /// whom a report tells, an SdkSidecarMailReportTo* value
    let reportTo: String
    /// they have read what a report sends
    let isReportNoticeSeen: Bool
    /// what became of a report, an SdkSidecarMailReport* state, "" for none, and
    /// the approval that it waits for
    let reportState: String
    let reportApprovalId: String

    init(_ notice: SdkSidecarMailNotice) {
        number = notice.number
        change = notice.change
        state = notice.state
        isUndo = notice.undoes
        canUndo = notice.canUndo
        isNotLearned = notice.notLearned
        asksReport = notice.asksReport
        reportTo = notice.reportTo
        isReportNoticeSeen = notice.reportNoticeSeen
        reportState = notice.reportState
        reportApprovalId = notice.reportApprovalId
    }
}

struct MailListScreen: SidecarScreenValue {
    /// One address that All inboxes, or a category that was rotated, can be
    /// narrowed to.
    struct Chip: Equatable {
        let address: String
        let name: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// "" for All inboxes
    var name = ""
    /// an SdkSidecarMailInbox* value
    var inboxKind = ""
    var receives = true
    var unread: BurnerCount?
    /// an SdkSidecarMailFolder* value
    var folder = SdkSidecarMailFolderInbox
    var chips: [Chip] = []
    var chip = ""
    var canManage = false
    /// Edit inbox opens for it
    var canEditInbox = false
    var mail = SidecarRows<MailRow>()
    /// the day each message stands under, by its id
    var days: [String: String] = [:]
    /// several pages held none of this list's mail: it goes on when the person
    /// says so
    var isPaused = false
    /// some of it can't be read on this device
    var isUnreadable = false
    /// mail that the network's storage takes nothing of now. It is apart from
    /// `mail`: none of it opens, and its ids go to no call
    var waiting: [MailRow] = []
    /// more waits than `waiting` names, also where it names none
    var hasMoreWaiting = false
    /// nil in every other folder, and where Trash is emptied after its 30 days
    var trash: MailTrash?
    var notice: MailNotice?
}

/// What Trash keeps past its 30 days.
struct MailTrash: Equatable {
    /// an SdkSidecarMailTrash* value
    var state = ""
    /// the device that empties it is another one, "" where its name is not known
    var isElsewhere = false
    var deviceName = ""
    /// the messages that could not be erased whole
    var unerasedCount = 0

    /// Why messages stay and what helps, nil where the state names nothing.
    var words: String? {
        switch state {
        case SdkSidecarMailTrashEmptied:
            return nil
        case SdkSidecarMailTrashClock:
            guard isElsewhere else { return sidecarText("burner_trash_clock") }
            return deviceName.isEmpty ? sidecarText("burner_trash_clock_other") : sidecarText("burner_trash_clock_device", deviceName)
        case SdkSidecarMailTrashOffline:
            guard isElsewhere else { return sidecarText("burner_trash_offline") }
            return deviceName.isEmpty ? sidecarText("burner_trash_offline_other") : sidecarText("burner_trash_offline_device", deviceName)
        case SdkSidecarMailTrashBusy:
            return sidecarText("burner_trash_busy")
        case SdkSidecarMailTrashQueued:
            return sidecarText("burner_trash_queued")
        case SdkSidecarMailTrashUnreadable:
            return sidecarText("burner_trash_unreadable")
        default:
            return sidecarText("burner_trash_failed")
        }
    }

    var unerasedWords: String? {
        unerasedCount <= 0 ? nil : sidecarText("burner_trash_unerased", unerasedCount)
    }
}

extension MailListScreen {
    /// Nothing says so where none waits: a device that doesn't take the mail in
    /// can't know.
    var hasWaiting: Bool { !waiting.isEmpty || hasMoreWaiting }
}

final class MailListController: SidecarScreenController {
    private let list: SdkSidecarMailListViewController

    init?(_ source: SidecarSource, place: MailPlace) {
        guard let list = source.sidecar.openMailListViewController(source.api) else { return nil }
        self.list = list
        switch place {
        case .allInboxes:
            list.showAllInboxes()
        case .inbox(let address, let groupRepoId):
            if groupRepoId.isEmpty {
                list.showInbox(address)
            } else {
                list.showGroup(address, repoId: groupRepoId)
            }
        case .category(let label):
            list.showCategory(label)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = list.add(Changed(changed))
        return { sub?.close() }
    }

    func start() {
        // where the person is now: the days are theirs
        let zone = BurnerZone()
        list.setTimeZone(zone.name, offsetSeconds: zone.offsetSeconds)
        list.start()
    }

    func stop() { list.stop() }
    func close() { list.close() }

    func read(after held: MailListScreen?) -> MailListScreen? {
        guard let snapshot = list.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? MailListScreen(), snapshot) { return next }
        return list.getSnapshotSince(0).flatMap { Self.next(MailListScreen(), $0) }
    }

    private static func next(_ held: MailListScreen, _ snapshot: SdkSidecarMailListSnapshot) -> MailListScreen? {
        var next = held
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.name = snapshot.name
        next.inboxKind = snapshot.inboxKind
        next.receives = snapshot.receives
        next.unread = snapshot.unread.map(BurnerCount.init)
        next.folder = snapshot.folder
        next.chips = burnerValues(snapshot.chips?.len()) { index in
            snapshot.chips?.get(index).map { .init(address: $0.address, name: $0.name) }
        }
        next.chip = snapshot.chip
        next.canManage = snapshot.canManage
        next.canEditInbox = snapshot.canEditInbox
        next.isPaused = snapshot.paused
        next.isUnreadable = snapshot.unreadable
        next.waiting = burnerValues(snapshot.waiting?.len()) { snapshot.waiting?.get($0).map(MailRow.init) }
        next.hasMoreWaiting = snapshot.waitingMore
        next.trash = snapshot.trash.map {
            MailTrash(state: $0.state, isElsewhere: $0.elsewhere, deviceName: $0.deviceName, unerasedCount: $0.unerasedCount)
        }
        next.notice = snapshot.notice.map(MailNotice.init)
        guard next.mail.apply(snapshot.list, row: { snapshot.rows?.get($0).map(MailRow.init) }) else { return nil }
        next.days = [:]
        // each day counts the rows under it, from the first
        var index = 0
        for day in burnerValues(snapshot.days?.len(), { snapshot.days?.get($0) }) {
            for row in next.mail.rows.dropFirst(index).prefix(max(0, day.count)) {
                next.days[row.id] = day.day
            }
            index += max(0, day.count)
        }
        return next
    }

    // MARK: what the person does. Each returns at once

    func retry() { list.refresh() }
    func showFolder(_ folder: String) { list.showFolder(folder) }
    /// The list, narrowed to one of its chips; "" for every one.
    func narrow(_ address: String) { list.narrow(address) }
    func setAtNewest(_ isAtNewest: Bool) { list.setAtNewest(isAtNewest) }
    func goToNewest() { list.goToNewest() }
    func loadOlder() { list.loadOlder() }
    func loadNewer() { list.loadNewer() }
    func lookFurther() { list.lookFurther() }
    /// `change` is an SdkSidecarMailChange* value.
    func change(_ change: String, of id: String) { list.change(change, key: id) }
    func undo(_ notice: MailNotice) { list.undo(notice.number) }
    func dismiss(_ notice: MailNotice) { list.dismissNotice(notice.number) }
    func answerReport(_ notice: MailNotice, _ isReported: Bool) {
        list.answerSpamReport(notice.number, report: isReported)
    }

    /// The message beside one of the list's, "" for none. It works while the
    /// list is covered.
    func neighbor(of id: String, isOlder: Bool) -> String { list.neighborKey(id, older: isOlder) }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailListListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailListChanged() { changed() }
}

/// The lists that are open, so a message can show the one before it or after
/// it in the list it was opened from.
@MainActor
final class MailLists: ObservableObject {
    private struct Held {
        weak var controller: MailListController?
        var version: Int64
    }

    /// published as a list changes, since a message's neighbors change with it
    @Published private var lists: [BurnerRoute: Held] = [:]
    /// the ones on the screen
    @Published private var shown: Set<BurnerRoute> = []

    func isShown(_ route: BurnerRoute) -> Bool { shown.contains(route) }

    func show(_ route: BurnerRoute, _ isShown: Bool) {
        if isShown {
            shown.insert(route)
        } else {
            shown.remove(route)
        }
    }

    func note(_ route: BurnerRoute, _ controller: MailListController?, version: Int64) {
        lists = lists.filter { $0.value.controller != nil }
        lists[route] = Held(controller: controller, version: version)
    }

    /// "" for none.
    func neighbor(of id: String, in route: BurnerRoute, isOlder: Bool) -> String {
        lists[route]?.controller?.neighbor(of: id, isOlder: isOlder) ?? ""
    }
}
