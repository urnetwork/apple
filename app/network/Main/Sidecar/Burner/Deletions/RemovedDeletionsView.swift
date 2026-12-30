//
//  RemovedDeletionsView.swift
//  URnetwork
//
//  "Deletions to check" (D-UI-102): for each removed device what it had
//  deleted, and the person's answer. Nothing is chosen ahead, and nothing here
//  is said to be deleted before it is.
//

import SwiftUI
import URnetworkSdk

struct RemovedDeletionsView: View {
    let onLeave: () -> Void

    var body: some View {
        SidecarScreen(open: RemovedDeletionsController.init) { screen, controller in
            RemovedDeletionsPage(screen: screen, controller: controller, onLeave: onLeave)
        }
    }
}

private struct RemovedDeletionsPage: View {
    let screen: RemovedDeletionsScreen?
    let controller: RemovedDeletionsController?
    let onLeave: () -> Void

    @State private var confirmation: KitConfirmation?
    /// the row that the question is about
    @State private var askedId = ""

    private var notice: String? { screen.flatMap(RemovedDeletionsWords.notice) }

    /// All of it is answered, and what came of the last answer is read.
    private var isOver: Bool { screen?.shown.body == .empty && notice == nil }

    var body: some View {
        KitScreen(title: sidecarText("removed_deletions_title")) {
            if let notice {
                KitSection {
                    KitMessage(
                        text: notice,
                        action: KitAction(label: String(localized: "Close")) { controller?.dismissNotice() },
                        isInCard: true
                    )
                }
            }
            if screen?.shown.body != .empty {
                KitRead(
                    shown: screen?.shown ?? .loading,
                    words: KitReadWords.page(empty: "", failed: sidecarText("removed_deletions_failed")),
                    onRetry: { controller?.refresh() }
                ) {
                    if let screen, !screen.rows.isEmpty {
                        KitPageNote(sidecarText("removed_deletions_intro"))
                        ForEach(screen.rows) { row in
                            deletion(row, of: screen)
                        }
                    }
                }
            }
        }
        .kitConfirmation($confirmation)
        .task(id: screen?.unlockNumber ?? 0) {
            // the system's own prompt, as for showing a password
            guard let number = screen?.unlockNumber, number != 0, let controller else { return }
            let isUnlocked = await BittensorDeviceAuthenticator()
                .authenticate(reason: sidecarText("removed_deletions_delete_title"))
            controller.unlocked(number, isUnlocked)
        }
        .onAppear { leave(isOver) }
        .kitOnChange(of: isOver) { leave($0) }
        .kitOnChange(of: screen?.rows.map(\.id)) { ids in
            // answered elsewhere: there is nothing to ask any more
            if confirmation != nil, ids?.contains(askedId) != true {
                confirmation = nil
            }
        }
        .kitOnChange(of: notice) { words in
            if let words { KitAnnouncement.say(words) }
        }
    }

    private func leave(_ isOver: Bool) {
        if isOver { onLeave() }
    }

    private func deletion(_ row: RemovedDeletionsScreen.Deletion, of screen: RemovedDeletionsScreen) -> some View {
        KitSection(title: RemovedDeletionsWords.device(row)) {
            KitGroup {
                if 0 < row.loginCount {
                    KitRow(
                        title: sidecarText("burner_logins"),
                        supporting: RemovedDeletionsWords.logins(row),
                        end: .value(row.loginCount.formatted()),
                        isWhole: true
                    )
                }
                if 0 < row.messageCount {
                    KitRow(title: sidecarText("programs_count_messages"), end: .value(row.messageCount.formatted()))
                }
            }
            answers(row, of: screen)
        }
    }

    /// Two answers of one weight.
    private func answers(_ row: RemovedDeletionsScreen.Deletion, of screen: RemovedDeletionsScreen) -> some View {
        let keep = KitButton(
            action: KitAction(
                label: sidecarText("removed_deletions_keep"), isEnabled: controller != nil && screen.canAnswer
            ) {
                controller?.keep(row)
            },
            isFullWidth: true,
            isBusy: screen.isBusy(row, with: SdkSidecarRemovedDeletionsActKeep)
        )
        let delete = KitButton(
            action: KitAction(
                label: sidecarText("removed_deletions_delete"), isEnabled: controller != nil && screen.canAnswer
            ) {
                ask(row)
            },
            isFullWidth: true,
            isBusy: screen.isBusy(row, with: SdkSidecarRemovedDeletionsActDelete)
        )
        return ViewThatFits(in: .horizontal) {
            KitEqualColumns(gap: KitSpace.s) {
                keep
                delete
            }
            VStack(spacing: KitSpace.s) {
                delete
                keep
            }
        }
    }

