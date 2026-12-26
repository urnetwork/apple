//
//  OldVersionsView.swift
//  URnetwork
//
//  Account > Storage > Old versions of files (DESIGN-UI ST19): where they are, a
//  folder at a time, how much room they take, and deleting them. What goes and
//  what stays is the sdk's check, which stands whole before the button. Nothing
//  is chosen for the person: no file, no folder, no time.
//

import SwiftUI
import URnetworkSdk

struct OldVersionsView: View {
    var body: some View {
        SidecarDetailScreen(
            open: OldVersionsController.init,
            detailId: { screen, _ in screen.folder?.id },
            canClose: { _ in true },
            // Back goes one folder up first, which the folder's page does
            asksToLeave: { $0.choice == nil && $0.folder?.path.isEmpty == false },
            onCloseDetail: { $0.closePlace() },
            innerId: { screen in screen.choice.map { ($0.isFolder ? "d " : "f ") + $0.path } },
            onCloseInner: { $0.clearChoice() }
        ) { screen, controller, _ in
            OldVersionsPlaces(screen: screen ?? OldVersionsScreen(), controller: controller)
        } detail: { screen, _, controller in
            if let folder = screen.folder {
                OldVersionsFolder(screen: screen, folder: folder, controller: controller)
            }
        } inner: { screen, controller in
            if let choice = screen.choice {
                OldVersionsCheck(choice: choice, controller: controller)
            }
        }
    }
}

private struct OldVersionsPlaces: View {
    let screen: OldVersionsScreen
    let controller: OldVersionsController?

    var body: some View {
        KitScreen(title: sidecarText("old_versions_title")) {
            KitPageNote(sidecarText("old_versions_intro"))
            KitSection {
                let unread = OldVersionsWords.unread(screen.shown)
                KitRead(
                    shown: screen.shown,
                    words: .page(empty: sidecarText("old_versions_none"), failed: unread, unavailable: unread),
                    onRetry: { controller?.refresh() }
                ) {
                    KitRows(rows: screen.places) { place in
                        KitRow(
                            title: OldVersionsWords.title(place),
                            supporting: place.isLocked ? sidecarText("old_versions_locked") : nil,
                            end: .go(),
                            isSelected: screen.folder?.place.id == place.id,
                            isWhole: true,
                            action: { controller?.open(place) }
                        )
                    }
                }
            }
            if screen.hasUnreadPlaces {
                KitSection {
                    KitStaleLine(text: sidecarText("old_versions_places_unread")) { controller?.refresh() }
                }
            }
            // where there is no place at all too
            if screen.hasGit {
                KitPageNote(sidecarText("old_versions_git"))
            }
        }
    }
}

/// One folder of a place, and the place's deletions.
private struct OldVersionsFolder: View {
    @Environment(\.sidecarIsLeaving) private var isLeaving

    let screen: OldVersionsScreen
    let folder: OldVersionsScreen.Folder
    let controller: OldVersionsController?

    @State private var confirmation: KitConfirmation?

    private var deleteLabel: String { sidecarText("old_versions_delete") }

    /// The open folder as a whole. The top is no folder that can be chosen.
    private var menu: [KitAction] {
        guard !folder.path.isEmpty, !folder.place.isLocked, folder.shown.body == .content else { return [] }
        return [KitAction(label: deleteLabel, isEnabled: controller != nil) {
            controller?.check(folder.path, isFolder: true)
        }]
    }

