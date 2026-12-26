//
//  GitSheets.swift
//  URnetwork
//
//  What opens over Git and sign-ins, one at a time: a question on the way of
//  what is added (DESIGN-UI T83), the way of a key to its host (T81), or what
//  the person opened: the name for commits (T79), a key (T80, T82), a
//  repository or a host (T84). A yes waits for the end of what it is about.
//

import SwiftUI
import URnetworkSdk

enum GitSheet: Hashable {
    /// a question of the sdk's
    case ask(GitScreen.Ask)
    /// the key whose public half goes to a host now
    case steps(String)
    case person
    case addKey
    case key(String)
    case replaceKey(String)
    case removeKey(String)
    case addRepository
    case repository(String)
    case repositoryKey(String)
    case repositoryCloud(String)
    case removeRepository(String)
    case addHost
    case host(String)
    case removeHost(String)

    /// A question comes first, then a key's way to its host, then what the
    /// person opened, while it is there.
    static func shown(in screen: GitScreen, opened: GitSheet?) -> GitSheet? {
        if let ask = screen.ask {
            return .ask(ask)
        }
        if let key = screen.newKey {
            return .steps(key.id)
        }
        switch opened {
        case .key(let id), .replaceKey(let id), .removeKey(let id):
            return screen.keys.contains { $0.id == id } ? opened : nil
        case .repository(let id), .repositoryKey(let id), .repositoryCloud(let id), .removeRepository(let id):
            return screen.repositories.contains { $0.id == id } ? opened : nil
        case .host(let id), .removeHost(let id):
            return screen.hosts.contains { $0.id == id } ? opened : nil
        default:
            return opened
        }
    }
}

/// A sheet with what it shows, which it keeps while it slides away.
struct GitShownSheet {
    let sheet: GitSheet
    let screen: GitScreen

    var id: String { String(describing: sheet) }
}

struct GitSheetView: View {
    let sheet: GitSheet
    let screen: GitScreen
    let controller: GitController?
    @Binding var typed: String
    /// another sheet in the place of this one
    let onOpen: (GitSheet?) -> Void
    let onClose: () -> Void

    private func key(_ id: String) -> GitScreen.Key? { screen.keys.first { $0.id == id } }
    private func repository(_ id: String) -> GitScreen.Repository? { screen.repositories.first { $0.id == id } }
    private func host(_ id: String) -> GitScreen.Host? { screen.hosts.first { $0.id == id } }

    var body: some View {
        switch sheet {
        case .ask(let ask):
            GitAskSheet(ask: ask, screen: screen, controller: controller, onClose: onClose)
        case .steps:
            if let key = screen.newKey {
                GitStepsSheet(key: key, screen: screen, onClose: onClose)
            }
        case .person:
            GitPersonSheet(screen: screen, controller: controller, onClose: onClose)
        case .addKey:
            GitKeySheet(
                heading: sidecarText("git_key_add"), screen: screen, controller: controller, onClose: onClose
            )
        case .replaceKey(let id):
            if let key = key(id) {
                GitKeySheet(
                    heading: sidecarText("git_key_replace"), screen: screen, controller: controller, replaced: key,
                    onClose: onClose
                )
            }
        case .key(let id):
            if let key = key(id) {
                GitKeyDetail(key: key, screen: screen, onOpen: onOpen, onClose: onClose)
            }
        case .removeKey(let id):
            if let key = key(id) {
                GitRemoveSheet(
                    title: sidecarText("git_key_remove_ask"), message: sidecarText("git_key_remove_note"),
                    named: GitWords.name(key), stops: key.repositoryNames, screen: screen, onClose: onClose
                ) { controller?.remove(key) }
            }
        case .addRepository, .addHost:
            GitAddSheet(
                isRepository: sheet == .addRepository, screen: screen, controller: controller, typed: $typed,
                onClose: onClose
            )
        case .repository(let id):
            if let repository = repository(id) {
                GitRepositoryDetail(
                    repository: repository, screen: screen, onOpen: onOpen, onClose: onClose,
                    // letting them in asks first, ending it doesn't
                    onCloud: {
                        if $0 {
                            onOpen(.repositoryCloud(id))
                        } else {
                            controller?.set(repository, isForCloud: false)
                        }
                    }
                )
            }
        case .repositoryCloud(let id):
            if let repository = repository(id) {
                SidecarQuestion(
                    title: sidecarText("approval_act_git_repository_use"),
                    message: sidecarText("approval_note_does_git_cloud") + "\n" + sidecarAddress(repository.id),
                    confirm: KitAction(label: sidecarText("turn_on"), isEnabled: !screen.isActing) {
                        onOpen(.repository(id))
                        controller?.set(repository, isForCloud: true)
                    },
                    onCancel: { onOpen(.repository(id)) }
                )
            }
        case .repositoryKey(let id):
            if let repository = repository(id) {
                GitKeyChoice(
                    name: repository.id, chosenId: repository.keyId, screen: screen, onClose: onClose
                ) { controller?.set(repository, key: $0) }
            }
        case .removeRepository(let id):
            if let repository = repository(id) {
                GitRemoveSheet(
                    title: sidecarText("git_repository_remove_ask"), message: sidecarText("git_repository_remove_note"),
                    named: sidecarAddress(repository.id), after: sidecarText("git_repository_remove_copies"),
                    screen: screen, onClose: onClose
                ) { controller?.remove(repository) }
            }
        case .host(let id):
            if let host = host(id) {
                GitHostDetail(host: host, screen: screen, onOpen: onOpen, onClose: onClose)
            }
        case .removeHost(let id):
            if let host = host(id) {
                GitRemoveSheet(
                    title: sidecarText("git_host_remove_ask"), message: sidecarText("git_host_remove_note"),
                    named: sidecarAddress(host.id), stops: host.repositoryNames, screen: screen, onClose: onClose
                ) { controller?.remove(host) }
            }
        }
    }
}

