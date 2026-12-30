//
//  ComposeFields.swift
//  URnetwork
//
//  The fields of a message: who it is from, whom it goes to, its subject and
//  its text. None takes a word while the message is sent or waits for an
//  approval of its very words.
//

import SwiftUI
import URnetworkSdk

enum ComposeField: Hashable {
    case to
    case cc
    case bcc
    case subject
    case text

    /// an SdkSidecarMailRecipients* value, nil for the ones without addresses
    var recipients: String? {
        switch self {
        case .to:
            return SdkSidecarMailRecipientsTo
        case .cc:
            return SdkSidecarMailRecipientsCc
        case .bcc:
            return SdkSidecarMailRecipientsBcc
        case .subject, .text:
            return nil
        }
    }

    var label: String {
        switch self {
        case .to:
            return sidecarText("burner_to_label")
        case .cc:
            return sidecarText("burner_cc")
        case .bcc:
            return sidecarText("burner_bcc")
        case .subject:
            return sidecarText("burner_subject")
        case .text:
            return sidecarText("burner_write")
        }
    }
}

struct ComposeFields: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @ScaledMetric(relativeTo: .body) private var labelWidth: CGFloat = 56

    let screen: ComposeScreen
    @ObservedObject var texts: ComposeTexts
    let picks: ComposePicks
    let controller: ComposeController?
    let onChooseFrom: () -> Void

    @FocusState private var focus: ComposeField?
    /// the field the person was in, whose addresses are entered as they leave
    @State private var left: ComposeField?
    /// the last form the keyboard came for: once each, and never because the
    /// screen was drawn again
    @State private var focusedStart: Int64 = 0
    @State private var asksCopies = false

    private var showsCopies: Bool {
        asksCopies || !screen.cc.entered.isEmpty || !screen.bcc.entered.isEmpty
            || !texts.cc.value.isEmpty || !texts.bcc.value.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.l) {
            if screen.isFromCategory {
                KitNote(text: sidecarText("burner_reply_as_category", burnerAddress(screen.from)))
            }
            KitGroup {
                from
                recipients(.to, screen.to, $texts.to)
                if showsCopies {
                    recipients(.cc, screen.cc, $texts.cc)
                    recipients(.bcc, screen.bcc, $texts.bcc)
                }
                subject
            }
            if !screen.isLocked, !showsCopies || screen.canAttach {
                KitFlow(gap: KitSpace.s) {
                    if !showsCopies {
                        KitButton(
                            action: KitAction(label: sidecarText("burner_add_copies")) {
                                asksCopies = true
                                focus = .cc
                            },
                            weight: .text
                        )
                    }
                    ComposeAttachButton(screen: screen, picks: picks, controller: controller)
                }
            }
            ComposeFileRows(screen: screen, picks: picks, controller: controller)
            ComposeTextArea(text: typed(.text, $texts.text), isLocked: screen.isLocked)
                .focused($focus, equals: .text)
        }
        .onChange(of: focus) { next in
            // what was typed is an address once the person moves on
            if let field = left?.recipients, left != next {
                controller?.enterRecipients(in: field)
            }
            left = next
        }
        .task(id: screen.startNumber) {
            guard focusedStart != screen.startNumber, !screen.isLocked else { return }
            focusedStart = screen.startNumber
            // an answer is written, and a new message is sent to someone
            focus = screen.kind == SdkSidecarMailComposeReply ? .text : .to
        }
    }

    /// The field's text, whose edits go to the controller with their numbers.
    private func typed(_ field: ComposeField, _ text: Binding<ComposeText>) -> Binding<String> {
        Binding(
            get: { text.wrappedValue.value },
            set: { next in
                guard let number = text.wrappedValue.type(next) else { return }
                if let recipients = field.recipients {
                    controller?.setRecipientText(next, in: recipients, number: number)
                } else if field == .subject {
                    controller?.setSubject(next, number: number)
                } else {
                    controller?.setText(next, number: number)
                }
            }
        )
    }

    /// The address it goes out from. With more than one, a tap chooses.
    private var from: some View {
        let address = screen.from.isEmpty ? sidecarText("burner_choose_from") : burnerAddress(screen.from)
        let canChoose = !screen.isLocked
            && (1 < screen.froms.count || (screen.from.isEmpty && !screen.froms.isEmpty))
        return KitRow(
            title: sidecarText("burner_from"),
            end: canChoose ? .go(address) : .value(address),
            action: canChoose ? onChooseFrom : nil
        )
    }

    private func label(_ field: ComposeField) -> some View {
        // beside the first line of what is in the field, however many it has
        Text(verbatim: field.label)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .frame(minWidth: labelWidth, minHeight: KitSpace.target, alignment: .leading)
            .accessibilityHidden(true)
    }

    /// To, Cc or Bcc: each address a chip that a tap removes, and the one
    /// being typed under them.
    private func recipients(
        _ field: ComposeField,
        _ recipients: ComposeScreen.Recipients,
        _ text: Binding<ComposeText>
    ) -> some View {
        HStack(alignment: .top, spacing: KitSpace.m) {
            label(field)
            VStack(alignment: .leading, spacing: 0) {
                if !recipients.entered.isEmpty {
                    KitFlow(gap: KitSpace.s) {
                        ForEach(recipients.entered) { recipient in
                            RecipientChip(recipient: recipient, isLocked: screen.isLocked) {
                                controller?.removeRecipient(recipient.address, from: field.recipients ?? "")
                            }
                        }
                    }
                    .padding(.vertical, KitSpace.xs)
                }
                if !screen.isLocked {
                    TextField("", text: typed(field, text))
                        .textFieldStyle(.plain)
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(ThemePalette.textColor)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .submitLabel(.next)
                        #endif
                        .focused($focus, equals: field)
                        .onSubmit {
                            controller?.enterRecipients(in: field.recipients ?? "")
                            focus = next(after: field)
                        }
                        .padding(.horizontal, KitSpace.m)
                        .frame(minHeight: KitSpace.target)
                        .kitFieldBox(isFocused: focus == field)
                        .accessibilityLabel(Text(verbatim: field.label))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, KitSpace.edge)
    }

    private func next(after field: ComposeField) -> ComposeField {
        switch field {
        case .to:
            return showsCopies ? .cc : .subject
        case .cc:
            return .bcc
        case .bcc:
            return .subject
        case .subject, .text:
            return .text
        }
    }

    private var subject: some View {
        HStack(alignment: .top, spacing: KitSpace.m) {
            label(.subject)
            TextField("", text: typed(.subject, $texts.subject))
                .textFieldStyle(.plain)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(screen.isLocked ? themeManager.currentTheme.textMutedColor : ThemePalette.textColor)
                #if os(iOS)
                .submitLabel(.next)
                #endif
                .disabled(screen.isLocked)
                .focused($focus, equals: .subject)
                .onSubmit { focus = .text }
                .padding(.horizontal, KitSpace.m)
                .frame(minHeight: KitSpace.target)
                .kitFieldBox(isFocused: focus == .subject)
                .accessibilityLabel(Text(verbatim: ComposeField.subject.label))
        }
        .padding(.horizontal, KitSpace.edge)
    }
}

private struct RecipientChip: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let recipient: ComposeScreen.Recipient
    let isLocked: Bool
    let onRemove: () -> Void

    var body: some View {
        Button(action: onRemove) {
            HStack(spacing: KitSpace.xs) {
                Text(verbatim: burnerAddress(recipient.address))
                    .font(themeManager.currentTheme.kitDetailFont)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !isLocked {
                    Image(systemName: "xmark")
                        .imageScale(.small)
                }
            }
            .foregroundColor(color)
            .padding(.horizontal, KitSpace.m)
            .padding(.vertical, KitSpace.xs)
            .background(themeManager.currentTheme.backgroundColor, in: Capsule())
            .overlay(Capsule().strokeBorder(themeManager.currentTheme.borderBaseColor, lineWidth: KitSpace.hairline))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .accessibilityLabel(Text(verbatim: recipient.address))
        .accessibilityHint(isLocked ? Text(verbatim: "") : Text(verbatim: String(localized: "Remove")))
    }

    private var color: Color {
        if isLocked {
            return themeManager.currentTheme.textMutedColor
        }
        return recipient.isBad ? themeManager.currentTheme.dangerColor : themeManager.currentTheme.textColor
    }
}

/// The message's text. It is as tall as what is written, so the page scrolls
/// and the field doesn't.
private struct ComposeTextArea: View {
    @EnvironmentObject private var themeManager: ThemeManager

    @Binding var text: String
    let isLocked: Bool

    private static let minHeight: CGFloat = 200

    // the room the system's editor keeps around its text
    #if os(iOS)
    private static let inset = EdgeInsets(top: 8, leading: 5, bottom: 8, trailing: 5)
    #else
    private static let inset = EdgeInsets(top: 0, leading: 5, bottom: 0, trailing: 5)
    #endif

    var body: some View {
        // the same text, unseen, gives the editor its height
        Text(verbatim: text.isEmpty ? ComposeField.text.label : text + "\n")
            .font(themeManager.currentTheme.kitBodyFont)
            .foregroundColor(themeManager.currentTheme.textFaintColor)
            .opacity(text.isEmpty ? 1 : 0)
            .padding(Self.inset)
            .frame(maxWidth: .infinity, minHeight: Self.minHeight, alignment: .topLeading)
            .accessibilityHidden(true)
            .overlay {
                TextEditor(text: $text)
                    .font(themeManager.currentTheme.kitBodyFont)
                    .foregroundColor(isLocked ? themeManager.currentTheme.textMutedColor : ThemePalette.textColor)
                    .scrollContentBackground(.hidden)
                    .scrollDisabled(true)
                    .disabled(isLocked)
                    .accessibilityLabel(Text(verbatim: ComposeField.text.label))
            }
    }
}
