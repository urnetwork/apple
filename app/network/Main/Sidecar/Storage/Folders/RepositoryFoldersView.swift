//
//  RepositoryFoldersView.swift
//  URnetwork
//
//  A repository > Rules for folders (decisions 1593 and 1595): who may change
//  files in which folders. Reading isn't held by them, which the page says in
//  every state.
//

import SwiftUI
import URnetworkSdk

struct RepositoryFoldersView: View {
    let key: String
    let name: String

    var body: some View {
        SidecarDetailScreen(
            open: { RepositoryFoldersController($0, key: key, name: name) },
            // one page for every folder: Back leaves it, and doesn't go through
            // the folders that were looked into
            detailId: { $0.folder == nil ? nil : "folder" },
            onCloseDetail: { $0.closeFolder() }
        ) { screen, controller in
            let screen = screen ?? RepositoryFoldersScreen(name: name)
            RepositoryFoldersPage(screen: screen, controller: controller)
                .modifier(RepositoryFoldersAsking(screen: screen, controller: controller, isInFront: screen.folder == nil))
        } detail: { screen, controller in
            if let folder = screen.folder {
                RepositoryFolderPage(folder: folder, screen: screen, controller: controller)
                    .modifier(RepositoryFoldersAsking(screen: screen, controller: controller, isInFront: true))
            }
        }
    }
}

/// The sheet of a rule and the question, over the page that is in front.
private struct RepositoryFoldersAsking: ViewModifier {
    let screen: RepositoryFoldersScreen
    let controller: RepositoryFoldersController?
    let isInFront: Bool

    func body(content: Content) -> some View {
        content
            .sidecarSheet(
                isInFront ? screen.sheet : nil, id: { "\($0.id)" }, onClose: { controller?.closeSheet() }
            ) {
                RepositoryFolderRuleSheet(sheet: $0, controller: controller)
            }
            .sidecarSheet(
                isInFront ? screen.question : nil, id: { "\($0.id)" }, onClose: { controller?.cancelQuestion() }
            ) { question in
                if let asks = RepositoryFoldersWords.asks(question, othersWrite: screen.othersWrite) {
                    SidecarQuestion(
                        title: asks.title, message: asks.message,
                        confirm: KitAction(label: asks.yes, isDanger: asks.isDanger) { controller?.confirm(question) },
                        onCancel: { controller?.cancelQuestion() }
                    )
                }
            }
    }
}

private struct RepositoryFoldersPage: View {
    let screen: RepositoryFoldersScreen
    let controller: RepositoryFoldersController?

    @State private var query = ""
    @State private var isMakingRepository = false
    @State private var madeWords: String?

    /// The sdk does nothing else while one of these stands.
    private var isIdle: Bool { controller != nil && screen.sheet == nil && screen.question == nil }

    var body: some View {
        let unread = sidecarText("storage_unread")
        KitScreen(title: sidecarText("repo_folders_title")) {
            KitPageNote(sidecarName(screen.name))
            RepositoryFoldersNotice(notice: screen.notice) { controller?.dismissNotice() }
            // who reads what holds before the rules are read, and when they can't be
            notes
            KitRead(
                shown: screen.shown,
                words: .page(empty: unread, failed: unread),
                onRetry: { controller?.refresh() }
            ) {
                if let closed = RepositoryFoldersWords.closed(screen.stateId) {
                    KitSection { KitMessage(text: closed, isInCard: true) }
                } else {
                    own
                    roles
                    rules
                    branches
                    breaches
                    people
                }
                history
            }
        }
        .sidecarSheet(isMakingRepository ? "new" : nil, id: { $0 }, onClose: { isMakingRepository = false }) { _ in
            SidecarScreen(open: StorageController.init) { storage, maker in
                if let repositories = storage?.repositories {
                    StorageRepositorySheet(repositories: repositories, controller: maker) {
                        isMakingRepository = false
                    }
                    .kitOnChange(of: repositories.answer) { answer in
                        if let answer, answer.refusalId.isEmpty {
                            madeWords = StorageRepositoryWords.answer(answer)
                        }
                    }
                } else {
                    KitSheet(heading: sidecarText("storage_repository_new")) {
                        KitSection { KitSkeleton(count: 1) }
                    } foot: {
                        KitButton(action: KitAction(label: String(localized: "Close")) { isMakingRepository = false })
                    }
                }
            }
        }
    }

