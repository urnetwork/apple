//
//  BotAttachedView.swift
//  URnetwork
//
//  Every run in a session of another harness (DESIGN-UI T19), what needs the
//  person first, and one of them whole beside the list where there is room.
//

import SwiftUI
import URnetworkSdk

struct BotAttachedView: View {
    /// the run it opens at, "" for the list
    let runId: String

    var body: some View {
        SidecarDetailScreen(
            open: BotAttachedController.init,
            detailId: { $0.run?.id },
            onCloseDetail: { $0.closeRun() }
        ) { screen, controller in
            BotAttachedList(screen: screen, controller: controller, runId: runId)
        } detail: { screen, controller in
            if let run = screen.run {
                BotAttachedRunPage(run: run, controller: controller)
            }
        }
        .environment(\.sidecarPages, nil)
    }
}

private struct BotAttachedList: View {
    @Environment(\.sidecarBesideId) private var besideId
    @State private var query = ""
    /// the run of the link was asked for once: the person can go back from it
    @State private var hasOpened = false

    let screen: BotAttachedScreen?
    let controller: BotAttachedController?
    let runId: String

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitWindowList(
            rows: shown.body == .content ? screen?.rows ?? SidecarRows() : SidecarRows(),
            newest: .first,
            failed: sidecarText("something_went_wrong"),
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { run in
            BotAttachedRow(run: run, isSelected: run.id == besideId) { controller?.openRun(run.id) }
        } head: {
            head
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("attached_title"))
        .onChange(of: query) { controller?.search(filterId: screen?.filterId ?? "", words: $0) }
        .task(id: controller.map(ObjectIdentifier.init)) {
            guard let controller else { return }
            if !hasOpened, !runId.isEmpty {
                hasOpened = true
                controller.openRun(runId)
            }
            if !query.isEmpty {
                controller.search(filterId: "", words: query)
            }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if let screen, screen.canSearch {
                KitSearch(text: $query, label: sidecarText("bot_sessions_search_action"))
                KitFilters(
                    options: BotAttachedWords.filters(screen),
                    selected: [screen.filterId],
                    onToggle: { controller?.search(filterId: $0 == screen.filterId ? "" : $0, words: query) }
                )
            }
            if screen?.isNoMatch == true {
                KitMessage(text: sidecarText("bot_agents_no_match"))
            }
            KitRead(
                shown: shown,
                words: .page(
                    empty: sidecarText("attached_none"),
                    failed: sidecarText("something_went_wrong"),
                    notAllowed: sidecarText("sidecar_state_unavailable")
                ),
                skeletonCount: 4,
                onRetry: { controller?.retry() }
            ) {}
        }
    }
}

/// One run whole: what was asked, what it does, what it answered, and what can
/// still be done with it.
private struct BotAttachedRunPage: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let run: BotAttachedScreen.Run
    let controller: BotAttachedController?

    /// Only what the sdk allows.
    private var hasFoot: Bool {
        !run.hasEnded && (run.canSteer || run.canStop || !run.switchId.isEmpty || !run.sendingId.isEmpty)
    }

    var body: some View {
        KitScreen(title: KitRules.facts([run.harness, run.deviceName]) ?? "") {
            if run.isAsking {
                KitSection { BotAttachedAsk(run: run, controller: controller) }
            }
            KitSection { words(run.task) }
            KitSection {
                KitGroup { KitFacts(facts: BotAttachedWords.facts(run)) }
            }
            ForEach(Array(BotAttachedWords.notes(run).enumerated()), id: \.offset) { _, note in
                KitPageNote(note)
            }
            ForEach(Array([run.hasEnded ? "" : run.lastWords, run.result].enumerated()), id: \.offset) { _, text in
                if !text.isEmpty {
                    KitSection {
                        VStack(alignment: .leading, spacing: KitSpace.s) {
                            KitChip(text: sidecarText("bot_run_untrusted_text"), tone: .caution)
                                .padding(.horizontal, KitSpace.edge)
                            words(text)
                        }
                    }
                }
            }
        }
        .kitFoot(isShown: hasFoot) { BotAttachedFoot(run: run, controller: controller).id(run.id) }
    }

    /// No link in it is made active: some of it is another program's.
    private func words(_ text: String) -> some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitBodyFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, KitSpace.edge)
    }
}

private struct BotAttachedFoot: View {
    @State private var text = ""

    let run: BotAttachedScreen.Run
    let controller: BotAttachedController?

    var body: some View {
        VStack(spacing: KitSpace.s) {
            if run.canSteer {
                BotComposer(
                    text: $text,
                    prompt: sidecarText("bot_run_placeholder"),
                    canSend: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && controller != nil
                        && run.sendingId.isEmpty,
                    isSending: run.sendingId == SdkSidecarAttachedActSteer,
                    onSend: {
                        controller?.steer(run, text)
                        text = ""
                    }
                )
            }
            if !run.switchId.isEmpty {
                KitButton(
                    action: KitAction(
                        label: run.switchId == SdkSidecarAttachedQueue
                            ? sidecarText("attached_switch_queue") : sidecarText("attached_switch_now"),
                        isEnabled: run.sendingId.isEmpty
                    ) { controller?.switchWay(run) },
                    isFullWidth: true,
                    isBusy: run.sendingId == SdkSidecarAttachedActSwitch
                )
            }
            if run.canStop || run.sendingId == SdkSidecarAttachedActStop {
                KitButton(
                    action: KitAction(
                        label: run.stateId == SdkSidecarAttachedQueued
                            ? sidecarText("attached_withdraw") : sidecarText("bot_run_stop"),
                        isDanger: true,
                        isEnabled: run.sendingId.isEmpty
                    ) { controller?.stopRun(run) },
                    isFullWidth: true,
                    isBusy: run.sendingId == SdkSidecarAttachedActStop
                )
            }
        }
        .onAppear { text = run.unsentText }
        // words that weren't taken come back where they were typed
        .onChange(of: run.unsentText) { unsent in
            if text.isEmpty {
                text = unsent
            }
        }
    }
}