    var body: some View {
        KitScreen(title: OldVersionsWords.title(folder), menu: menu) {
            if let done = screen.done {
                KitSection {
                    KitMessage(
                        text: [sidecarAddress(done.path), OldVersionsWords.done(done)].joined(separator: "\n"),
                        action: KitAction(label: sidecarText("dismiss")) { controller?.clearDone() },
                        isInCard: true
                    )
                    .onAppear { KitAnnouncement.say(OldVersionsWords.done(done)) }
                }
            }
            ForEach(OldVersionsWords.notes(folder), id: \.self) { KitPageNote($0) }
            KitSection {
                let unread = OldVersionsWords.unread(folder.shown)
                KitRead(
                    shown: folder.shown,
                    words: .page(empty: sidecarText("old_versions_empty"), failed: unread, unavailable: unread),
                    onRetry: { controller?.refresh() }
                ) {
                    KitRows(rows: folder.rows, content: row)
                    if folder.hasMore {
                        KitButton(
                            action: KitAction(label: sidecarText("bot_run_show_more")) { controller?.showMore() },
                            weight: .text
                        )
                    }
                }
            }
            deletions
        }
        .kitConfirmation($confirmation)
        .kitOnChange(of: isLeaving.wrappedValue) { isAsked in
            guard isAsked else { return }
            isLeaving.wrappedValue = false
            controller?.openFolder(folder.parentPath)
        }
    }

    /// A folder opens, and a file is checked. A folder's own check is in its
    /// menu, and where an admin keeps every version there is none of either.
    private func row(_ row: OldVersionsScreen.Row) -> some View {
        let isLocked = folder.place.isLocked
        let title = sidecarName(row.name)
        let check = { () -> Void in controller?.check(row.path, isFolder: row.isFolder) }
        let end: KitEnd
        let action: (() -> Void)?
        if row.isFolder {
            end = isLocked ? .go() : .menu([KitAction(label: deleteLabel, run: check)], label: title)
            action = { controller?.openFolder(row.path) }
        } else {
            end = isLocked ? .none : .go()
            action = isLocked ? nil : check
        }
        return KitRow(
            title: title,
            supporting: OldVersionsWords.row(row),
            end: end,
            isSelected: screen.choice?.path == row.path && screen.choice?.isFolder == row.isFolder,
            isWhole: true,
            action: action,
            leading: { KitRowIcon(systemImage: row.isFolder ? "folder" : "doc") }
        )
    }

    @ViewBuilder
    private var deletions: some View {
        if !screen.deletions.isEmpty {
            KitSection(title: sidecarText("old_versions_deletions")) {
                KitRows(rows: screen.deletions) { deletion in
                    KitRow(
                        title: OldVersionsWords.title(deletion),
                        supporting: OldVersionsWords.supporting(deletion),
                        end: deletion.isStopping
                            ? .busy
                            : deletion.canStop
                                ? .act(KitAction(label: sidecarText("old_versions_stop")) { askToStop(deletion) })
                                : .none,
                        isWhole: true
                    )
                }
            }
        }
        if screen.hasUnreadDeletions {
            KitSection {
                KitStaleLine(text: sidecarText("old_versions_deletions_unread")) { controller?.refresh() }
            }
        }
    }

    private func askToStop(_ deletion: OldVersionsScreen.Deletion) {
        confirmation = KitConfirmation(
            title: sidecarText("old_versions_stop_title"),
            message: sidecarText("old_versions_stop_line"),
            action: KitAction(label: sidecarText("old_versions_stop_yes")) { controller?.stopDeletion(deletion.id) }
        )
    }
}

/// What deleting the old versions of one file or folder does, what stays, and
/// the yes. Delete waits until the page's end was on the screen, so all that
/// stays was passed on the way to it.
private struct OldVersionsCheck: View {
    @EnvironmentObject private var fields: SidecarFields

    let choice: OldVersionsScreen.Choice
    let controller: OldVersionsController?

    /// the check whose files are all shown
    @State private var allFilesKey: String?

    private static let filesShown = 10

    private var isChecked: Bool { !choice.checkKey.isEmpty }
    /// nothing is typed for a button that stays off
    private var canType: Bool { !choice.isDeleting && OldVersionsWords.isTold(choice) }

    /// What was typed is of this check alone, and the word of this time too.
    private var name: Binding<String> { fields.binding("name \(choice.checkKey)", "") }
    private var word: Binding<String> { fields.binding("word \(choice.checkKey) \(choice.whenId)", "") }

