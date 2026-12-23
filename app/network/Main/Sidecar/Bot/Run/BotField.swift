//
//  BotField.swift
//  URnetwork
//
//  Where the person writes to their agents: the composer at the foot of a
//  conversation (DESIGN-UI T1, T5, T9), and the field of an answer (T22, T32).
//

import SwiftUI

/// The field a message is written in and its Send. It grows to six lines and
/// scrolls from there. While a message is on its way the field takes no text
/// and Send turns.
struct BotComposer: View {
    @EnvironmentObject private var themeManager: ThemeManager

    @Binding var text: String
    let prompt: String
    var sendLabel = String(localized: "Send")
    let canSend: Bool
    let isSending: Bool
    let onSend: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: KitSpace.s) {
            TextField(
                "",
                text: $text,
                prompt: Text(verbatim: prompt).foregroundColor(themeManager.currentTheme.textFaintColor),
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .lineLimit(1...6)
            .font(themeManager.currentTheme.kitBodyFont)
            .foregroundColor(ThemePalette.typedTextColor)
            .disabled(isSending)
            .accessibilityLabel(Text(verbatim: prompt))
            .modifier(BotFieldShape())

            if isSending {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: KitSpace.target, height: KitSpace.target)
                    .accessibilityLabel(Text(verbatim: sendLabel))
            } else {
                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .foregroundColor(
                            canSend ? themeManager.currentTheme.onAccentTextColor : themeManager.currentTheme.textFaintColor
                        )
                        .frame(width: KitSpace.target, height: KitSpace.target)
                        .background(canSend ? .urPink : themeManager.currentTheme.tintedBackgroundBase, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityLabel(Text(verbatim: sendLabel))
                .help(Text(verbatim: sendLabel))
            }
        }
    }
}

/// What is typed for a conversation that keeps no draft of its own, and what
/// of it is on its way. What arrived empties the field only while that still
/// holds exactly what was sent: anything else is the next message.
struct BotSentDraft {
    var text = ""
    private var sent: String?

    mutating func send() -> String {
        sent = text
        return text
    }

    mutating func arrived() {
        if text == sent {
            text = ""
        }
        sent = nil
    }
}

/// An answer in the person's own words. `held` is the controller's, which
/// follows what is typed: only a text that didn't come from here, cleared or
/// restored, replaces it.
struct BotAnswerField: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let label: String
    let held: String
    let isEnabled: Bool
    let onChange: (String) -> Void

    @State private var text: String

    init(label: String, held: String, isEnabled: Bool = true, onChange: @escaping (String) -> Void) {
        self.label = label
        self.held = held
        self.isEnabled = isEnabled
        self.onChange = onChange
        _text = State(initialValue: held)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: label)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityHidden(true)
            TextField("", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(isEnabled ? ThemePalette.typedTextColor : themeManager.currentTheme.textMutedColor)
                .disabled(!isEnabled)
                .accessibilityLabel(Text(verbatim: label))
                .modifier(BotFieldShape())
        }
        .onChange(of: text) { typed in
            if typed != held {
                onChange(typed)
            }
        }
        .onChange(of: held) { held in
            if text != held, held.isEmpty || text.isEmpty {
                text = held
            }
        }
    }
}

struct BotFieldShape: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, KitSpace.m)
            .padding(.vertical, KitSpace.s)
            .frame(maxWidth: .infinity, minHeight: KitSpace.target, alignment: .leading)
            .background(
                themeManager.currentTheme.tintedBackgroundBase, in: RoundedRectangle(cornerRadius: KitRadius.group)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KitRadius.group)
                    .strokeBorder(themeManager.currentTheme.borderBaseColor, lineWidth: KitSpace.hairline)
            )
            .contentShape(Rectangle())
    }
}