// MARK: T79

/// The name and address on commits, with what the person has, or what the sdk
/// offers, filled in.
struct GitPersonSheet: View {
    @State private var person: GitScreen.Person
    @State private var makesAddress = true

    let screen: GitScreen
    let controller: GitController?
    let onClose: () -> Void

    init(screen: GitScreen, controller: GitController?, onClose: @escaping () -> Void) {
        self.screen = screen
        self.controller = controller
        self.onClose = onClose
        _person = State(initialValue: screen.person ?? screen.suggested ?? GitScreen.Person())
    }

    /// What is known is of the offered address alone.
    static func addressId(of email: String, in screen: GitScreen) -> String {
        guard let suggested = screen.suggested?.email, !suggested.isEmpty,
              trimmed(email).caseInsensitiveCompare(suggested) == .orderedSame else { return SdkSidecarGitAddressUnknown }
        return screen.addressId
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let addressId = Self.addressId(of: person.email, in: screen)
        let canMake = addressId == SdkSidecarGitAddressFree
        KitSheet(heading: sidecarText("git_person")) {
            KitPageNote(sidecarText("git_person_note"))
            BotFormField(label: String(localized: "Name"), value: person.name, isEnabled: !screen.isActing) {
                person.name = $0
            }
            .padding(.top, KitSpace.gap(.block))
            BotFormField(
                label: String(localized: "Email"), value: person.email, kind: .name,
                note: addressId == SdkSidecarGitAddressNotReady
                    ? sidecarText("git_address_not_ready") : sidecarText("git_person_mail"),
                isEnabled: !screen.isActing
            ) { person.email = $0 }
                .padding(.top, KitSpace.gap(.block))
            if canMake {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("git_make_address"),
                            end: .toggle(isOn: makesAddress) { makesAddress = $0 },
                            isEnabled: !screen.isActing,
                            isWhole: true
                        )
                    }
                }
            }
        } foot: {
            GitFormFoot(
                act: String(localized: "Save"),
                canSend: !Self.trimmed(person.name).isEmpty && !Self.trimmed(person.email).isEmpty,
                screen: screen, onClose: onClose
            ) { controller?.setPerson(person, makesAddress: canMake && makesAddress) }
        }
    }
}

/// Cancel and a form's act, under why that wasn't done.
private struct GitFormFoot: View {
    let act: String
    let canSend: Bool
    let screen: GitScreen
    let onClose: () -> Void
    let onSend: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            GitFormNotice(notice: screen.notice)
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                primary: KitAction(label: act, isEnabled: canSend && !screen.isActing, run: onSend),
                isBusy: screen.isActing
            )
        }
    }
}

// MARK: T83

/// A repository's address, or a host alone. The sdk asks for the rest.
private struct GitAddSheet: View {
    let isRepository: Bool
    let screen: GitScreen
    let controller: GitController?
    @Binding var typed: String
    let onClose: () -> Void

