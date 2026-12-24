//
//  BotSessionJoinedView.swift
//  URnetwork
//
//  A session that another device runs, watched from here and prompted
//  (DESIGN-UI T9's Join): T1's conversation under a bar that names the device
//  and leaves it. The session goes on there. Only ordinary prompts go in: the
//  commands are T1's own.
//

import SwiftUI
import URnetworkSdk

struct BotSessionJoinedView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    /// kept where its prompt didn't arrive
    @State private var draft = BotSentDraft()
    /// the person read back, so they know what the session is
    @State private var hasReadBack = false

    let joined: BotSessionsScreen.Joined
    let rows: SidecarRows<BotThreadRow>
    let controller: BotSessionsController?

    private var name: String { BotSessionWords.name(joined.label, key: joined.key) }
    private var isLive: Bool { joined.stateId == SdkSidecarSessionJoinLive }

    var body: some View {
        BotConversation { _ in
            bar
            if isLive {
                // where a run of this device has its plan (T26)
                KitNote(text: BotSessionWords.plan(of: joined))
            }
        } transcript: {
            BotTranscript(
                rows: rows,
                disclosures: [:],
                links: BotThreadLinks(deviceName: joined.deviceName),
                hasNewest: true,
                onOlder: { controller?.loadOlderJoined() },
                onNewer: { controller?.loadNewerJoined() },
                onNewest: { controller?.setAtNewestJoined(true) },
                onAtNewest: {
                    controller?.setAtNewestJoined($0)
                    hasReadBack = hasReadBack || !$0
                }
            ) {
                switch joined.stateId {
                case SdkSidecarSessionJoinLive:
                    EmptyView()
                case SdkSidecarSessionJoinEnded:
                    let ended = sidecarText("bot_agents_live_unavailable")
                    KitMessage(text: ended)
                        .onAppear { KitAnnouncement.say(ended) }
                default:
                    KitSkeleton(count: 3)
                }
            }
        } foot: { _ in
            if isLive {
                // where the person writes: over a long thread nobody sees it
                if joined.sentCount == 0 && !hasReadBack {
                    KitNote(text: sidecarText("bot_sessions_join_scope"))
                }
                BotComposer(
                    text: $draft.text,
                    prompt: sidecarText("bot_run_reply_to", sidecarName(name)),
                    canSend: !BotFold.trimmed(draft.text).isEmpty && !joined.isSending,
                    isSending: joined.isSending,
                    onSend: { controller?.sendToJoined(draft.send()) }
                )
            }
        }
        .onChange(of: joined.sentCount) { _ in
            draft.arrived()
        }
    }

    private var bar: some View {
        HStack(spacing: KitSpace.s) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: name)
                    .font(themeManager.currentTheme.kitBodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: sidecarText(
                    "bot_sessions_join_holder",
                    joined.deviceName.isEmpty
                        ? sidecarText("bot_sessions_another_device") : sidecarName(joined.deviceName)
                ))
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            KitButton(action: KitAction(label: sidecarText("bot_sessions_leave")) { controller?.leaveJoined() }, weight: .text)
        }
        .frame(minHeight: KitSpace.row)
    }
}
