//
//  SupportMessage.swift
//  URnetwork
//
//  One message of the conversation. Its text can be selected and copied, and
//  nothing in it is made a link or a button.
//

import SwiftUI
import URnetworkSdk

struct SupportMessage: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let row: SupportScreen.Row
    let acts: [KitAction]
    let isBusy: Bool

    private var isFromSupport: Bool { row.senderId == SdkSidecarSupportSenderSupport }

    var body: some View {
        VStack(alignment: isFromSupport ? .leading : .trailing, spacing: KitSpace.xs) {
            if !row.text.isEmpty || !sent.isEmpty {
                if row.showsSender, let sender = SupportWords.sender(row.senderId) {
                    caption(KitRules.facts([row.agentName, sender]) ?? "")
                }
                bubble
            }
            if row.isItemEnd || !row.outboxId.isEmpty {
                foot
            }
        }
        .frame(maxWidth: .infinity, alignment: isFromSupport ? .leading : .trailing)
        .padding(.vertical, KitSpace.xs)
    }

    /// What went with it, each by its name and its size.
    private var sent: [String] {
        let files = row.files.map { KitRules.facts([sidecarName($0.name), sidecarSize($0.byteCount)]) ?? "" }
        let bundle = row.bundleEventCount.flatMap {
            KitRules.facts([sidecarText("support_attach_bundle"), sidecarText("support_bundle_events", Int($0))])
        }
        return files + [bundle].compactMap { $0 }
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            if !row.text.isEmpty {
                Text(verbatim: row.text)
                    .font(themeManager.currentTheme.kitBodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .textSelection(.enabled)
            }
            ForEach(Array(sent.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line)
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
        }
        .padding(.horizontal, KitSpace.m)
        .padding(.vertical, KitSpace.s)
        .background(tint)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .clipShape(RoundedRectangle(cornerRadius: KitRadius.group))
        .padding(isFromSupport ? .trailing : .leading, KitSpace.xxl)
    }

    private var tint: Color {
        switch row.senderId {
        case SdkSidecarSupportSenderSupport: return .clear
        case SdkSidecarSupportSenderYou: return KitColor.mine
        default: return KitColor.agent
        }
    }

    /// Under an item's last message its number and its status, under one still
    /// here where that stands, and what can be done.
    private var foot: some View {
        HStack(spacing: KitSpace.s) {
            if !row.entry.isEmpty {
                caption(SupportWords.number(row.entry))
            }
            if !row.outboxId.isEmpty {
                let outbox = SupportWords.outbox(row.outboxId)
                KitChip(text: outbox.text, tone: outbox.tone)
            } else if let status = SupportWords.status(row.statusId, fixedVersion: row.fixedVersion) {
                KitChip(text: status, tone: SupportWords.tone(row.statusId))
            }
            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(Text(verbatim: sidecarText("support_status_sending")))
            } else if !acts.isEmpty {
                KitMenuButton(actions: acts, label: sidecarText("support_item_actions", row.entry))
            }
        }
        .frame(minHeight: KitSpace.icon)
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitCaptionFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
    }
}
