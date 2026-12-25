//
//  SupportInput.swift
//  URnetwork
//
//  Where a message to support is typed: the field and Send, with Attach where
//  there is something to attach. The conversation has it, and the form that
//  needs no Sidecar.
//

import SwiftUI

struct SupportInput: View {
    @EnvironmentObject private var themeManager: ThemeManager

    @Binding var text: String
    let isSending: Bool
    let canSend: Bool
    /// there is a controller to type for
    let isLive: Bool
    /// the item the message goes on with: a new one takes the keyboard
    var replyEntry = ""
    var onAttach: (() -> Void)?
    /// what a touch of the field runs until it is done
    var onNotice: (() -> Void)?
    let onSend: () -> Void

    @FocusState private var isWriting: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: KitSpace.s) {
            if let onAttach {
                circle(
                    "paperclip",
                    label: sidecarText("support_attach_title"),
                    fill: themeManager.currentTheme.tintedBackgroundBase,
                    ink: themeManager.currentTheme.textColor,
                    isEnabled: !isSending && isLive,
                    run: onAttach
                )
            }
            if let onNotice {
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
                .disabled(isSending || !isLive)
                .accessibilityLabel(Text(verbatim: sidecarText("support_write")))
                .modifier(SupportFieldShape())
            }
            if isSending {
                ProgressView()
                    .frame(width: KitSpace.target, height: KitSpace.target)
                    .accessibilityLabel(Text(verbatim: sidecarText("support_status_sending")))
            } else {
                let canSend = canSend && isLive
                circle(
                    "arrow.up",
                    label: String(localized: "Send"),
                    fill: canSend ? .urPink : themeManager.currentTheme.tintedBackgroundBase,
                    ink: canSend
                        ? themeManager.currentTheme.onAccentTextColor
                        : themeManager.currentTheme.textFaintColor,
                    isEnabled: canSend,
                    run: onSend
                )
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .onChange(of: replyEntry) { entry in
            // the keyboard comes because the person said to reply
            if !entry.isEmpty {
                isWriting = true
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

/// The field's text and its controller's draft, each told of the other: the
/// draft goes in the field wherever `draftVersion` is another, and what the
/// person types goes to `onType`.
struct SupportTyping: ViewModifier {
    @Binding var text: String
    let draft: String
    let draftVersion: Int64
    let onType: (String) -> Void

    /// the draft on its way into the field, which is no change of the person's
    @State private var taken: String?

    func body(content: Content) -> some View {
        content
            .kitOnChange(of: draftVersion) { _ in
                taken = draft
                text = draft
            }
            .onChange(of: text) { typed in
                let isTaken = typed == taken
                taken = nil
                if !isTaken {
                    onType(typed)
                }
            }
    }
}