    // MARK: what holds in every state

    @ViewBuilder
    private var notes: some View {
        ForEach(screen.noteIds, id: \.self) { noteId in
            KitPageNote(RepositoryFoldersWords.note(noteId))
            // files that not everybody may read need a repository of their own
            if noteId == SdkSidecarFoldersNoteReadsAll, screen.offersRepository {
                newRepository
            }
        }
    }

    private var newRepository: some View {
        KitSection {
            KitPlainNote(text: sidecarText("repo_folders_new_repository"))
            if let madeWords {
                KitMessage(
                    text: madeWords, action: KitAction(label: sidecarText("dismiss")) { self.madeWords = nil },
                    isInCard: true
                )
                .padding(.top, KitSpace.gap(.tight))
                .onAppear { KitAnnouncement.say(madeWords) }
            }
            KitButton(action: KitAction(label: sidecarText("storage_repository_new"), isEnabled: isIdle) {
                isMakingRepository = true
            })
            .padding(.top, KitSpace.gap(.tight))
        }
    }

    // MARK: the rules

    @ViewBuilder
    private var own: some View {
        if let own = screen.own {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    ForEach(RepositoryFoldersWords.own(own), id: \.self) { KitPlainText(text: $0) }
                }
            }
        }
    }

    @ViewBuilder
    private var roles: some View {
        if let words = RepositoryFoldersWords.roles(screen.roleChangeId) {
            KitSection {
                KitMessage(text: words, isInCard: true)
                if screen.roleChangeId == SdkSidecarFoldersRolesAsk {
                    KitButton(
                        action: KitAction(
                            label: sidecarText("repo_folders_roles_update"), isEnabled: isIdle && !screen.isUpdatingRole
                        ) { controller?.updateRoles() },
                        isBusy: screen.isUpdatingRole
                    )
                    .padding(.top, KitSpace.gap(.tight))
                }
            }
        }
    }

    @ViewBuilder
    private var rules: some View {
        KitSection(title: String(localized: "Rules")) {
            if screen.stateId == SdkSidecarFoldersFree {
                KitPlainNote(text: sidecarText("repo_folders_free"))
            } else {
                RepositoryFolderRules(rules: screen.rules, isIdle: isIdle, controller: controller)
            }
            if screen.canChange {
                KitButton(action: KitAction(label: sidecarText("repo_folders_start"), isEnabled: screen.canStart) {
                    controller?.startRule()
                })
                .padding(.top, KitSpace.gap(.tight))
            }
        }
        if screen.stateId == SdkSidecarFoldersHeld {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("repo_folders_others"),
                        // what holds and never the press, which asks first
                        end: screen.isSavingOthers
                            ? .busy : .toggle(isOn: screen.othersWrite) { controller?.askOthersWrite($0) },
                        isEnabled: isIdle && screen.canSetOthers,
                        isWhole: true
                    )
                }
                if screen.canLift {
                    KitButton(
                        action: KitAction(
                            label: sidecarText("repo_folders_lift"), isDanger: true, isEnabled: isIdle
                        ) { controller?.askToLift() },
                        weight: .text
                    )
                    .padding(.top, KitSpace.gap(.tight))
                }
            }
        }
    }

    // MARK: branches, and what went against the rules

    @ViewBuilder
    private var branches: some View {
        if !screen.branches.isEmpty {
            KitSection(title: sidecarText("skills_branches")) {
                KitRows(rows: screen.branches) { branch in
                    KitRow(
                        title: RepositoryFoldersWords.name(branch), supporting: RepositoryFoldersWords.state(branch),
                        end: end(branch), isWhole: true
                    )
                    .privacySensitive()
                }
            }
        }
    }

    private func end(_ branch: RepositoryFoldersScreen.Branch) -> KitEnd {
        if branch.isResetting { return .busy }
        guard branch.canReset else { return .none }
        return .act(KitAction(label: sidecarText("repo_folders_reset"), isDanger: true, isEnabled: isIdle) {
            controller?.askToReset(branch)
        })
    }

    @ViewBuilder
    private var breaches: some View {
        if 0 < screen.breachCount {
            KitSection(title: RepositoryFoldersWords.breaches(screen)) {
                KitPlainNote(text: sidecarText("repo_folders_breaches_note"))
                    .padding(.bottom, KitSpace.gap(.tight))
                KitRows(rows: screen.breaches) { breach in
                    KitRow(
                        title: RepositoryFoldersWords.title(breach), supporting: RepositoryFoldersWords.facts(breach),
                        isWhole: true
                    )
                    .privacySensitive()
                }
                if screen.canPutBack || screen.isPuttingBack {
                    KitButton(
                        action: KitAction(
                            label: sidecarText("repo_folders_put_back"), isEnabled: isIdle && !screen.isPuttingBack
                        ) { controller?.putBack() },
                        isBusy: screen.isPuttingBack
                    )
                    .padding(.top, KitSpace.gap(.tight))
                }
            }
        }
    }

    // MARK: people

    @ViewBuilder
    private var people: some View {
        KitSection(title: sidecarText("repo_folders_people")) {
            KitButton(action: KitAction(label: sidecarText("repo_folders_folder_look"), isEnabled: controller != nil) {
                controller?.openFolder("")
            })
            .padding(.bottom, KitSpace.gap(.tight))
            KitSearch(text: $query, label: sidecarText("team_people_search"))
                .padding(.bottom, KitSpace.gap(.tight))
            RepositoryFolderPeople(people: screen.people)
            if screen.hasMorePeople {
                KitButton(
                    action: KitAction(label: sidecarText("bot_run_show_more")) { controller?.loadMorePeople() },
                    weight: .text
                )
            }
        }
        .onChange(of: query) { controller?.searchPeople($0) }
    }

    @ViewBuilder
    private var history: some View {
        if !screen.changes.isEmpty {
            KitSection(title: sidecarText("repo_folders_changes")) {
                KitRows(rows: screen.changes) { change in
                    KitRow(
                        title: RepositoryFoldersWords.title(change), supporting: RepositoryFoldersWords.facts(change),
                        isWhole: true
                    )
                    .privacySensitive()
                }
            }
        }
    }
}

