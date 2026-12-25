//
//  SupportView.swift
//  URnetwork
//
//  The Support tab (DESIGN-UI S1): the conversation with URnetwork's support,
//  the newest at the field. The person's messages and their agents' stand at
//  the end, each agent's under its name with how it was sent; support's
//  replies at the start, as plain text with nothing in it to press.
//

import SwiftUI
import URnetworkSdk

struct SupportView: View {
    @EnvironmentObject private var host: SidecarHost

    var body: some View {
        if host.help.reasonId.isEmpty {
            SidecarScreen(open: SupportController.init) { screen, controller in
                SupportPage(screen: screen ?? SupportScreen(), controller: controller)
                    // what the person typed and opened is of one controller
                    .id(controller.map { ObjectIdentifier($0) })
            }
        } else {
            SupportForm()
        }
    }
}

/// What is open over the conversation.
private enum SupportSheet {
    /// the message looks like it holds a secret
    case secret
    case attach
    case notice(DisclosureText)
    case agents
    case erasure(SupportScreen.Erasure)

    var id: String {
        switch self {
        case .secret: return "secret"
        case .attach: return "attach"
        case .notice: return "notice"
        case .agents: return "agents"
        case .erasure(let erasure): return "erasure \(erasure.entry)"
        }
    }
}

/// The rows on the screen. Nothing draws them, so it publishes nothing.
private final class SupportInView {
    var ids: Set<String> = []
}