    /// The answer is about the row as it stands here now: the sdk does nothing
    /// where it came to more or less since.
    private func ask(_ row: RemovedDeletionsScreen.Deletion) {
        askedId = row.id
        confirmation = KitConfirmation(
            title: sidecarText("removed_deletions_delete_title"),
            message: sidecarText("removed_deletions_delete_body"),
            action: KitAction(label: sidecarText("removed_deletions_delete"), isDanger: true) {
                controller?.delete(row)
            }
        )
    }
}

/// The way to the page, on another one, where there is something to check.
struct RemovedDeletionsRow: View {
    /// it is also there where that couldn't be read
    var tellsFailed = false
    var isSelected = false
    let onOpen: () -> Void

    var body: some View {
        SidecarScreen(isPart: true, open: RemovedDeletionsController.init) { screen, _ in
            VStack(spacing: 0) {
                if let row = RemovedDeletionsWords.row(screen, tellsFailed: tellsFailed) {
                    KitSection {
                        KitGroup {
                            KitRow(
                                title: sidecarText("removed_deletions_title"),
                                supporting: row.failed,
                                end: .go(row.count),
                                isSelected: isSelected,
                                isWhole: true,
                                action: onOpen
                            )
                        }
                    }
                }
            }
        }
    }
}

enum RemovedDeletionsWords {
    static func device(_ row: RemovedDeletionsScreen.Deletion) -> String {
        row.deviceName.isEmpty
            ? KitRules.facts([sidecarText("remote_harnesses_unnamed"), row.shortId]) ?? ""
            : sidecarName(row.deviceName)
    }

    /// The names, each on a line of its own, and how many more there are.
    static func logins(_ row: RemovedDeletionsScreen.Deletion) -> String? {
        let more = 0 < row.loginMoreCount ? sidecarText("bridge_holds_more", row.loginMoreCount) : nil
        let lines = row.loginNames.map { sidecarName($0) } + [more].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// What the row that leads here says; nil where there is none.
    static func row(_ screen: RemovedDeletionsScreen?, tellsFailed: Bool) -> (count: String?, failed: String?)? {
        guard let screen else { return nil }
        switch screen.shown.body {
        case .content where !screen.rows.isEmpty:
            return (screen.rows.count.formatted(), nil)
        case .failed where tellsFailed:
            return (nil, sidecarText("removed_deletions_failed"))
        default:
            return nil
        }
    }

    /// What came of the last answer; nil for none, and where the person closed
    /// the unlock themselves.
    static func notice(_ screen: RemovedDeletionsScreen) -> String? {
        switch screen.noticeId {
        case SdkSidecarRemovedDeletionsNoticeNone: return nil
        case SdkSidecarRemovedDeletionsNoticeDeleted: return sidecarText("removed_deletions_deleted")
        case SdkSidecarRemovedDeletionsNoticeDeletedPart: return sidecarText("removed_deletions_deleted_part")
        case SdkSidecarRemovedDeletionsNoticeKept: return sidecarText("removed_deletions_kept")
        case SdkSidecarRemovedDeletionsNoticeChanged: return sidecarText("removed_deletions_changed")
        case SdkSidecarRemovedDeletionsNoticeCheck: return sidecarText("connections_check")
        default: break
        }
        switch screen.noticeErrorId {
        case SdkSidecarUnlockNoAgent, SdkSidecarUnlockNotInstalled, SdkSidecarUnlockUnsupported:
            // the same deletions stand on the person's other devices
            return sidecarText("approval_unlock_unsupported")
        default:
            return UnlockWords.refusal(screen.noticeErrorId)
        }
    }
}

// MARK: erased conversations

/// "Erased conversations to check" (D-UI-102), drawn like the page above.
struct HiddenTextsView: View {
    let onLeave: () -> Void

    var body: some View {
        SidecarScreen(open: { HiddenTextsController($0, entryIds: "") }) { screen, controller in
            HiddenTextsPage(screen: screen, controller: controller, onLeave: onLeave)
        }
    }
}

private struct HiddenTextsPage: View {
    let screen: HiddenTextsScreen?
    let controller: HiddenTextsController?
    let onLeave: () -> Void