    var body: some View {
        KitSheet(heading: isRepository ? sidecarText("git_repository_add") : sidecarText("git_host_add")) {
            KitPageNote(isRepository ? sidecarText("git_repositories_note") : sidecarText("git_hosts_note"))
            BotFormField(
                label: isRepository ? sidecarText("git_address") : sidecarText("git_host"), value: typed, kind: .name,
                // how one is written, and no host's: nothing to translate
                hint: isRepository ? "git@git.example:owner/name" : "git.example", isEnabled: !screen.isActing
            ) { typed = $0 }
                .padding(.top, KitSpace.gap(.block))
        } foot: {
            GitFormFoot(
                act: sidecarText("add"),
                canSend: !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                screen: screen, onClose: onClose
            ) {
                if isRepository {
                    controller?.addRepository(typed)
                } else {
                    controller?.addHost(typed)
                }
            }
        }
    }
}

/// What adding a repository or a host asks on its way.
struct GitAskSheet: View {
    let ask: GitScreen.Ask
    let screen: GitScreen
    let controller: GitController?
    let onClose: () -> Void

    var body: some View {
        switch ask.id {
        case SdkSidecarGitAskOwnConnection:
            SidecarQuestion(
                title: sidecarText("git_own_ask"),
                message: sidecarText("git_own_note", sidecarAddress(ask.hostName)),
                confirm: KitAction(label: String(localized: "Allow"), isEnabled: !screen.isActing) {
                    controller?.allowOwnConnection(ask)
                },
                isBusy: screen.isActing,
                onCancel: onClose
            )
        case SdkSidecarGitAskHostKey where ask.fingerprint != nil:
            ask.fingerprint.map(hostKey)
        case SdkSidecarGitAskNoKey:
            GitKeySheet(
                heading: sidecarText("git_key_first"), screen: screen, controller: controller,
                before: sidecarText("git_key_first_note", sidecarAddress(ask.repositoryName)), onClose: onClose
            )
        case SdkSidecarGitAskKey:
            GitKeyChoice(name: ask.repositoryName, chosenId: "", screen: screen, onClose: onClose) {
                controller?.choose($0)
            }
        default:
            // a newer sdk's question can only be left
            KitSheet(heading: sidecarText("git_title")) {
                KitPageNote(sidecarText("git_refused_cant_read"))
            } foot: {
                KitButton(action: KitAction(label: String(localized: "Got it"), run: onClose), isFullWidth: true)
            }
        }
    }

    /// The key that a host shows for the first time, whole: comparing it is
    /// what makes the host the right one.
    private func hostKey(_ fingerprint: GitScreen.Fingerprint) -> some View {
        KitSheet(heading: sidecarText("git_host_key_ask"), request: AnyHashable(ask)) {
            KitPageNote(sidecarText("git_host_key_note", sidecarAddress(ask.hostName)))
            KitSection(title: sidecarText("git_host_key_of", fingerprint.typeName)) {
                KitCode(text: fingerprint.text)
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                primary: matches(fingerprint),
                isBusy: screen.isActing
            )
        }
    }

    /// It names the key that was read, so one that came since isn't agreed to.
    func matches(_ fingerprint: GitScreen.Fingerprint) -> KitAction {
        KitAction(label: sidecarText("git_host_key_yes"), isEnabled: !screen.isActing, needsAll: true) {
            controller?.confirm(fingerprint)
        }
    }
}

/// The person's keys, to choose the one that opens a repository.
private struct GitKeyChoice: View {
    /// the repository's
    let name: String
    let chosenId: String
    let screen: GitScreen
    let onClose: () -> Void
    let onChoose: (GitScreen.Key) -> Void

    var body: some View {
        KitSheet(heading: sidecarText("git_key_choose")) {
            KitPageNote(sidecarAddress(name))
            KitSection {
                KitGroup {
                    ForEach(screen.keys.filter { !$0.isUnread }) { key in
                        KitRow(
                            title: GitWords.name(key),
                            supporting: key.fingerprint.map(GitWords.fingerprint),
                            end: .choice(isChosen: key.id == chosenId),
                            isEnabled: !screen.isActing,
                            isWhole: true
                        ) { onChoose(key) }
                    }
                }
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                GitFormNotice(notice: screen.notice)
                KitButton(action: KitAction(label: String(localized: "Cancel"), run: onClose), isFullWidth: true)
            }
        }
    }
}

// MARK: T81, T82