    var body: some View {
        KitScreen(title: sidecarText("old_versions_check_title")) {
            KitSection {
                KitGroup {
                    KitCardText(text: choice.path, isExact: true, isLarge: true)
                    if isChecked {
                        KitCardText(text: OldVersionsWords.goes(choice).joined(separator: "\n"))
                    }
                }
            }
            if isChecked {
                checked
                KitRequestEnd()
            } else if choice.isChecking {
                KitPageNote(sidecarText("old_versions_checking"))
                KitSection { KitSkeleton(count: 3) }
            } else if let reason = OldVersionsWords.reason(choice) {
                KitSection {
                    KitMessage(
                        text: reason,
                        action: KitAction(label: sidecarText("compute_pay_check"), isEnabled: controller != nil) {
                            controller?.check(choice.path, isFolder: choice.isFolder)
                        },
                        isInCard: true
                    )
                    .onAppear { KitAnnouncement.say(reason) }
                }
            }
        }
        .kitFoot(isShown: isChecked, request: AnyHashable(choice.checkKey)) { foot }
    }

    @ViewBuilder
    private var checked: some View {
        if choice.isFolder {
            files
        }
        let stays = OldVersionsWords.stays(choice)
        if !stays.isEmpty {
            KitSection(title: sidecarText("old_versions_stays")) {
                KitGroup {
                    ForEach(stays, id: \.self) { KitCardText(text: $0) }
                }
            }
        }
        KitSection(title: sidecarText("old_versions_when")) {
            KitGroup {
                ForEach(OldVersionsWords.whens, id: \.id) { when in
                    KitRow(
                        title: sidecarText(when.wordsId),
                        end: .choice(isChosen: choice.whenId == when.id),
                        isEnabled: !choice.isDeleting,
                        isWhole: true,
                        action: { controller?.setWhen(when.id) }
                    )
                }
            }
        }
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                ExactTextField(
                    label: sidecarText("old_versions_type_name", sidecarName(choice.confirmName)),
                    text: name, isEnabled: canType
                )
                if !choice.confirmWord.isEmpty {
                    ExactTextField(
                        label: sidecarText("old_versions_type_word", sidecarName(choice.confirmWord)),
                        text: word, isEnabled: canType
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var files: some View {
        let isWhole = choice.files.count <= Self.filesShown || allFilesKey == choice.checkKey
        KitSection(title: OldVersionsWords.files(choice.fileCount)) {
            KitRows(rows: isWhole ? choice.files : Array(choice.files.prefix(Self.filesShown))) { file in
                KitRow(title: sidecarAddress(file.path), supporting: OldVersionsWords.file(file), isWhole: true)
            }
            if !isWhole {
                KitButton(
                    action: KitAction(
                        label: sidecarText("old_versions_more", Int64(choice.files.count - Self.filesShown))
                    ) { allFilesKey = choice.checkKey },
                    weight: .text
                )
            }
        }
    }

    private var foot: some View {
        // whether what was typed is right is the sdk's answer, for each letter
        let canDelete = canType
            && controller?.canDelete(choice, name: name.wrappedValue, word: word.wrappedValue) == true
        return VStack(alignment: .leading, spacing: KitSpace.s) {
            if let reason = OldVersionsWords.reason(choice) {
                KitNote(text: reason, tone: .danger)
                    // it came while the person was at the button
                    .onAppear { KitAnnouncement.say(reason) }
            }
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !choice.isDeleting) {
                    controller?.clearChoice()
                },
                primary: KitAction(
                    label: sidecarText("old_versions_delete"), isDanger: true, isEnabled: canDelete, needsAll: true
                ) {
                    controller?.delete(choice, name: name.wrappedValue, word: word.wrappedValue)
                },
                isBusy: choice.isDeleting
            )
        }
    }
}
