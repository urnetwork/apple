//
//  StorageCopiesView.swift
//  URnetwork
//
//  Account > Storage > Full copies (DESIGN-UI ST6): further devices that keep
//  everything the network stores, and taking the place of a holder that is lost.
//  A row says until when its copy has everything, and no more than that.
//

import SwiftUI
import URnetworkSdk

struct StorageCopiesView: View {
    var body: some View {
        SidecarScreen(open: StorageCopiesController.init) { screen, controller in
            StorageCopiesPage(screen: screen ?? StorageCopiesScreen(), controller: controller)
        }
    }
}

private struct StorageCopiesPage: View {
    let screen: StorageCopiesScreen
    let controller: StorageCopiesController?

    @State private var confirmation: KitConfirmation?

    var body: some View {
        let unread = sidecarText("storage_unread")
        KitScreen(title: sidecarText("storage_copy_title")) {
            StorageNotice(id: screen.noticeId, text: screen.noticeText) { controller?.dismissNotice() }
            KitRead(
                shown: screen.shown,
                words: .page(empty: unread, failed: unread),
                onRetry: { controller?.refresh() }
            ) {
                if screen.isOffered {
                    ForEach(StorageCopiesWords.about(screen), id: \.self) { KitPageNote($0) }
                    takeOver
                    group(SdkSidecarStorageCopyGroupCopies, title: sidecarText("storage_copy_title"))
                    group(SdkSidecarStorageCopyGroupOther, title: sidecarText("other_device_title"))
                } else {
                    KitPageNote(sidecarText("sidecar_state_unavailable"))
                }
            }
        }
        .kitConfirmation($confirmation)
        .storageOtherHolderQuestion(
            screen.otherHolder,
            keep: { controller?.keepOtherHolder() },
            confirm: { controller?.confirmHolderLost($0) }
        )
        .sidecarSheet(screen.question, id: \.key, onClose: { controller?.cancelTakeOver() }) { question in
            StorageTakeOverSheet(
                question: question, onCancel: { controller?.cancelTakeOver() }, onConfirm: { controller?.confirm(question) }
            )
        }
        .kitOnChange(of: StorageCopiesWords.takeOver(screen)) { words in
            if let words { KitAnnouncement.say(words) }
        }
    }

    @ViewBuilder
    private var takeOver: some View {
        if let words = StorageCopiesWords.takeOver(screen) {
            KitSection {
                if screen.takeOverId == SdkSidecarStorageTakeOverRunning {
                    StorageBroughtBar(progress: screen.progress, holderName: screen.holderName, activity: words)
                } else {
                    KitProgressLines(dot: .good, words: words)
                }
                if screen.takeOverId == SdkSidecarStorageTakeOverWaits { lost }
            }
        }
    }

    /// The storage moved, and the lost device still has access to the network
    /// until it is removed.
    @ViewBuilder
    private var lost: some View {
        let old = sidecarName(screen.takeOverOldName)
        KitPageNote(sidecarText("storage_copy_lost_stays", old))
        KitPageNote(OtherDevicesWords.signOut(screen.signOutHintId))
        // the device's unlock is the question
        KitButton(
            action: KitAction(
                label: sidecarText("storage_copy_lost_remove", old), isDanger: true,
                isEnabled: controller != nil && screen.actId.isEmpty
            ) { controller?.removeLost() },
            isBusy: screen.actId == SdkSidecarStorageCopyActionRemoveLost
        )
    }

    @ViewBuilder
    private func group(_ id: String, title: String) -> some View {
        let rows = screen.rows.filter { $0.groupId == id }
        if !rows.isEmpty {
            KitSection(title: title) {
                KitRows(rows: rows) { row in
                    VStack(alignment: .leading, spacing: 0) {
                        KitRow(
                            title: row.deviceName, supporting: StorageCopiesWords.row(row), end: end(row), isWhole: true
                        )
                        if row.leftOutCount != 0 {
                            StorageLeftOut()
                        }
                    }
                }
            }
        }
    }