private struct SupportPage: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let screen: SupportScreen
    let controller: SupportController?

    /// the sheets that the page itself opens; the controller opens the others
    private enum Opened {
        case notice
        case agents
    }

    @State private var opened: Opened?
    @State private var confirmation: KitConfirmation?
    @State private var query = ""
    @State private var text: String
    @State private var inView = SupportInView()
    @ObservedObject private var offer = SupportOffer.shared

    init(screen: SupportScreen, controller: SupportController?) {
        self.screen = screen
        self.controller = controller
        _text = State(initialValue: screen.draft)
    }

    var body: some View {
        Group {
            if screen.shown.body == .unavailable {
                notOpen
            } else {
                conversation
            }
        }
        .kitPage(title: String(localized: "Support"), menu: menu)
        .kitFoot(isShown: hasComposer) {
            SupportComposer(
                screen: screen,
                controller: controller,
                text: $text,
                onNotice: { opened = .notice }
            )
        }
        .modifier(SupportTyping(text: $text, draft: screen.draft, draftVersion: screen.draftVersion) {
            controller?.setDraft($0)
        })
        .onAppear { takeOffer() }
        .kitOnChange(of: offer.text) { _ in takeOffer() }
        .kitOnChange(of: hasComposer) { _ in takeOffer() }
        .onChange(of: query) { controller?.search($0) }
        .sidecarSheet(sheet, id: \.id, onClose: closeSheet) { sheet in
            content(of: sheet)
        }
        .kitConfirmation($confirmation)
    }

    /// After this update: a draft of before may come into the field with it.
    private func takeOffer() {
        guard hasComposer else { return }
        Task { @MainActor in
            if let offered = offer.take(after: text) {
                text = offered
            }
        }
    }

    private var hasComposer: Bool {
        !screen.composerId.isEmpty && screen.composerId != SdkSidecarSupportComposerHidden
    }

    private var menu: [KitAction] {
        screen.agents.isKnown ? [KitAction(label: sidecarText("support_agents")) { opened = .agents }] : []
    }

    // MARK: the conversation

    private var conversation: some View {
        let isFiltered = screen.showsFilters || !screen.filterStatusId.isEmpty
        let words = KitReadWords.page(
            empty: isFiltered ? sidecarText("support_no_matches") : sidecarText("support_empty_line"),
            failed: String(localized: "Couldn't load. Check your connection and try again.")
        )
        return KitWindowList(
            rows: screen.rows,
            newest: .last,
            failed: words.failed,
            isOnCard: false,
            group: { screen.days[$0.id] ?? "" },
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) },
            onInView: {
                inView.ids = Set($0.ids)
                controller?.setInView($0)
                screen.rows.rows.forEach(see)
            },
            goToRow: screen.goal
        ) { row in
            SupportMessage(row: row, acts: acts(on: row), isBusy: isBusy(row))
                .kitOnChange(of: row.isUnread) { _ in see(row) }
        } head: {
            if screen.showsFilters {
                KitSection {
                    KitSearch(text: $query, label: sidecarText("support_search"))
                    KitFilters(
                        options: screen.statusCounts.map {
                            KitOption(
                                id: $0.statusId,
                                label: "\(SupportWords.status($0.statusId) ?? $0.statusId) \($0.count.formatted())"
                            )
                        },
                        selected: [screen.filterStatusId],
                        onToggle: { controller?.setFilter($0 == screen.filterStatusId ? "" : $0) }
                    )
                    .padding(.top, KitSpace.gap(.tight))
                }
            }
            KitRead(shown: screen.shown, words: words, onRetry: { controller?.refresh() }) {}
        }
    }

    /// Support isn't there to write to: why, and the survey while it isn't
    /// open yet.
    private var notOpen: some View {
        let closed = SupportWords.closed(screen.closedReasonId)
        return KitColumn {
            KitMessage(
                text: closed ?? sidecarText("support_not_open"),
                action: closed == nil
                    ? KitAction(label: sidecarText("settings_rate_urnetwork")) { deepLinkRouter.open(SidecarLink.survey) }
                    : nil
            )
        }
    }

    /// A reply is read once it was on the screen.
    private func see(_ row: SupportScreen.Row) {
        if row.isUnread && inView.ids.contains(row.id) {
            controller?.markSeen(row)
        }
    }

    private func isBusy(_ row: SupportScreen.Row) -> Bool {
        (!row.clientRef.isEmpty && screen.busyIds.contains(row.clientRef))
            || (!row.entry.isEmpty && screen.busyIds.contains(row.entry))
    }

    private func acts(on row: SupportScreen.Row) -> [KitAction] {
        let writes = screen.composerId == SdkSidecarSupportComposerOpen
            || screen.composerId == SdkSidecarSupportComposerAsksFirst
        var acts: [KitAction] = []
        if row.canResend {
            acts.append(KitAction(label: sidecarText("burner_send_again")) { controller?.resend(row.clientRef) })
        }
        if row.canReply && writes {
            acts.append(KitAction(label: sidecarText("support_reply_on", row.entry)) { controller?.reply(to: row.entry) })
        }
        if row.canDiscard {
            let discard = KitAction(label: sidecarText("burner_discard"), isDanger: true) {
                controller?.discard(row.clientRef)
            }
            acts.append(asking(
                discard, title: sidecarText("burner_discard_title"), message: sidecarText("support_discard_text")
            ))
        }
        if row.canDelete {
            let delete = KitAction(label: String(localized: "Delete"), isDanger: true) {
                controller?.delete(entry: row.entry)
            }
            acts.append(asking(
                delete, title: sidecarText("support_delete_title", row.entry), message: sidecarText("support_delete_text")
            ))
        }
        return acts
    }

    private func asking(_ act: KitAction, title: String, message: String) -> KitAction {
        KitAction(label: act.label, isDanger: true) {
            confirmation = KitConfirmation(title: title, message: message, action: act)
        }
    }

    // MARK: its sheets

    private var sheet: SupportSheet? {
        if screen.asksSecret {
            return .secret
        }
        if screen.isAttaching {
            return .attach
        }
        if let notice = screen.notice, opened == .notice || screen.isNoticeWaiting {
            return .notice(notice)
        }
        if opened == .agents {
            return .agents
        }
        return screen.erasure.map { .erasure($0) }
    }

    private func closeSheet() {
        switch sheet {
        case .secret:
            controller?.keepEditing()
        case .attach:
            controller?.closeAttach()
        case .notice:
            opened = nil
            controller?.closeNotice()
        case .agents:
            opened = nil
        case .erasure:
            controller?.closeErasure()
        case nil:
            break
        }
    }

    @ViewBuilder
    private func content(of sheet: SupportSheet) -> some View {
        switch sheet {
        case .secret:
            SidecarQuestion(
                title: sidecarText("support_secret_title"),
                message: [
                    sidecarText("support_secret_text"),
                    screen.secretFileName.isEmpty
                        ? nil
                        : sidecarText("support_secret_file", sidecarName(screen.secretFileName)),
                ].compactMap { $0 }.joined(separator: "\n\n"),
                confirm: KitAction(label: sidecarText("support_send_anyway"), isDanger: true) { controller?.sendAnyway() },
                onCancel: closeSheet
            )
        case .attach:
            SupportAttachSheet(screen: screen, controller: controller)
        case .notice(let notice):
            SupportNoticeSheet(
                text: notice,
                isBusy: screen.isNoticeBusy,
                errorId: screen.noticeErrorId,
                controller: controller,
                onClose: closeSheet
            )
        case .agents:
            SupportAgentsSheet(
                agents: screen.agents,
                hasFailed: screen.failedActId == SdkSidecarSupportActAgents,
                controller: controller,
                onClose: closeSheet
            )
        case .erasure(let erasure):
            SupportErasureSheet(erasure: erasure, controller: controller)
        }
    }
}