/// What came of the last act, until the person puts it away.
private struct RepositoryFoldersNotice: View {
    let notice: RepositoryFoldersScreen.Notice?
    let onDismiss: () -> Void

    var body: some View {
        if let words = notice.flatMap(RepositoryFoldersWords.notice) {
            KitSection {
                KitMessage(text: words, action: KitAction(label: sidecarText("dismiss"), run: onDismiss), isInCard: true)
                    .onAppear { KitAnnouncement.say(words) }
                    .kitOnChange(of: words) { KitAnnouncement.say($0) }
            }
        }
    }
}

private struct RepositoryFolderRules: View {
    let rules: [RepositoryFoldersScreen.Rule]
    let isIdle: Bool
    let controller: RepositoryFoldersController?

    var body: some View {
        KitRows(rows: rules) { rule in
            KitRow(
                title: RepositoryFoldersWords.name(rule.who), supporting: RepositoryFoldersWords.row(rule),
                end: end(rule), isWhole: true, action: rule.canChange && isIdle ? { controller?.edit(rule) } : nil
            )
            .privacySensitive()
        }
    }

    private func end(_ rule: RepositoryFoldersScreen.Rule) -> KitEnd {
        if rule.isChanging { return .busy }
        guard rule.canChange else { return .none }
        return .menu([
            KitAction(label: sidecarText("repo_folders_edit"), isEnabled: isIdle) { controller?.edit(rule) },
            KitAction(label: sidecarText("repo_folders_take_away"), isDanger: true, isEnabled: isIdle) {
                controller?.askToRemove(rule)
            },
        ], label: RepositoryFoldersWords.name(rule.who))
    }
}

private struct RepositoryFolderPeople: View {
    let people: [RepositoryFoldersScreen.Person]