    private func end(_ row: StorageCopiesScreen.Row) -> KitEnd {
        if !screen.actId.isEmpty, screen.actKey == row.id {
            return .busy
        }
        let isIdle = controller != nil && screen.actId.isEmpty
        let remove = KitAction(label: sidecarText("storage_copy_remove"), isDanger: true, isEnabled: isIdle) {
            askToRemove(row)
        }
        switch row.actionId {
        case SdkSidecarStorageCopyActionAdd:
            return .act(KitAction(label: sidecarText("storage_copy_add"), isEnabled: isIdle) {
                controller?.keep(on: row)
            })
        case SdkSidecarStorageCopyActionRemove:
            return .act(remove)
        case SdkSidecarStorageCopyActionTakeOver:
            let use = KitAction(label: sidecarText("storage_copy_take_over"), isDanger: true, isEnabled: isIdle) {
                controller?.askTakeOver(row)
            }
            return row.canRemove ? .menu([use, remove], label: row.deviceName) : .act(use)
        case SdkSidecarStorageCopyActionDelete:
            let delete = KitAction(label: sidecarText("storage_copy_delete"), isDanger: true, isEnabled: isIdle) {
                askToDelete(row)
            }
            return row.canRemove ? .menu([delete, remove], label: row.deviceName) : .act(delete)
        default:
            return .none
        }
    }

    private func askToRemove(_ row: StorageCopiesScreen.Row) {
        confirmation = KitConfirmation(
            title: sidecarText("storage_copy_remove_title", sidecarName(row.deviceName)),
            message: sidecarText("storage_copy_remove_body"),
            action: KitAction(label: sidecarText("storage_copy_remove"), isDanger: true) { controller?.remove(row) }
        )
    }

    private func askToDelete(_ row: StorageCopiesScreen.Row) {
        confirmation = StorageCopiesWords.deletion(of: row) { controller?.delete(row) }
    }
}

/// What the copy lacks is lost with the old device, so all of it is read before
/// the button can be pressed.
private struct StorageTakeOverSheet: View {
    let question: StorageCopiesScreen.TakeOver
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        KitSheet(
            heading: sidecarText("storage_copy_take_over_title", sidecarName(question.deviceName)),
            request: AnyHashable([String(question.version), question.signOutHintId])
        ) {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.l) {
                    KitPlainText(text: StorageCopiesWords.takeOverBody(question))
                    if let signOut = OtherDevicesWords.signOut(question.signOutHintId) {
                        KitPlainText(text: signOut)
                    }
                    KitPlainText(text: StorageCopiesWords.takeOverTime(question))
                }
                .padding(.horizontal, KitSpace.edge)
            }
            if question.leftOutCount != 0 {
                KitSection {
                    StorageLeftOut()
                }
            }
            if !question.isMissingKnown {
                KitSection {
                    KitProgressLines(
                        progress: .indefinite, dot: .working, words: sidecarText("storage_copy_take_over_checking")
                    )
                }
            } else if 0 < question.missingCount {
                KitSection {
                    VStack(alignment: .leading, spacing: KitSpace.s) {
                        KitPlainText(text: sidecarText("storage_copy_take_over_missing", question.missingCount))
                        ForEach(Array(question.missingNames.enumerated()), id: \.offset) { _, name in
                            KitPlainText(text: sidecarName(name))
                        }
                        if 0 < question.moreCount {
                            KitPlainText(text: sidecarText("storage_copy_take_over_missing_more", question.moreCount))
                        }
                    }
                    .padding(.horizontal, KitSpace.edge)
                }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onCancel),
                primary: KitAction(
                    label: sidecarText("storage_copy_take_over"), isDanger: true, isEnabled: question.canConfirm,
                    needsAll: true, run: onConfirm
                )
            )
        }
    }
}

enum StorageCopiesWords {

