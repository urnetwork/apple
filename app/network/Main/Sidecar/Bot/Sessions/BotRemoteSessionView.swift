//
//  BotRemoteSessionView.swift
//  URnetwork
//
//  The page of a session that another device or an enclave has open (DESIGN-UI
//  T9's Join, T2): T1's conversation under a bar that names the holder and
//  leaves it, while the session goes on there. The sdk says what it takes from
//  here: a joined one prompts alone, and one in an enclave also Stop and the
//  answers to its dialogs.
//

import SwiftUI
import URnetworkSdk

struct BotRemoteSessionView: View {
    let session: BotRemoteSession
    let onLeave: () -> Void
    /// the balance that an enclave runs on
    let onCredit: () -> Void
    /// what the record holds of a message
    let onErase: (_ runId: String, _ entryIds: String) -> Void
    /// a message to Support, where a hold stopped the enclave
    let onSupport: () -> Void

    var body: some View {
        SidecarScreen(open: { BotThreadController($0, session: session) }) { screen, controller in
            BotRemoteSessionPage(
                session: session, screen: screen, controller: controller, onLeave: onLeave, onCredit: onCredit,
                onErase: onErase, onSupport: onSupport
            )
            #if os(iOS)
            // its own bar stands there, and leaves it
            .toolbar(.hidden, for: .navigationBar)
            #endif
        }
        .navigationTitle(Text(verbatim: session.name))
    }
}

private struct BotRemoteSessionPage: View {
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var themeManager: ThemeManager
    /// for the words that a search was accepted with
    @StateObject private var requests = BotHolder(BotRequestsController.init)
    /// kept where its text didn't arrive
    @State private var draft = BotSentDraft()
    /// what is typed in each dialog, by its id
    @State private var typed: [String: String] = [:]
    /// the person read back, so they know what the session is
    @State private var hasReadBack = false
    /// the hidden message being reviewed, by its entries, "" for none
    @State private var reviewed = ""

    let session: BotRemoteSession
    let screen: BotThreadScreen?
    let controller: BotThreadController?
    let onLeave: () -> Void
    let onCredit: () -> Void
    let onErase: (_ runId: String, _ entryIds: String) -> Void
    let onSupport: () -> Void

    var body: some View {
        BotConversation { room in
            bar
            if screen?.hasFilesElsewhere == true, !room.isLow {
                KitNote(text: session.holderName.isEmpty
                    ? sidecarText("bot_session_files_elsewhere_unnamed")
                    : sidecarText("bot_session_files_elsewhere", session.holder))
            }
        } transcript: {
            BotTranscript(
                rows: screen?.rows ?? SidecarRows(),
                disclosures: requests.screen?.disclosureLines ?? [:],
                links: links,
                acts: screen?.can.stopJob == true ? screen?.acts : nil,
                hasNewest: true,
                onOlder: { controller?.loadOlder() },
                onNewer: { controller?.loadNewer() },
                onNewest: { controller?.goToNewest() },
                onAtNewest: {
                    controller?.setAtNewest($0)
                    hasReadBack = hasReadBack || !$0
                }
            ) {
                head
            }
        } cards: { room in
            if let screen, !screen.waiting.isEmpty {
                BotCards(most: room.cards) {
                    ForEach(screen.waiting) { card($0, in: screen) }
                }
                // the edge of what stands under a card is seen
                .environment(\.kitCardRoom, room.cards - (1 < screen.waiting.count ? KitSpace.l : 0))
                .padding(.top, KitSpace.s)
            }
        } foot: { _ in
            if let screen {
                foot(screen)
            }
        }
        .modifier(HiddenTextOpening(entryIds: $reviewed))
        .sidecarSheet(screen?.output, id: \.key, onClose: { controller?.closeOutput() }) { output in
            BotOutputSheet(output: output) { controller?.readOutput(output.key, from: $0) }
        }
        .onChange(of: screen?.told.sentCount ?? 0) { draft.arrived(count: $0) }
        .kitOnChange(of: screen?.acts.returnedCount ?? 0) { count in
            // one that opened again counts from nothing
            if 0 < count, let acts = screen?.acts {
                draft.text = SdkSidecarReturnedDraft(acts.returnedText, draft.text)
            }
        }
        .modifier(BotPlaceFollowing { host, isShown, _ in
            requests.follow(host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: isShown)
        })
    }

    /// What the thread names is on the other side: a web page and a tool's
    /// whole output open here, and nothing else.
    private var links: BotThreadLinks {
        BotThreadLinks(
            deviceName: session.holderName,
            page: BotThreadLinks.page(openURL),
            output: { controller?.readOutput($0) },
            stopJob: { controller?.stopJob($0) },
            erase: onErase,
            review: { reviewed = $0 },
            disclosure: { requests.controller?.readDisclosure($0) }
        )
    }

    // MARK: over the rows