/// How a key gets to its host, in steps that the words themselves number.
private struct GitKeySteps: View {
    private struct Page: Identifiable {
        let id: String
        let url: URL
    }

    @Environment(\.openURL) private var openURL

    let key: GitScreen.Key
    let hosts: [GitScreen.Host]
    var notice = GitScreen.Notice()

    /// The hosts whose own page for keys is known: the one that the key is
    /// for, or all of them.
    private var pages: [Page] {
        hosts.compactMap { host in
            guard notice.hostName.isEmpty || host.id == notice.hostName,
                  let url = URL(string: host.keysPageUrl), url.scheme == "https" else { return nil }
            return Page(id: host.id, url: url)
        }
    }

    var body: some View {
        KitPageNote(sidecarText("git_key_step_copy"))
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitCode(text: key.publicLine)
            KitButton(
                action: KitAction(label: String(localized: "Copy"), systemImage: "doc.on.doc") {
                    KitCopy.copy(key.publicLine)
                },
                isFullWidth: true
            )
        }
        .padding(.top, KitSpace.m)
        KitPageNote(
            notice.hostName.isEmpty
                ? sidecarText("git_key_step_open")
                : sidecarText("git_key_step_open_at", sidecarAddress(notice.hostName))
        )
        let pages = pages
        if !pages.isEmpty {
            KitGroup {
                ForEach(pages) { page in
                    KitRow(title: sidecarAddress(page.id), end: .go(), isWhole: true) { openURL(page.url) }
                }
            }
            .padding(.top, KitSpace.m)
        }
        KitPageNote(sidecarText("git_key_step_paste"))
        // the old one opens everything still
        if notice.id == SdkSidecarGitNoticeKeyReplaced {
            KitPageNote(sidecarText("git_key_step_old"))
        }
    }
}

private struct GitStepsSheet: View {
    let key: GitScreen.Key
    let screen: GitScreen
    let onClose: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("git_key_steps")) {
            GitKeySteps(key: key, hosts: screen.hosts, notice: screen.notice)
        } foot: {
            KitButton(
                action: KitAction(label: String(localized: "Done"), run: onClose), weight: .primary, isFullWidth: true
            )
        }
    }
}

private struct GitKeyDetail: View {
    let key: GitScreen.Key
    let screen: GitScreen
    let onOpen: (GitSheet?) -> Void
    let onClose: () -> Void

    var body: some View {
        KitSheet(heading: GitWords.name(key)) {
            KitPageNote(GitWords.line(key))
            if !key.isUnread {
                KitSection {
                    KitGroup { KitFacts(facts: facts) }
                }
                KitPageNote(key.isBrought ? sidecarText("git_key_brought") : nil)
                KitSection(title: sidecarText("git_key_steps")) {
                    GitKeySteps(key: key, hosts: screen.hosts)
                }
            }
        } foot: {
            GitDetailFoot(acts: acts, onClose: onClose)
        }
    }

    private var acts: [KitAction] {
        guard screen.canChange else { return [] }
        let remove = KitAction(label: String(localized: "Remove"), isDanger: true) { onOpen(.removeKey(key.id)) }
        if key.isUnread {
            return [remove]
        }
        return [KitAction(label: sidecarText("git_key_replace")) { onOpen(.replaceKey(key.id)) }, remove]
    }

    private var facts: [KitFact] {
        var facts: [KitFact] = []
        if let fingerprint = key.fingerprint {
            facts.append(KitFact(label: sidecarText("git_fingerprint"), value: GitWords.fingerprint(fingerprint)))
        }
        if let savedAt = key.savedAt {
            facts.append(KitFact(label: sidecarText("git_added_at"), value: sidecarWhen(savedAt)))
        }
        if !key.repositoryNames.isEmpty {
            facts.append(KitFact(label: sidecarText("git_opens"), value: GitWords.lines(key.repositoryNames)))
        }
        return facts
    }
}

/// What can be done with one thing, none of it the page's main act, and the
/// way out.
private struct GitDetailFoot: View {
    let acts: [KitAction]
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: KitSpace.s) {
            ForEach(acts) { act in
                KitButton(action: act, isFullWidth: true)
            }
            KitButton(action: KitAction(label: String(localized: "Done"), run: onClose), weight: .text, isFullWidth: true)
        }
    }
}

// MARK: T84

private struct GitRepositoryDetail: View {
    let repository: GitScreen.Repository
    let screen: GitScreen
    let onOpen: (GitSheet?) -> Void
    let onClose: () -> Void
    let onCloud: (Bool) -> Void

