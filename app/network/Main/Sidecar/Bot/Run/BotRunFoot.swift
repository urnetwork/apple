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
    @EnvironmentObject private var themeManager: ThemeManager

    @ObservedObject var run: BotHolder<BotRunController>
    @ObservedObject var thread: BotHolder<BotThreadController>
    @ObservedObject var kept: BotRunKept
    let onType: (String) -> Void
    let onCommand: (String) -> Void

    var body: some View {
        let screen = run.screen
        if thread.screen?.isReconnecting == true {
            KitStaleLine(text: sidecarText("sidecar_state_offline"))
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
        ForEach(Array((thread.screen?.waitingToGo ?? []).enumerated()), id: \.offset) { _, text in
            Text(verbatim: sidecarText("bot_run_waiting_to_go", text))
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textFaintColor)
                .lineLimit(1)
        }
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
        HStack(alignment: .bottom, spacing: 0) {
            let name = screen?.session?.name ?? ""
            BotComposer(
                text: Binding(get: { kept.draft }, set: { onType($0) }),
                prompt: name.isEmpty
                    ? sidecarText("bot_run_placeholder") : sidecarText("bot_run_reply_to", sidecarName(name)),
                sendLabel: screen?.canQueue == true ? sidecarText("bot_run_steer") : String(localized: "Send"),
                canSend: screen?.canSend == true && run.controller != nil,
                isSending: screen?.isSending == true,
                onSend: { run.controller?.sendMessage() }
            )
            if !more.isEmpty {
                KitMenuButton(actions: more, label: sidecarText("bot_run_stop"))
            }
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