    private var notice: String? { screen.flatMap(HiddenTextsWords.notice) }

    /// All of it is answered, and what came of the last answer is read.
    private var isOver: Bool { screen?.shown.body == .empty && notice == nil }

    var body: some View {
        KitScreen(title: sidecarText("hidden_texts_title")) {
            HiddenTextsList(screen: screen, controller: controller)
        }
        .onAppear { leave(isOver) }
        .kitOnChange(of: isOver) { leave($0) }
    }

    private func leave(_ isOver: Bool) {
        if isOver { onLeave() }
    }
}

/// The sheet over one hidden message of a thread, from its "Review".
struct HiddenTextOpening: ViewModifier {
    /// the message's entries, "" while no sheet is open
    @Binding var entryIds: String

    func body(content: Content) -> some View {
        content.signedInSheet(isPresented: Binding(
            get: { !entryIds.isEmpty },
            set: { isPresented in
                if !isPresented {
                    entryIds = ""
                }
            }
        )) {
            SidecarScreen(open: { [entryIds] in HiddenTextsController($0, entryIds: entryIds) }) { screen, controller in
                HiddenTextSheet(screen: screen, controller: controller, onClose: { entryIds = "" })
            }
        }
    }
}

private struct HiddenTextSheet: View {
    let screen: HiddenTextsScreen?
    let controller: HiddenTextsController?
    let onClose: () -> Void

    private var isOver: Bool { screen.map(HiddenTextsWords.closesSheet) ?? false }

    var body: some View {
        KitSheet(heading: sidecarText("hidden_texts_title")) {
            HiddenTextsList(screen: screen, controller: controller)
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Close"), run: onClose), isFullWidth: true)
        }
        .onAppear { close(isOver) }
        .kitOnChange(of: isOver) { close($0) }
    }

    private func close(_ isOver: Bool) {
        if isOver { onClose() }
    }
}

/// The last notice and an entry for each removed device, on the page and in
/// the sheet.
private struct HiddenTextsList: View {
    let screen: HiddenTextsScreen?
    let controller: HiddenTextsController?

    @State private var confirmation: KitConfirmation?
    /// the row that the question is about
    @State private var askedId = ""

    private var notice: String? { screen.flatMap(HiddenTextsWords.notice) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let notice {
                KitSection {
                    KitMessage(
                        text: notice,
                        action: KitAction(label: String(localized: "Close")) { controller?.dismissNotice() },
                        isInCard: true
                    )
                }
            }
            if screen?.shown.body != .empty {
                KitRead(
                    shown: screen?.shown ?? .loading,
                    words: KitReadWords.page(empty: "", failed: sidecarText("hidden_texts_failed")),
                    onRetry: { controller?.refresh() }
                ) {
                    if let screen, !screen.rows.isEmpty {
                        KitPageNote(sidecarText("hidden_texts_intro"))
                        ForEach(screen.rows) { row in
                            device(row, of: screen)
                        }
                    }
                }
            }
        }
        .kitConfirmation($confirmation)
        .kitOnChange(of: screen?.rows.map(\.id)) { ids in
            // answered elsewhere: there is nothing to ask any more
            if confirmation != nil, ids?.contains(askedId) != true {
                confirmation = nil
            }
        }
        .kitOnChange(of: notice) { words in
            if let words { KitAnnouncement.say(words) }
        }
    }

    private func device(_ row: HiddenTextsScreen.Device, of screen: HiddenTextsScreen) -> some View {
        KitSection(title: HiddenTextsWords.device(row)) {
            if !screen.isOneMessage {
                KitGroup {
                    KitRow(title: HiddenTextsWords.hidden(row), isWhole: true)
                }
            }
            answers(row, of: screen)
        }
    }

    /// Two answers of one weight, neither chosen ahead. The row is the one
    /// shown when the person pressed.
    private func answers(_ row: HiddenTextsScreen.Device, of screen: HiddenTextsScreen) -> some View {
        let keep = KitButton(
            action: KitAction(
                label: sidecarText(screen.isOneMessage ? "hidden_texts_keep_erased_one" : "hidden_texts_keep_erased"),
                isEnabled: controller != nil && screen.canAnswer
            ) {
                ask(row)
            },
            isFullWidth: true,
            isBusy: screen.isBusy(row, with: SdkSidecarHiddenTextsActErase)
        )
        let show = KitButton(
            action: KitAction(
                label: sidecarText(screen.isOneMessage ? "hidden_texts_show_one" : "hidden_texts_show"),
                isEnabled: controller != nil && screen.canAnswer
            ) {
                controller?.showAgain(row)
            },
            isFullWidth: true,
            isBusy: screen.isBusy(row, with: SdkSidecarHiddenTextsActShow)
        )
        return Group {
            if screen.canShow {
                ViewThatFits(in: .horizontal) {
                    KitEqualColumns(gap: KitSpace.s) {
                        keep
                        show
                    }
                    VStack(spacing: KitSpace.s) {
                        keep
                        show
                    }
                }
            } else {
                VStack(spacing: KitSpace.s) {
                    keep
                    KitPageNote(sidecarText("hidden_texts_other_device"))
                }
            }
        }
    }

