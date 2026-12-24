//
//  GitView.swift
//  URnetwork
//
//  Settings › Agents › Git and sign-ins (DESIGN-UI T78): the name on the
//  person's commits, their SSH keys, the repositories that their agents may
//  use and the hosts those are at, then the other sign-ins, which have pages
//  of their own.
//

import SwiftUI
import URnetworkSdk

/// Where the rows of the other sign-ins lead.
struct GitLinks {
    let services: () -> Void
    let providerKeys: () -> Void
    let plans: () -> Void
}

struct GitView: View {
    /// opens the name for commits at once, for Bot's row (T79)
    var isAskingName = false
    let links: GitLinks

    var body: some View {
        SidecarScreen(open: GitController.init) { screen, controller in
            GitPage(
                screen: screen ?? GitScreen(), controller: controller, links: links, isAskingName: isAskingName
            )
        }
    }
}

private struct GitPage: View {
    @State private var opened: GitSheet?
    /// the link's form opens once: the person can close it
    @State private var hasAskedName = false
    /// an address stays as it was typed, for a host that couldn't be reached
    @State private var typed = ""

    let screen: GitScreen
    let controller: GitController?
    let links: GitLinks
    let isAskingName: Bool

    private var sheet: GitSheet? { GitSheet.shown(in: screen, opened: opened) }

    var body: some View {
        let sheet = sheet
        KitScreen(title: sidecarText("git_title")) {
            // a sheet says what became of its own act
            if sheet == nil, let words = GitWords.notice(screen.notice) {
                KitSection {
                    KitMessage(
                        text: words,
                        action: KitAction(label: String(localized: "Got it")) { controller?.dismissNotice() },
                        isInCard: true
                    )
                    .onAppear { KitAnnouncement.say(words) }
                }
            }
            KitRead(
                shown: screen.shown,
                words: .page(
                    empty: String(localized: "Couldn't load. Check your connection and try again."),
                    failed: String(localized: "Couldn't load. Check your connection and try again."),
                    unavailable: GitWords.refusal(screen.unreadId)
                ),
                skeletonCount: 4,
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                content
            }
            signIns
        }
        .sidecarSheet(
            sheet.map { GitShownSheet(sheet: $0, screen: screen) }, id: \.id, onClose: close
        ) { shown in
            GitSheetView(
                sheet: shown.sheet, screen: shown.screen, controller: controller, typed: $typed, onOpen: open,
                onClose: close
            )
        }
        // a form closes once what it asked for is done, and stays with its
        // words where it was refused
        .onChange(of: screen.notice.id) {
            if GitScreen.Notice(id: $0).isDone {
                opened = nil
                typed = ""
            }
        }
        .onAppear { askName(screen.canChange) }
        .onChange(of: screen.canChange, perform: askName)
    }

    private func open(_ next: GitSheet?) {
        // what is said of the last act isn't said of this one
        controller?.dismissNotice()
        opened = next
    }

    private func close() {
        let isAsked = screen.ask != nil
        opened = nil
        typed = ""
        if isAsked {
            controller?.cancelAsk()
        } else {
            controller?.dismissNotice()
        }
    }

    private func askName(_ canChange: Bool) {
        guard isAskingName, canChange, !hasAskedName else { return }
        hasAskedName = true
        open(.person)
    }

    private func add(_ sheet: GitSheet) -> KitAction? {
        guard screen.canChange else { return nil }
        return KitAction(label: sidecarText("add")) { open(sheet) }
    }

    @ViewBuilder
    private var content: some View {
        if !screen.offId.isEmpty {
            KitSection {
                KitMessage(text: GitWords.refusal(screen.offId), isInCard: true)
            }
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("git_person"),
                    supporting: GitWords.person(screen.person),
                    end: screen.person == nil && !screen.askPersonId.isEmpty
                        ? .chip(sidecarText("git_person_needed"), .caution) : .go(),
                    isEnabled: screen.canChange
                ) { open(.person) }
            }
        }
        KitSection(title: sidecarText("git_keys"), action: add(.addKey), note: sidecarText("git_keys_note")) {
            if screen.keys.isEmpty {
                KitMessage(text: sidecarText("git_refused_no_key"), isInCard: true)
            }
            KitRows(rows: screen.keys) { key in
                KitRow(
                    title: GitWords.name(key),
                    supporting: GitWords.line(key) ?? key.fingerprint.map(GitWords.fingerprint),
                    end: screen.actKey == key.id ? .busy : .go()
                ) { open(.key(key.id)) }
            }
        }
        KitSection(
            title: sidecarText("git_repositories"), action: add(.addRepository),
            note: sidecarText("git_repositories_note")
        ) {
            if screen.repositories.isEmpty {
                KitMessage(text: sidecarText("git_repositories_none"), isInCard: true)
            }
            KitRows(rows: screen.repositories) { repository in
                KitRow(
                    title: sidecarAddress(repository.id),
                    supporting: repository.blockedId.isEmpty
                        ? nil : GitWords.refusal(repository.blockedId, hostName: repository.hostName),
                    end: screen.actKey == repository.id ? .busy : .go(),
                    // two of them differ at the end of the name
                    isWhole: true
                ) { open(.repository(repository.id)) }
            }
        }
        KitSection(title: sidecarText("git_hosts"), action: add(.addHost), note: sidecarText("git_hosts_note")) {
            KitRows(rows: screen.hosts) { host in
                KitRow(
                    title: sidecarAddress(host.id),
                    supporting: host.needsOwnConnection && !host.isOwnConnection
                        ? sidecarText("git_refused_own_connection") : GitWords.standing(host),
                    end: screen.actKey == host.id ? .busy : .go(),
                    isWhole: true
                ) { open(.host(host.id)) }
            }
        }
        if 0 < screen.unreadCount {
            KitPageNote(sidecarText("git_unread_count", screen.unreadCount))
        }
    }

    /// The other sign-ins that an agent's tools use, each on the page that has
    /// it already, whatever becomes of git.
    private var signIns: some View {
        KitSection(title: sidecarText("git_sign_ins")) {
            KitGroup {
                KitRow(title: sidecarText("settings_connected_services"), end: .go(), action: links.services)
                KitRow(title: sidecarText("git_provider_keys"), end: .go(), action: links.providerKeys)
                KitRow(title: sidecarText("account_plans"), end: .go(), action: links.plans)
            }
        }
    }
}

// MARK: Bot's row

/// The name for commits, asked in Left open once an agent's commit was refused
/// for the want of it, and gone once there is one.
struct GitNameWaits: View {
    let screen: GitScreen?
    let onOpen: () -> Void

    var body: some View {
        if screen?.askPersonId == SdkSidecarGitAskPersonCommit {
            KitAttention(
                title: sidecarText("git_person_wait"), message: sidecarText("git_person_wait_note"),
                actions: [KitAction(label: sidecarText("git_person_choose"), run: onOpen)]
            )
        }
    }
}