    /// What a copy is for, and what is wrong with the device that has the
    /// storage.
    static func about(_ screen: StorageCopiesScreen) -> [String] {
        // hosted storage is no device that can be lost, and has no full copies:
        // the page has one row, a copy that stayed
        guard screen.holderKindId != SdkSidecarStorageHolderHosted else { return [] }
        let holder = sidecarName(screen.holderName)
        var lines = [sidecarText("storage_copy_about", holder)]
        if screen.isHolderRemoved {
            lines.append(sidecarText("storage_copy_removed", holder))
        } else if let awaySince = screen.awaySince {
            lines.append(sidecarText("storage_copy_away", holder, until(awaySince)))
        }
        if screen.isHolderLocked {
            lines.append(sidecarText("storage_copy_holder_locked", holder))
        }
        return lines
    }

    static func takeOver(_ screen: StorageCopiesScreen) -> String? {
        let device = sidecarName(screen.takeOverName)
        switch screen.takeOverId {
        case SdkSidecarStorageTakeOverRunning: return sidecarText("storage_copy_taking_over", device)
        // the lost device that stays has a sentence of its own
        case SdkSidecarStorageTakeOverWaits, SdkSidecarStorageTakeOverDone:
            return sidecarText("storage_copy_took_over", device)
        default: return nil
        }
    }

    static func row(_ row: StorageCopiesScreen.Row) -> String? {
        KitRules.facts([
            row.isThisDevice ? String(localized: "This device") : nil,
            state(row),
            row.unreadCount == 0 ? nil : sidecarText("storage_copy_unread", row.unreadCount),
        ])
    }

    private static func state(_ row: StorageCopiesScreen.Row) -> String? {
        let device = sidecarName(row.deviceName)
        switch row.stateId {
        case SdkSidecarStorageCopyAsked: return sidecarText("storage_copy_asked", device)
        case SdkSidecarStorageCopyCopying:
            return sidecarText("storage_copy_copying", sidecarSize(row.doneByteCount), sidecarSize(row.totalByteCount))
        // what it lacks is said under the row
        case SdkSidecarStorageCopyCurrent, SdkSidecarStorageCopyPartial: return row.currentAt.map { sidecarText("storage_copy_current", until($0)) }
        case SdkSidecarStorageCopyBehind: return row.currentAt.map { sidecarText("storage_copy_behind", until($0)) }
        case SdkSidecarStorageCopyFull: return sidecarText("storage_copy_full", device)
        case SdkSidecarStorageCopyDamaged: return sidecarText("storage_copy_damaged")
        case SdkSidecarStorageCopyAhead: return sidecarText("storage_copy_ahead")
        case SdkSidecarStorageCopyLeft: return sidecarText("storage_copy_left")
        case SdkSidecarStorageCopyLeaving: return sidecarText("storage_copy_leaving")
        default: return nil
        }
    }

    /// The question before a copy goes with changes that may be nowhere else.
    static func deletion(of row: StorageCopiesScreen.Row, onYes: @escaping () -> Void) -> KitConfirmation {
        KitConfirmation(
            title: sidecarText("storage_copy_delete_title", sidecarName(row.deviceName)),
            message: sidecarText("storage_copy_delete_body"),
            action: KitAction(label: sidecarText("storage_copy_delete"), isDanger: true, run: onYes)
        )
    }

    static func takeOverBody(_ question: StorageCopiesScreen.TakeOver) -> String {
        sidecarText("storage_copy_take_over_body", sidecarName(question.deviceName), sidecarName(question.oldName))
    }

    /// What is lost by it: everything after the time that the copy has.
    static func takeOverTime(_ question: StorageCopiesScreen.TakeOver) -> String {
        question.currentAt.map { sidecarText("storage_copy_take_over_time", until($0), sidecarName(question.oldName)) }
            ?? sidecarText("storage_copy_take_over_unfinished")
    }

    /// The time, and of another day its date too: what was saved later that day
    /// isn't in the copy.
    static func until(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        calendar.isDate(date, inSameDayAs: now)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .abbreviated, time: .shortened)
    }
}