    private func ask(_ row: HiddenTextsScreen.Device) {
        askedId = row.id
        confirmation = KitConfirmation(
            title: sidecarText("hidden_texts_erase_title"),
            message: sidecarText("hidden_texts_erase_body"),
            action: KitAction(label: sidecarText("hidden_texts_erase"), isDanger: true) {
                controller?.keepErased(row)
            }
        )
    }
}

/// The way to the page, on another one, where there is something to check.
struct HiddenTextsRow: View {
    /// it also says that it couldn't be read
    var tellsFailed = false
    let onOpen: () -> Void

    var body: some View {
        SidecarScreen(isPart: true, open: { HiddenTextsController($0, entryIds: "") }) { screen, controller in
            VStack(spacing: 0) {
                switch screen?.shown.body {
                case .content? where screen?.rows.isEmpty == false:
                    KitSection {
                        KitGroup {
                            KitRow(
                                title: sidecarText("hidden_texts_title"),
                                end: .go(screen?.rows.count.formatted()),
                                isWhole: true,
                                action: onOpen
                            )
                        }
                    }
                case .failed? where tellsFailed:
                    KitSection {
                        KitMessage(
                            text: sidecarText("hidden_texts_failed"),
                            action: KitAction(label: String(localized: "Try again")) { controller?.refresh() },
                            isInCard: true
                        )
                    }
                default:
                    EmptyView()
                }
            }
        }
    }
}

enum HiddenTextsWords {
    static func device(_ row: HiddenTextsScreen.Device) -> String {
        row.deviceName.isEmpty
            ? KitRules.facts([sidecarText("remote_harnesses_unnamed"), row.shortId]) ?? ""
            : sidecarName(row.deviceName)
    }

    static func hidden(_ row: HiddenTextsScreen.Device) -> String {
        0 < row.conversationCount
            ? sidecarText("hidden_texts_conversations", row.conversationCount)
            : sidecarText("hidden_texts_notes")
    }

    /// The sheet of one message goes once it is answered for good, and where
    /// there is nothing to ask or say any more. An answer that is only saved
    /// stays to be read.
    static func closesSheet(_ screen: HiddenTextsScreen) -> Bool {
        screen.noticeId == SdkSidecarHiddenTextsNoticeErased
            || screen.noticeId == SdkSidecarHiddenTextsNoticeShown
            || (screen.shown.body == .empty && screen.noticeId == SdkSidecarHiddenTextsNoticeNone)
    }

    /// What came of the last answer; nil for none.
    static func notice(_ screen: HiddenTextsScreen) -> String? {
        switch screen.noticeId {
        case SdkSidecarHiddenTextsNoticeNone: return nil
        case SdkSidecarHiddenTextsNoticeErased: return sidecarText("hidden_texts_erased")
        case SdkSidecarHiddenTextsNoticeShown: return sidecarText("hidden_texts_shown")
        case SdkSidecarHiddenTextsNoticeShownLater: return sidecarText("hidden_texts_shown_later")
        case SdkSidecarHiddenTextsNoticeChanged: return sidecarText("hidden_texts_changed")
        case SdkSidecarHiddenTextsNoticeCheck: return sidecarText("connections_check")
        default: break
        }
        switch screen.noticeErrorId {
        case SdkSidecarHiddenTextsErrorDevice: return sidecarText("hidden_texts_other_device")
        case SdkSidecarHiddenTextsErrorNotAdmin: return sidecarText("record_erase_error_not_admin")
        case SdkSidecarHiddenTextsErrorNotConfirmed: return sidecarText("record_erase_error_not_confirmed")
        default:
            return StorageWords.notReady(screen.noticeErrorId, deviceName: "") ?? sidecarText("connections_refused")
        }
    }
}
