//
//  MailListView.swift
//  URnetwork
//
//  A list of mail (DESIGN-UI B3, B4, B14, B20): its search, its folders or the
//  addresses it can be narrowed to, and its messages by day.
//

import SwiftUI
import URnetworkSdk

struct MailListView: View {
    @EnvironmentObject private var lists: MailLists

    let place: MailPlace
    let route: BurnerRoute
    let open: SidecarOpen<BurnerRoute>

    var body: some View {
        SidecarScreen(open: { MailListController($0, place: place) }) { screen, controller in
            MailListPage(screen: screen, controller: controller, place: place, open: open)
                // a message opened from here shows its neighbors
                .kitOnChange(of: screen?.version) { version in
                    lists.note(route, controller, version: version ?? 0)
                }
                .onAppear { lists.show(route, true) }
                .onDisappear { lists.show(route, false) }
        }
    }
}

private struct MailListPage: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let screen: MailListScreen?
    let controller: MailListController?
    let place: MailPlace
    let open: SidecarOpen<BurnerRoute>

    @State private var isEditing = false
    /// the address is gone, and this list with it
    @State private var isDeleted = false

    private var shown: KitShown { screen?.shown ?? .loading }

    /// the inbox's or the group's address, "" for the other lists
    private var address: String {
        if case .inbox(let address, _) = place { return address }
        return ""
    }

    private var groupRepoId: String {
        if case .inbox(_, let groupRepoId) = place { return groupRepoId }
        return ""
    }

    var body: some View {
        list
            .mailNotice(
                screen?.notice, onUndo: { controller?.undo($0) }, onDismiss: { controller?.dismiss($0) },
                onReport: { controller?.answerReport($0, $1) }
            )
            .burnerFoot(isShown: screen?.isPaused == true) {
                // several pages held none of this list's mail: the person says
                // whether to look on
                KitButton(
                    action: KitAction(label: sidecarText("burner_look_further")) { controller?.lookFurther() },
                    isFullWidth: true
                )
            }
            .kitPage(title: title, action: newMessage, menu: menu)
            .burnerSheet(isEditing ? address : nil, onClose: { isEditing = false }, onGone: {
                if isDeleted {
                    open.close()
                }
            }) { address in
                InboxEditSheet(address: address) { isDeleted in
                    self.isDeleted = isDeleted
                    isEditing = false
                }
            }
    }

    @ViewBuilder
    private var list: some View {
        if let screen, screen.shown.body == .content, !screen.mail.rows.isEmpty {
            KitWindowList(
                rows: screen.mail,
                newest: .first,
                failed: sidecarText("burner_more_failed"),
                group: { BurnerDay.title(screen.days[$0.id] ?? "") },
                onOlder: { controller?.loadOlder() },
                onNewer: { controller?.loadNewer() },
                onAtNewest: { controller?.setAtNewest($0) }
            ) { row in
                MailRowView(
                    row: row,
                    day: screen.days[row.id] ?? "",
                    isSelected: open.selected == .message(id: row.id),
                    onOpen: Press.openMessage(row.id) { open($0) },
                    onNotSpam: row.canNotSpam
                        ? { controller?.change(SdkSidecarMailChangeNotSpam, of: row.id) } : nil
                )
            } head: {
                head
            }
            // another folder starts at its newest mail
            .id(screen.folder + " " + screen.chip)
        } else {
            KitColumn {
                head
            }
        }
    }

    // MARK: the bar

    private var title: String {
        if place == .allInboxes {
            return sidecarText("burner_all_inboxes")
        }
        let name = screen?.name ?? ""
        if name.isEmpty, address.isEmpty {
            return sidecarText("burner_folder_inbox")
        }
        return burnerAddress(name.isEmpty ? address : name)
    }

    private var newMessage: KitAction? {
        // a message from a category's address waits for the core (AN-71)
        if case .category = place { return nil }
        // the home beside All inboxes has the same button
        if place == .allInboxes, open.isHomeBeside { return nil }
        guard let screen, screen.shown.body != .unavailable else { return nil }
        return KitAction(label: sidecarText("burner_new_message"), systemImage: "square.and.pencil") {
            open(.compose(from: address))
        }
    }

    private var menu: [KitAction] {
        guard let screen, place != .allInboxes else { return [] }
        let tools = KitAction(label: sidecarText("burner_mail_tools")) {
            open(.mailTools(address: address, groupRepoId: groupRepoId))
        }
        let edit = KitAction(label: sidecarText("burner_edit_inbox")) { isEditing = true }
        let trash = KitAction(label: sidecarText("burner_folder_trash")) {
            controller?.showFolder(SdkSidecarMailFolderTrash)
        }
        return [
            screen.canManage && !address.isEmpty ? tools : nil,
            screen.canEditInbox && !address.isEmpty ? edit : nil,
            trash,
        ].compactMap { $0 }
    }

    // MARK: what stands over the messages

    @ViewBuilder
    private var head: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: searchWords,
                    action: { open(search) },
                    leading: { KitRowIcon(systemImage: "magnifyingglass") }
                )
            }
        }
        if let screen {
            picker(screen)
            if let facts = facts(screen) {
                KitNote(text: facts)
                    .padding(.top, KitSpace.gap(.tight))
            }
            if screen.folder == SdkSidecarMailFolderSpam, screen.canManage, !address.isEmpty {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("burner_cleanup_spam"),
                            end: .go(),
                            action: { open(.cleanup(isSpam: true)) }
                        )
                    }
                }
            }
            if screen.isUnreadable {
                KitNote(text: sidecarText("burner_unreadable"))
                    .padding(.top, KitSpace.gap(.tight))
            }
            ForEach([screen.trash?.words, screen.trash?.unerasedWords].compactMap { $0 }, id: \.self) { words in
                KitNote(text: words)
                    .padding(.top, KitSpace.gap(.tight))
            }
        }
        if let screen, screen.hasWaiting {
            MailWaiting(rows: screen.waiting, hasMore: screen.hasMoreWaiting) {
                deepLinkRouter.open(.place(.account([.sidecar(.storage(.takeout))])))
            }
        }
        KitRead(
            shown: shown,
            words: burnerReadWords(
                shown,
                empty: sidecarText("burner_no_mail"),
                unavailable: shown.errorId == SdkSidecarMailErrorGroup ? sidecarText("burner_group_unavailable") : nil
            ),
            skeletonCount: 6,
            onRetry: { controller?.retry() }
        ) {}
            .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
    }

    private var searchWords: String {
        let name = screen?.name ?? ""
        let shownName = name.isEmpty ? address : name
        return place == .allInboxes || shownName.isEmpty
            ? sidecarText("burner_search_all")
            : sidecarText("burner_search_one", burnerAddress(shownName))
    }

    private var search: BurnerRoute {
        switch place {
        case .allInboxes:
            return .search()
        case .inbox(let address, let groupRepoId):
            return .search(address: address, groupRepoId: groupRepoId)
        case .category(let label):
            return .search(category: label)
        }
    }

    /// The folders of one list, and the addresses that All inboxes or a
    /// category can be narrowed to.
    @ViewBuilder
    private func picker(_ screen: MailListScreen) -> some View {
        if place != .allInboxes {
            // the trash stands with them while it shows
            let folders = [
                SdkSidecarMailFolderInbox, SdkSidecarMailFolderSent, SdkSidecarMailFolderSpam,
                SdkSidecarMailFolderArchive,
            ] + (screen.folder == SdkSidecarMailFolderTrash ? [SdkSidecarMailFolderTrash] : [])
            KitSection {
                KitFilters(
                    options: folders.map { KitOption(id: $0, label: MailWords.folder($0)) },
                    selected: [screen.folder],
                    onToggle: { folder in
                        // the one that shows goes back to its newest mail
                        if folder == screen.folder {
                            controller?.goToNewest()
                        } else {
                            controller?.showFolder(folder)
                        }
                    }
                )
            }
        }
        if !screen.chips.isEmpty {
            KitSection {
                KitFilters(
                    options: [KitOption(id: "", label: sidecarText("burner_all"))]
                        + screen.chips.map { KitOption(id: $0.address, label: burnerAddress($0.name)) },
                    selected: [screen.chip],
                    onToggle: { address in
                        controller?.narrow(address == screen.chip ? "" : address)
                    }
                )
            }
        }
    }

    private func facts(_ screen: MailListScreen) -> String? {
        let kind: String?
        switch screen.inboxKind {
        case SdkSidecarMailInboxMain:
            kind = sidecarText("burner_inbox_main")
        case SdkSidecarMailInboxAgent:
            kind = sidecarText("burner_inbox_agent")
        default:
            kind = nil
        }
        return KitRules.facts([
            kind,
            screen.receives ? nil : sidecarText("burner_not_receiving"),
            screen.unread.flatMap { $0.isAny ? sidecarText("burner_unread_mark") + " " + $0.words : nil },
        ])
    }
}