    var body: some View {
        KitRows(rows: people) { person in
            KitRow(
                title: RepositoryFoldersWords.name(person), supporting: RepositoryFoldersWords.row(person), isWhole: true
            )
            .privacySensitive()
        }
    }
}

/// One folder: who may change files in it, and the folders inside.
private struct RepositoryFolderPage: View {
    let folder: RepositoryFoldersScreen.Folder
    let screen: RepositoryFoldersScreen
    let controller: RepositoryFoldersController?

    private var isIdle: Bool { controller != nil && screen.sheet == nil && screen.question == nil }

    var body: some View {
        KitScreen(title: RepositoryFoldersWords.title(of: folder.path)) {
            RepositoryFoldersNotice(notice: screen.notice) { controller?.dismissNotice() }
            KitPageNote(RepositoryFoldersWords.note(SdkSidecarFoldersNoteReadsAll))
            if folder.isEverybody {
                KitSection { KitPlainText(text: sidecarText("repo_folders_folder_everybody")) }
            } else if folder.writers.isEmpty, folder.partly.isEmpty {
                KitSection { KitPlainText(text: sidecarText("repo_folders_folder_nobody")) }
            } else {
                group(sidecarText("repo_folders_folder_writers"), folder.writers)
                group(sidecarText("repo_folders_folder_partly"), folder.partly)
            }
            if !folder.rules.isEmpty {
                KitSection(title: sidecarText("repo_folders_folder_rules")) {
                    RepositoryFolderRules(rules: folder.rules, isIdle: isIdle, controller: controller)
                }
            }
            if screen.canChange, !folder.path.isEmpty {
                KitSection {
                    KitButton(action: KitAction(label: sidecarText("repo_folders_start"), isEnabled: screen.canStart) {
                        controller?.startRule(for: folder.path)
                    })
                }
            }
            if let browse = folder.browse {
                KitSection {
                    RepositoryFolderBrowse(browse: browse) { controller?.openFolder($0) }
                }
            }
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ people: [RepositoryFoldersScreen.Person]) -> some View {
        if !people.isEmpty {
            KitSection(title: title) { RepositoryFolderPeople(people: people) }
        }
    }
}

/// The folders in a folder. A tap looks into one, and `onAdd` picks it.
struct RepositoryFolderBrowse: View {
    private struct Name: Identifiable {
        let id: String
    }

    let browse: RepositoryFoldersScreen.Browse
    var isEnabled = true
    var onAdd: ((String) -> Void)?
    let onOpen: (String) -> Void

    init(
        browse: RepositoryFoldersScreen.Browse, isEnabled: Bool = true, onAdd: ((String) -> Void)? = nil,
        onOpen: @escaping (String) -> Void
    ) {
        self.browse = browse
        self.isEnabled = isEnabled
        self.onAdd = onAdd
        self.onOpen = onOpen
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if let above = repositoryFolderAbove(browse.path) {
                KitGroup {
                    KitRow(
                        title: RepositoryFoldersWords.title(of: above), isEnabled: isEnabled, isWhole: true,
                        action: { onOpen(above) }
                    ) {
                        KitRowIcon(systemImage: "arrow.up")
                    }
                }
            }
            switch browse.readId {
            case SdkSidecarReadLoading:
                KitSkeleton(count: 2)
            case SdkSidecarReadContent:
                KitRows(rows: browse.names.map(Name.init)) { name in
                    row(name.id)
                }
                if browse.hasMore {
                    KitPlainNote(text: sidecarText("repo_folders_browse_more"))
                }
            case SdkSidecarReadEmpty:
                KitPlainNote(text: sidecarText("repo_folders_folder_none"))
            default:
                KitPlainNote(text: sidecarText("repo_folders_browse_unavailable"))
            }
        }
    }

    private func row(_ name: String) -> some View {
        let path = browse.path(of: name)
        return KitRow(
            title: sidecarName(name),
            end: onAdd.map { onAdd in .act(KitAction(label: sidecarText("add"), isEnabled: isEnabled) { onAdd(path) }) }
                ?? .go(),
            isEnabled: isEnabled, isWhole: true, action: { onOpen(path) }
        ) {
            KitRowIcon(systemImage: "folder")
        }
        .privacySensitive()
    }
}