    private var bar: some View {
        HStack(spacing: KitSpace.s) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: session.name)
                    .font(themeManager.currentTheme.kitBodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: sidecarText("bot_sessions_join_holder", session.holder))
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let screen, screen.isRunning, screen.can.stop {
                KitButton(
                    action: KitAction(label: sidecarText("bot_run_stop"), isDanger: true) { controller?.stopTurn() },
                    weight: .text, isBusy: screen.told.isStopping
                )
            }
            KitButton(action: KitAction(label: sidecarText("bot_sessions_leave"), run: onLeave), weight: .text)
        }
        .frame(minHeight: KitSpace.row)
    }

    @ViewBuilder
    private var head: some View {
        let shown = screen?.shown ?? .loading
        let gone = sidecarText("bot_sessions_history_unavailable")
        switch shown.body {
        case .empty:
            EmptyView()
        case .unavailable, .notAllowed:
            // nothing of it is held here, so why it can't be opened is the page
            let words = BotRemoteWords.link(shown.errorId, holder: session.holder) ?? gone
            KitMessage(text: words, action: help(shown.errorId))
                .onAppear { KitAnnouncement.say(words) }
        default:
            KitRead(
                shown: shown, words: .page(empty: gone, failed: gone), skeletonCount: 3,
                onRetry: { controller?.refresh() }
            ) {}
        }
        ForEach(screen?.notChecked ?? []) {
            KitPageNote(BotRunWords.notChecked(deviceName: $0.deviceName))
        }
        if screen?.isOlderUnavailable == true {
            KitPageNote(sidecarText("bot_run_trimmed"))
        } else if screen?.isIncomplete == true {
            KitPageNote(sidecarText("bot_run_incomplete"))
        }
    }

    private func help(_ errorId: String) -> KitAction? {
        switch BotRemoteWords.help(errorId) {
        case .retry: return KitAction(label: String(localized: "Retry")) { controller?.refresh() }
        case .credit: return KitAction(label: sidecarText("compute_add_credit"), run: onCredit)
        case .support: return KitAction(label: sidecarText("storage_move_support"), run: onSupport)
        case nil: return nil
        }
    }

    // MARK: under them

    /// An approval is the person's own to give, on a device that can take it,
    /// which its card names.
    @ViewBuilder
    private func card(_ row: BotThreadRow, in screen: BotThreadScreen) -> some View {
        switch row.part {
        case .approval(let approval):
            BotApprovalElsewhere(approval: approval)
        case .request(let asked):
            BotRequestCard(
                request: BotRemoteWords.request(row, asked, in: screen, text: typed[asked.requestId] ?? ""),
                controller: controller.map { BotRemoteAnswers(controller: $0, typed: $typed) },
                onCredit: onCredit,
                onDisclosure: {}
            )
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func foot(_ screen: BotThreadScreen) -> some View {
        if let words = BotRemoteWords.followed(screen, holder: session.holder) {
            HStack(spacing: KitSpace.s) {
                KitNote(text: words)
                if let help = help(screen.linkErrorId) {
                    KitButton(action: help, weight: .text)
                }
            }
            .onAppear { KitAnnouncement.say(words) }
            .onChange(of: words) { KitAnnouncement.say($0) }
        } else if screen.isReconnecting {
            KitStaleLine(text: sidecarText("sidecar_state_offline"))
        }
        BotQueuedMessages(
            messages: screen.queued, texts: screen.waitingToGo, takingBackIds: screen.acts.takingBackIds,
            onTakeBack: screen.can.takeBack ? { controller?.takeBack($0) } : nil
        )
        if let words = BotRemoteWords.failed(screen) {
            BotFailedLine(text: words)
        }
        if let words = BotRunActWords.failed(screen.acts) {
            BotFailedLine(text: words)
        }
        if screen.isLive {
            // where a plan's progress would stand: whether there is one is only known there
            KitNote(text: session.holderName.isEmpty
                ? sidecarText("bot_work_on_other_device")
                : sidecarText("bot_work_on_device", session.holder))
        }
        // where the person writes: over a long thread nobody sees it
        if screen.can.prompt, screen.told.sentCount == 0, !hasReadBack {
            KitNote(text: sidecarText("bot_sessions_join_scope"))
        }
        BotComposer(
            text: $draft.text,
            prompt: sidecarText("bot_run_reply_to", sidecarName(session.name)),
            canSend: screen.can.prompt && !BotFold.trimmed(draft.text).isEmpty && !screen.told.isSending,
            isSending: screen.told.isSending,
            // it takes text again by itself once the other side is reached
            isOff: !screen.can.prompt && !screen.isReconnecting,
            focusCount: screen.acts.returnedCount,
            onSend: { controller?.say(draft.send(), howId: BotRemoteWords.howId(screen)) }
        )
    }
}

/// The answers to a remote session's dialogs, by the thread's own link.
private struct BotRemoteAnswers: BotRequestAnswering {
    let controller: BotThreadController
    @Binding var typed: [String: String]

    func choose(_ key: String, _ option: String) { controller.answer(key, .value(option)) }
    func confirm(_ key: String, _ isConfirmed: Bool) { controller.answer(key, .confirmed(isConfirmed)) }
    func setText(_ key: String, _ text: String) { typed[key] = text }
    func sendText(_ key: String) { controller.answer(key, .value(typed[key] ?? "")) }
    func cancel(_ key: String) { controller.answer(key, .cancelled) }
    /// only a plan of this device's own has it
    func setAlwaysWait(plan: String, _ waits: Bool) {}
}
