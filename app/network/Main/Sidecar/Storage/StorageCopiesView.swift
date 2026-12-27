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
        .kitOnChange(of: StorageCopiesWords.takeOver(screen)) { words in
            if let words { KitAnnouncement.say(words) }
        }
    }

    @ViewBuilder
    private var takeOver: some View {
        if let words = StorageCopiesWords.takeOver(screen) {
            KitSection {
                if screen.takeOverId == SdkSidecarStorageTakeOverDone {
                    KitProgressLines(dot: .good, words: words)
                } else {
                    StorageBroughtBar(progress: screen.progress, holderName: screen.holderName, activity: words)
                }
            }
        }
    }

    @ViewBuilder
    private func group(_ id: String, title: String) -> some View {
        let rows = screen.rows.filter { $0.groupId == id }
        if !rows.isEmpty {
            KitSection(title: title) {
                KitRows(rows: rows) { row in
                    KitRow(
                        title: row.deviceName, supporting: StorageCopiesWords.row(row), end: end(row), isWhole: true
                    )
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
                askToTakeOver(row)
            }
            return row.canRemove ? .menu([use, remove], label: row.deviceName) : .act(use)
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

    private func askToTakeOver(_ row: StorageCopiesScreen.Row) {
        confirmation = KitConfirmation(
            title: sidecarText("storage_copy_take_over_title", sidecarName(row.deviceName)),
            message: StorageCopiesWords.takeOverQuestion(row, holderName: screen.holderName),
            action: KitAction(label: sidecarText("storage_copy_take_over"), isDanger: true) {
                controller?.takeOver(row)
            }
        )
    }
}

enum StorageCopiesWords {

    /// What a copy is for, and what is wrong with the device that has the
    /// storage.
    static func about(_ screen: StorageCopiesScreen) -> [String] {
        let holder = sidecarName(screen.holderName)
        var lines = [sidecarText("storage_copy_about", holder)]
        if screen.isHolderRemoved {
            lines.append(sidecarText("storage_copy_removed", holder))
        } else if let awaySince = screen.awaySince {
            lines.append(sidecarText("storage_copy_away", holder, until(awaySince)))
        }
        return lines
    }

    static func takeOver(_ screen: StorageCopiesScreen) -> String? {
        let device = sidecarName(screen.takeOverName)
        switch screen.takeOverId {
        case SdkSidecarStorageTakeOverRunning, SdkSidecarStorageTakeOverWaits:
            return sidecarText("storage_copy_taking_over", device)
        case SdkSidecarStorageTakeOverDone: return sidecarText("storage_copy_took_over", device)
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
        case SdkSidecarStorageCopyCurrent: return row.currentAt.map { sidecarText("storage_copy_current", until($0)) }
        case SdkSidecarStorageCopyBehind: return row.currentAt.map { sidecarText("storage_copy_behind", until($0)) }
        case SdkSidecarStorageCopyFull: return sidecarText("storage_copy_full", device)
        case SdkSidecarStorageCopyDamaged: return sidecarText("storage_copy_damaged")
        case SdkSidecarStorageCopyLeaving: return sidecarText("storage_copy_leaving")
        default: return nil
        }
    }

    /// What is lost by it: everything after the time that the copy has.
    static func takeOverQuestion(_ row: StorageCopiesScreen.Row, holderName: String) -> String {
        sidecarText(
            "storage_copy_take_over_body", sidecarName(row.deviceName), row.currentAt.map { until($0) } ?? "",
            sidecarName(holderName)
        )
    }

    /// The time, and of another day its date too: what was saved later that day
    /// isn't in the copy.
    static func until(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        calendar.isDate(date, inSameDayAs: now)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .abbreviated, time: .shortened)
    }
}
