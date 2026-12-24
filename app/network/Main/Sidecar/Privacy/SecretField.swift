//
//  SecretField.swift
//  URnetwork
//
//  A field for a secret that the person types or pastes, such as a key's
//  passphrase: dots, nothing offered to fill it in, and gone with its form.
//

import SwiftUI

/// What is in a secret's field, for as long as its form is open: in no saved
/// state, and never copied out but as bytes for the sdk.
@MainActor
final class SecretEntry: ObservableObject {
    @Published var text = ""

    var isEmpty: Bool { text.isEmpty }

    /// For one try: the field keeps it for the next.
    func bytes() -> PrivateBytes { PrivateBytes(text) }

    /// For the one call that takes it, and the field is empty after.
    func take() -> PrivateBytes {
        defer { clear() }
        return PrivateBytes(text)
    }

    func clear() {
        text = ""
    }
}

struct SecretField: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let label: String
    @ObservedObject var entry: SecretEntry
    var note: String?
    /// the note says why what is in it wasn't taken
    var isWrong = false
    var isEnabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: label)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityHidden(true)
            SecureField("", text: $entry.text)
                .textFieldStyle(.plain)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(isEnabled ? ThemePalette.typedTextColor : themeManager.currentTheme.textMutedColor)
                .disabled(!isEnabled)
                // no password of the person's is offered here, nor saved from here
                .textContentType(nil)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .privacySensitive()
                .accessibilityLabel(Text(verbatim: label))
                .modifier(BotFieldShape())
            if let note {
                KitNote(text: note, tone: isWrong ? .danger : nil)
            }
        }
    }
}

extension View {
    /// Keeps a form that holds a secret out of the app switcher's picture, and
    /// on the Mac its window out of what others record or share.
    func secretForm() -> some View {
        modifier(SecretForm())
    }
}

private struct SecretForm: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.presentationActive) private var presentationActive

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .overlay {
                if !presentationActive {
                    themeManager.currentTheme.backgroundColor.ignoresSafeArea()
                }
            }
            #elseif os(macOS)
            .background(BittensorKeyWindowPrivacy())
            #endif
    }
}
