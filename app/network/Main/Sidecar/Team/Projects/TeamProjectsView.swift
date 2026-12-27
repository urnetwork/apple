//
//  TeamProjectsView.swift
//  URnetwork
//
//  Account > Team > Repositories: what the Team's people show each other, and
//  asking for access to one. Asking gives nothing away: whoever the repository
//  belongs to answers.
//

import SwiftUI
import URnetworkSdk

struct TeamProjectsView: View {
    let open: SidecarAccountOpen

    var body: some View {
        SidecarScreen(open: { TeamProjectsController($0) }) { screen, controller in
            TeamProjectsPage(
                screen: screen ?? TeamProjectsScreen(), controller: controller, onGone: open.back,
                onFolders: { open(.storage(.folders(key: $0.id, name: $0.name))) }
            )
                // what the person typed is of one controller
                .id(controller.map { ObjectIdentifier($0) })
        }
    }
}

private struct TeamProjectsPage: View {
    let screen: TeamProjectsScreen
    let controller: TeamProjectsController?
    let onGone: () -> Void
    /// a repository's rules for folders
    let onFolders: (TeamProjectsScreen.Project) -> Void

    @State private var query = ""

    var body: some View {
        KitScreen(title: sidecarText("git_repositories")) {
            TeamProjectNotice(notice: screen.notice) { controller?.dismissNotice() }
            KitPageNote(sidecarText("repo_access_line"))
            if screen.offersSearch {
                KitSection {
                    KitSearch(text: $query, label: sidecarText("repo_access_search"))
                }
            }
            KitRead(
                shown: screen.shown,
                words: TeamWords.read(
                    screen.shown,
                    empty: sidecarText("repo_access_empty") + "\n" + sidecarText("repo_access_empty_line"),
                    failed: sidecarText("storage_repositories_failed")
                ),
                skeletonCount: 4,
                onRetry: { controller?.refresh() }
            ) {
                if screen.hasNoMatch {
                    KitPageNote(sidecarText("repo_access_no_match"))
                }
                if !screen.projects.isEmpty {
                    KitSection {
                        KitRows(rows: screen.projects, content: row)
                    }
                }
                if screen.hasMore {
                    KitButton(
                        action: KitAction(label: sidecarText("bot_run_show_more")) { controller?.loadMore() },
                        weight: .text
                    )
                }
            }
            .padding(.top, KitSpace.gap(.block))
        }
        .onChange(of: query) { controller?.search($0) }
        // the row that led here is gone too
        .kitOnChange(of: screen.isGone) { isGone in
            if isGone {
                onGone()
            }
        }
        .sidecarSheet(screen.ask, id: { "\($0.id)" }, onClose: { controller?.closeAsk() }) { ask in
            TeamProjectAskSheet(ask: ask, controller: controller)
        }
    }

    private func row(_ project: TeamProjectsScreen.Project) -> some View {
        KitRow(
            title: sidecarName(project.name),
            supporting: TeamProjectsWords.row(project),
            end: end(of: project),
            titleLines: 2,
            action: project.canOpenFolders ? { onFolders(project) } : nil
        )
        .privacySensitive()
    }

    private func end(of project: TeamProjectsScreen.Project) -> KitEnd {
        if project.isTakingBack {
            return .busy
        }
        if project.canTakeBack {
            return .act(KitAction(label: sidecarText("approvals_lasting_take_back")) { controller?.takeBack(project) })
        }
        if project.canAsk {
            return .act(KitAction(label: sidecarText("repo_access_ask")) { controller?.startAsk(project) })
        }
        return project.canOpenFolders ? .go() : .none
    }
}

/// What came of the last act, until the person puts it away.
struct TeamProjectNotice: View {
    let notice: TeamProjectsScreen.Notice?
    let onDismiss: () -> Void

    var body: some View {
        if let words = notice.flatMap(TeamProjectsWords.notice) {
            KitSection {
                KitMessage(
                    text: words, action: KitAction(label: sidecarText("dismiss"), run: onDismiss), isInCard: true
                )
                .onAppear { KitAnnouncement.say(words) }
                // one that nobody was sure of becomes the done one by itself
                .kitOnChange(of: words) { KitAnnouncement.say($0) }
            }
        }
    }
}

/// What to ask for: to do what, for how long, and why. It says what a yes would
/// take the place of.
private struct TeamProjectAskSheet: View {
    let ask: TeamProjectsScreen.Ask
    let controller: TeamProjectsController?

    private var isIdle: Bool { !ask.isSending && ask.project != nil && controller != nil }

    var body: some View {
        KitSheet(heading: TeamProjectsWords.title(ask)) {
            if let answered = ask.project.flatMap({ TeamProjectsWords.answeredOn($0.answeredOnName) }) {
                KitPageNote(answered)
            }
            KitSection(title: sidecarText("approval_field_access")) {
                KitGroup {
                    if 1 < ways.count {
                        ForEach(ways) { way in
                            KitRow(
                                title: way.label, end: .choice(isChosen: way.id == ask.accessId), isEnabled: isIdle,
                                isWhole: true, action: { controller?.setAccess(way.id, of: ask) }
                            )
                        }
                    } else if let way = TeamProjectsWords.access(ask.accessId) {
                        KitRow(title: way, isWhole: true)
                    }
                }
            }
            KitSection(title: sidecarText("repo_access_how_long"), note: sidecarText("repo_access_shorter")) {
                KitGroup {
                    ForEach(times) { time in
                        KitRow(
                            title: time.label, end: .choice(isChosen: time.id == ask.hours), isEnabled: isIdle,
                            action: { controller?.setHours(time.id, of: ask) }
                        )
                    }
                }
            }
            KitSection {
                BotFormField(
                    label: sidecarText("repo_access_reason"), value: ask.reason, kind: .words,
                    note: ask.isReasonTooLong ? sidecarText("repo_access_reason_long") : nil, isEnabled: isIdle
                ) { controller?.setReason($0, of: ask) }
            }
            if let replaces = TeamProjectsWords.replaces(ask) {
                KitSection {
                    KitNote(text: replaces, tone: .caution)
                }
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if !ask.errorId.isEmpty {
                    let words = TeamProjectsWords.error(
                        ask.errorId, answeredOnName: ask.project?.answeredOnName ?? ""
                    )
                    KitNote(text: words, tone: .caution)
                        .onAppear { KitAnnouncement.say(words) }
                }
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !ask.isSending) {
                        controller?.closeAsk()
                    },
                    primary: KitAction(label: String(localized: "Send"), isEnabled: ask.canSend && isIdle) {
                        controller?.send(ask)
                    },
                    isBusy: ask.isSending
                )
            }
        }
    }

    private var ways: [KitOption<String>] {
        ask.accessIds.compactMap { id in TeamProjectsWords.access(id).map { KitOption(id: id, label: $0) } }
    }

    private var times: [KitOption<Int64>] {
        ask.hourChoices.compactMap { hours in TeamProjectsWords.hours(hours).map { KitOption(id: hours, label: $0) } }
    }
}
