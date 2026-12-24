//
//  SupportComposer.swift
//  URnetwork
//
//  Where the person writes to support (DESIGN-UI S1): support's notice above
//  it, whole and always, then what goes with the message, and the field. Until
//  the notice is acknowledged a touch of the field opens it (S3); without the
//  notice there is no field, only why.
//

import SwiftUI
import URnetworkSdk

struct SupportComposer: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let screen: SupportScreen
    let controller: SupportController?
    @Binding var text: String
    let onNotice: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if !screen.unreadWayId.isEmpty {
                KitButton(
                    action: KitAction(
                        label: sidecarText("support_unread", screen.unreadCount),
                        systemImage: screen.unreadWayId == SdkSidecarSupportUnreadUp ? "arrow.up" : "arrow.down"
                    ) { controller?.showUnread() },
                    weight: .text
                )
                .frame(maxWidth: .infinity)
            }
            if screen.bannerId != SdkSidecarSupportBannerNone {
                // a connection that comes back is noticed by itself
                KitStaleLine(
                    text: sidecarText("support_unreached"),
                    onRetry: screen.bannerId == SdkSidecarSupportBannerUnreached ? { controller?.refresh() } : nil
                )
            }
            if let failure = SupportWords.failure(screen) {
                self.failure(failure.line, more: failure.more)
            }
            switch screen.composerId {
            case SdkSidecarSupportComposerWaiting:
                // the room it will take, so nothing moves when it comes
                Color.clear
                    .frame(height: KitSpace.target)
                    .accessibilityHidden(true)
            case SdkSidecarSupportComposerNoNotice:
                KitStaleLine(text: sidecarText("support_notice_unavailable")) { controller?.refresh() }
            case SdkSidecarSupportComposerClosed:
                KitNote(text: SupportWords.closed(screen.closedReasonId) ?? sidecarText("support_not_open"))
            default:
                notice
                attached
                SupportInput(
                    text: $text,
                    isSending: screen.isSending,
                    canSend: screen.canSend,
                    isLive: controller != nil,
                    replyEntry: screen.replyEntry,
                    onAttach: { controller?.openAttach() },
                    onNotice: screen.composerId == SdkSidecarSupportComposerAsksFirst ? onNotice : nil,
                    onSend: { controller?.sendMessage() }
                )
            }
        }
    }

    /// What just went wrong, until the next act.
    private func failure(_ line: String, more: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: line)
                .foregroundColor(themeManager.currentTheme.dangerColor)
            if let more {
                Text(verbatim: more)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
        }
        .font(themeManager.currentTheme.kitDetailFont)
        .accessibilityElement(children: .combine)
        .onAppear { KitAnnouncement.say([line, more].compactMap { $0 }.joined(separator: " ")) }
        .onChange(of: line) { KitAnnouncement.say($0) }
    }

    /// The notice's summary, never cut, and the way to all of it.
    @ViewBuilder
    private var notice: some View {
        if let notice = screen.notice {
            HStack(spacing: KitSpace.s) {
                VStack(alignment: .leading, spacing: 0) {
                    if notice.isChanged {
                        Text(verbatim: sidecarText("support_notice_changed"))
                            .foregroundColor(KitTone.caution.textColor)
                    }
                    Text(verbatim: notice.summary)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .font(themeManager.currentTheme.kitDetailFont)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                KitButton(action: KitAction(label: sidecarText("support_read_more"), run: onNotice), weight: .text)
            }
        }
    }

    /// What goes with the message, each with its Remove.
    @ViewBuilder
    private var attached: some View {
        let files = screen.attached.areFilesChecked ? screen.attached.files : []
        if !screen.replyEntry.isEmpty || !files.isEmpty || screen.attached.isBundleChecked {
            KitFlow(gap: KitSpace.s) {
                if !screen.replyEntry.isEmpty {
                    tag(sidecarText("support_reply_on", screen.replyEntry)) { controller?.clearReply() }
                }
                ForEach(files) { file in
                    tag(file.name) { controller?.removeFile(file) }
                }
                if screen.attached.isBundleChecked {
                    tag(sidecarText("support_attach_bundle")) { controller?.removeBundle() }
                }
            }
        }
    }

    private func tag(_ text: String, onRemove: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: text)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .lineLimit(1)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(themeManager.currentTheme.kitCaptionFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .frame(width: KitSpace.target, height: KitSpace.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(screen.isSending)
            .accessibilityLabel(Text("Remove"))
        }
        .padding(.leading, KitSpace.m)
        .background(
            themeManager.currentTheme.tintedBackgroundBase, in: RoundedRectangle(cornerRadius: KitRadius.small)
        )
    }
}
