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
/// and Send turns. Where nobody can take a message (`isOff`) it shows only what
/// was typed before, which can still be selected and copied.
struct BotComposer: View {
    @EnvironmentObject private var themeManager: ThemeManager

    @ScaledMetric(relativeTo: .body) private var lineHeight: CGFloat = 24

    @Binding var text: String
    let prompt: String
    var sendLabel = String(localized: "Send")
    let canSend: Bool
    let isSending: Bool
    var isOff = false
    /// the field takes the keyboard each time that this rises
    var focusCount: Int64 = 0
    let onSend: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        if !isOff {
            field
                .kitOnChange(of: focusCount) { count in
                    if 0 < count {
                        isFocused = true
                    }
                }
        } else if !text.isEmpty {
            HStack(alignment: .bottom, spacing: KitSpace.s) {
                KitScrollPart(most: 6 * lineHeight, name: prompt) {
                    Text(verbatim: text)
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .textSelection(.enabled)
                }
                .modifier(BotFieldShape())
                arrow
            }
        }
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: KitSpace.s) {
            TextField(
                "",
                text: $text,
                prompt: Text(verbatim: prompt).foregroundColor(themeManager.currentTheme.textFaintColor),
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .focused($isFocused)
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
                arrow
            }
        }
    }

    private var arrow: some View {
        let isOn = canSend && !isOff
        return Button(action: onSend) {
            Image(systemName: "arrow.up")
                .foregroundColor(isOn ? themeManager.currentTheme.onAccentTextColor : themeManager.currentTheme.textFaintColor)
                .frame(width: KitSpace.target, height: KitSpace.target)
                .background(isOn ? .urPink : themeManager.currentTheme.tintedBackgroundBase, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .keyboardShortcut(.return, modifiers: .command)
        .accessibilityLabel(Text(verbatim: sendLabel))
        .help(Text(verbatim: sendLabel))
    }
}

/// What is typed for a conversation that keeps no draft of its own, and what
/// of it is on its way. What arrived empties the field only while that still
/// holds exactly what was sent: anything else is the next message.
struct BotSentDraft {
    var text = ""
    private var sent: String?
    private var arrivedCount: Int64 = 0

    mutating func send() -> String {
        sent = text
        return text
    }

    /// `count` is of all that arrived since the conversation opened. One that
    /// opened again counts from nothing, which says nothing of what was sent.
    mutating func arrived(count: Int64) {
        if arrivedCount < count {
            if text == sent {
                text = ""
            }
            sent = nil
        }
        arrivedCount = count
    }
}

/// What stands in an answer's field, and what was told of it last: each change
/// is told once, and an emptied field is one too.
struct BotAnswerText {
    var text: String
    private var told: String

    init(_ held: String) {
        text = held
        told = held
    }

    /// What is typed now, nil where that was told already.
    mutating func typed() -> String? {
        guard text != told else { return nil }
        told = text
        return text
    }

    /// Only a text that didn't come from here, cleared or restored, takes the
    /// place of what is typed.
    mutating func follow(_ held: String) {
        guard text != held, held.isEmpty || text.isEmpty else { return }
        text = held
        told = held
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

    @State private var answer: BotAnswerText

    init(label: String, held: String, isEnabled: Bool = true, onChange: @escaping (String) -> Void) {
        self.label = label
        self.held = held
        self.isEnabled = isEnabled
        self.onChange = onChange
        _answer = State(initialValue: BotAnswerText(held))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: label)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityHidden(true)
            TextField("", text: $answer.text, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(isEnabled ? ThemePalette.typedTextColor : themeManager.currentTheme.textMutedColor)
                .disabled(!isEnabled)
                .accessibilityLabel(Text(verbatim: label))
                .modifier(BotFieldShape())
        }
        .kitOnChange(of: answer.text) { _ in
            if let typed = answer.typed() {
                onChange(typed)
            }
        }
        .onChange(of: held) { answer.follow($0) }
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
