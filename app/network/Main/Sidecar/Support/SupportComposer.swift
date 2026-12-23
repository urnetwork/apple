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
    /// the person has left the newest message
    let showsNewest: Bool
    let onNotice: () -> Void
    let onNewest: () -> Void

    @FocusState private var isWriting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if showsNewest && 0 < screen.unreadCount {
                KitButton(
                    action: KitAction(label: sidecarText("support_unread", screen.unreadCount), run: onNewest),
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
                field
            }
        }
        .onChange(of: screen.replyEntry) { entry in
            // the keyboard comes because the person said to reply
            if !entry.isEmpty {
                isWriting = true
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

    /// Attach, the field and Send.
    private var field: some View {
        HStack(alignment: .bottom, spacing: KitSpace.s) {
            circle(
                "paperclip",
                label: sidecarText("support_attach_title"),
                fill: themeManager.currentTheme.tintedBackgroundBase,
                ink: themeManager.currentTheme.textColor,
                isEnabled: !screen.isSending && controller != nil
            ) { controller?.openAttach() }

            if screen.composerId == SdkSidecarSupportComposerAsksFirst {
                Button(action: onNotice) {
                    Text(verbatim: text.isEmpty ? sidecarText("support_write") : text)
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .lineLimit(6)
                        .modifier(SupportFieldShape())
                }
                .buttonStyle(.plain)
            } else {
                TextField(
                    "",
                    text: $text,
                    prompt: Text(verbatim: sidecarText("support_write"))
                        .foregroundColor(themeManager.currentTheme.textFaintColor),
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(ThemePalette.typedTextColor)
                .focused($isWriting)
                .disabled(screen.isSending || controller == nil)
                .accessibilityLabel(Text(verbatim: sidecarText("support_write")))
                .modifier(SupportFieldShape())
            }

            if screen.isSending {
                ProgressView()
                    .frame(width: KitSpace.target, height: KitSpace.target)
                    .accessibilityLabel(Text(verbatim: sidecarText("support_status_sending")))
            } else {
                let canSend = screen.canSend && controller != nil
                circle(
                    "arrow.up",
                    label: String(localized: "Send"),
                    fill: canSend ? .urPink : themeManager.currentTheme.tintedBackgroundBase,
                    ink: canSend
                        ? themeManager.currentTheme.onAccentTextColor
                        : themeManager.currentTheme.textFaintColor,
                    isEnabled: canSend
                ) { controller?.sendMessage() }
                    .keyboardShortcut(.return, modifiers: .command)
            }
        }
    }

    private func circle(
        _ systemImage: String,
        label: String,
        fill: Color,
        ink: Color,
        isEnabled: Bool,
        run: @escaping () -> Void
    ) -> some View {
        Button(action: run) {
            Image(systemName: systemImage)
                .foregroundColor(ink)
                .frame(width: KitSpace.target, height: KitSpace.target)
                .background(fill, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(Text(verbatim: label))
        .help(Text(verbatim: label))
    }
}

/// The field's card, the same while it is a button.
private struct SupportFieldShape: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, KitSpace.m)
            .padding(.vertical, KitSpace.s)
            .frame(maxWidth: .infinity, minHeight: KitSpace.target, alignment: .leading)
            .background(
                themeManager.currentTheme.tintedBackgroundBase, in: RoundedRectangle(cornerRadius: KitRadius.group)
            )
            .contentShape(Rectangle())
    }
}
