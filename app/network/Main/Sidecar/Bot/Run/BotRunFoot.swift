//
//  BotRunFoot.swift
//  URnetwork
//
//  T1's foot: what went wrong, what waits to be taken, the commands that what
//  is typed can become, and the composer.
//

import SwiftUI
import URnetworkSdk

struct BotRunFoot: View {
    @EnvironmentObject private var host: SidecarHost
    @EnvironmentObject private var themeManager: ThemeManager

    @ObservedObject var run: BotHolder<BotRunController>
    @ObservedObject var thread: BotHolder<BotThreadController>
    @ObservedObject var kept: BotRunKept
    /// what stands over the field takes no more, and scrolls
    let most: CGFloat
    let onType: (String) -> Void
    let onCommand: (String) -> Void

    var body: some View {
        let screen = run.screen
        // nobody takes a message where the run could not be read
        let isOff = host.isOff || screen?.shown.body.isRefused == true
        if hasLines {
            KitScrollPart(most: most) {
                VStack(alignment: .leading, spacing: KitSpace.s) { lines }
            }
        }
        if !isOff || !kept.draft.isEmpty {
            HStack(alignment: .bottom, spacing: 0) {
                let name = screen?.session?.name ?? ""
                BotComposer(
                    text: Binding(get: { kept.draft }, set: { onType($0) }),
                    prompt: name.isEmpty
                        ? sidecarText("bot_run_placeholder") : sidecarText("bot_run_reply_to", sidecarName(name)),
                    sendLabel: screen?.canQueue == true ? sidecarText("bot_run_steer") : String(localized: "Send"),
                    canSend: screen?.canSend == true && run.controller != nil,
                    isSending: screen?.isSending == true,
                    isOff: isOff,
                    onSend: { run.controller?.sendMessage() }
                )
                if !more.isEmpty {
                    KitMenuButton(actions: more, label: sidecarText("bot_run_stop"))
                }
            }
        }
    }

    private var hasLines: Bool {
        let screen = run.screen
        return thread.screen?.isReconnecting == true || screen?.notice != nil || screen?.session?.isCutOff == true
            || screen?.model.flatMap { BotRunWords.hold($0.holdId) } != nil
            || thread.screen?.waitingToGo.isEmpty == false || screen?.commands.isEmpty == false
            || screen?.isDraftTooLong == true
    }

    /// What went wrong, what waits to be taken, and what is typed can become.
    @ViewBuilder
    private var lines: some View {
        let screen = run.screen
        if thread.screen?.isReconnecting == true {
            KitStaleLine(text: sidecarText("sidecar_state_offline"))
        }
        if screen?.session?.isCutOff == true {
            let goOn = sidecarText("bot_session_go_on")
            KitMessage(
                text: sidecarText("bot_session_cut_off"),
                action: screen?.canGoOn == true ? KitAction(label: goOn) { run.controller?.goOn(goOn) } : nil,
                isInCard: true
            )
        }
        if let notice = screen?.notice {
            self.notice(notice)
        }
        if let model = screen?.model, let words = BotRunWords.hold(model.holdId) {
            KitNote(text: words)
                .onAppear { KitAnnouncement.say(words) }
            if !model.localModel.isEmpty {
                KitGroup {
                    KitRow(title: sidecarText("bot_run_this_device"), supporting: model.localModel) {
                        run.controller?.chooseLocalModel(model.localModel)
                    }
                }
            }
        }
        BotWaitingToGo(texts: thread.screen?.waitingToGo ?? [])
        if let commands = screen?.commands, !commands.isEmpty {
            KitGroup {
                ForEach(commands, id: \.self) { command in
                    KitRow(title: "/" + command, supporting: BotRunWords.command(command)) { onCommand(command) }
                }
            }
        }
        if screen?.isDraftTooLong == true {
            KitNote(text: sidecarText("bot_run_too_long"))
        }
    }

    /// A message steers the work under way; the menu has it wait for all of
    /// it, and stops the turn.
    private var more: [KitAction] {
        guard let screen = run.screen else { return [] }
        var acts: [KitAction] = []
        if screen.canQueue {
            acts.append(KitAction(label: sidecarText("bot_run_queue"), isEnabled: screen.canSend) {
                run.controller?.queue()
            })
        }
        if screen.canStop {
            acts.append(KitAction(label: sidecarText("bot_run_stop"), isDanger: true) { run.controller?.stopTurn() })
        }
        return acts
    }

    private func notice(_ notice: BotRunScreen.Notice) -> some View {
        let words = BotRunWords.notice(notice)
        return Button {
            run.controller?.dismissNotice()
        } label: {
            Text(verbatim: words)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(
                    BotRunWords.isFailure(notice)
                        ? themeManager.currentTheme.dangerColor : themeManager.currentTheme.textMutedColor
                )
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: KitSpace.target, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(verbatim: sidecarText("dismiss")))
        .onAppear { KitAnnouncement.say(words) }
        .onChange(of: words) { KitAnnouncement.say($0) }
    }
}

/// What the person sent that the agent hasn't taken yet.
struct BotWaitingToGo: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let texts: [String]

    var body: some View {
        ForEach(Array(texts.enumerated()), id: \.offset) { _, text in
            Text(verbatim: sidecarText("bot_run_waiting_to_go", text))
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textFaintColor)
                .lineLimit(1)
        }
    }
}
