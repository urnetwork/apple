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