    /// Nil where they may not, and that can't be changed here.
    private var cloud: KitEnd? {
        if screen.actId == SdkSidecarGitActSetRepositoryCloud, screen.actKey == repository.id { return .busy }
        guard screen.canChange else { return repository.isForCloud ? KitEnd.none : nil }
        return .toggle(isOn: repository.isForCloud, onChange: onCloud)
    }

    var body: some View {
        let canChoose = screen.canChange && screen.keys.contains { !$0.isUnread }
        KitSheet(heading: sidecarText("programs_repository")) {
            if !repository.blockedId.isEmpty {
                KitPageNote(GitWords.refusal(repository.blockedId, hostName: repository.hostName))
            }
            KitSection {
                KitCode(text: repository.address)
            }
            KitSection(note: sidecarText("git_repositories_note")) {
                KitGroup {
                    KitRow(
                        title: sidecarText("git_key"),
                        supporting: repository.keyName.isEmpty ? nil : sidecarName(repository.keyName),
                        end: canChoose ? .go() : .none,
                        action: canChoose ? { onOpen(.repositoryKey(repository.id)) } : nil
                    )
                    if let cloud {
                        KitRow(
                            title: sidecarText("approvals_lasting_cloud"), end: cloud, isEnabled: !screen.isActing,
                            isWhole: true
                        )
                    }
                    if let allowedAt = repository.allowedAt {
                        KitFacts(facts: [KitFact(label: sidecarText("git_added_at"), value: sidecarWhen(allowedAt))])
                    }
                }
            }
            GitFormNotice(notice: screen.notice)
        } foot: {
            GitDetailFoot(
                acts: screen.canChange ? [
                    KitAction(label: String(localized: "Remove"), isDanger: true) {
                        onOpen(.removeRepository(repository.id))
                    },
                ] : [],
                onClose: onClose
            )
        }
    }
}

private struct GitHostDetail: View {
    let host: GitScreen.Host
    let screen: GitScreen
    let onOpen: (GitSheet?) -> Void
    let onClose: () -> Void

    var body: some View {
        KitSheet(heading: sidecarAddress(host.id)) {
            KitPageNote(GitWords.standing(host))
            let facts = facts
            if !facts.isEmpty {
                KitSection {
                    KitGroup { KitFacts(facts: facts) }
                }
            }
            if host.isOwnConnection {
                KitPageNote(sidecarText("git_own_used"))
            } else if host.needsOwnConnection {
                KitPageNote(sidecarText("git_refused_own_connection"))
            }
        } foot: {
            GitDetailFoot(
                // the ones that come with the app stay
                acts: screen.canChange && !host.isKnown ? [
                    KitAction(label: String(localized: "Remove"), isDanger: true) { onOpen(.removeHost(host.id)) },
                ] : [],
                onClose: onClose
            )
        }
    }

    private var facts: [KitFact] {
        var facts: [KitFact] = []
        if !host.fingerprints.isEmpty {
            facts.append(KitFact(
                label: sidecarText("git_fingerprint"),
                value: host.fingerprints.map(GitWords.fingerprint).joined(separator: "\n")
            ))
        }
        if !host.repositoryNames.isEmpty {
            facts.append(KitFact(label: sidecarText("git_repositories"), value: GitWords.lines(host.repositoryNames)))
        }
        return facts
    }
}

/// Asks before a thing goes, with each repository that stops opening without
/// it, and what stays.
struct GitRemoveSheet: View {
    let title: String
    let message: String
    /// what goes
    let named: String
    var stops: [String] = []
    var after: String?
    let screen: GitScreen
    let onClose: () -> Void
    let onRemove: () -> Void

    var body: some View {
        KitSheet(heading: title, request: AnyHashable([title, message, named, after ?? ""] + stops)) {
            KitSection {
                KitCode(text: named)
            }
            KitPageNote(message)
            if !stops.isEmpty {
                KitSection(title: sidecarText("git_stops_opening")) {
                    KitCode(text: GitWords.lines(stops))
                }
            }
            KitPageNote(after)
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                GitFormNotice(notice: screen.notice)
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                    primary: remove,
                    isBusy: screen.isActing
                )
            }
        }
    }

    var remove: KitAction {
        KitAction(
            label: String(localized: "Remove"), isDanger: true, isEnabled: !screen.isActing, needsAll: true,
            run: onRemove
        )
    }
}
