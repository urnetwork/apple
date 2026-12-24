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
    @Environment(\.presentationActive) private var presentationActive
    @State private var isShown = false
    #if os(iOS)
    @State private var isCaptured = false
    #else
    private let isCaptured = false
    #endif

    let label: String
    @ObservedObject var entry: SecretEntry
    var note: String?
    /// the note says why what is in it wasn't taken
    var isWrong = false
    var isEnabled = true
    /// the person may look at what they typed. It is only read then, so that
    /// no keyboard learns or offers it
    var hasEye = false
    /// said while they look at it, where the system can't keep it out of a
    /// screenshot
    var screenshotNote: String?

    /// Shown to the person alone: not once it is gone, in a recording, or
    /// behind another app.
    private var isRead: Bool { isShown && !entry.isEmpty && !isCaptured && presentationActive }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: label)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityHidden(true)
            HStack(spacing: KitSpace.s) {
                if isRead {
                    Text(verbatim: sidecarAddress(entry.text))
                        .font(themeManager.currentTheme.kitCodeFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .privacySensitive()
                } else {
                    field
                }
                if hasEye {
                    eye
                }
            }
            .modifier(BotFieldShape())
            #if os(iOS)
            if isRead, let screenshotNote {
                KitNote(text: screenshotNote, tone: .caution)
                    .onAppear { KitAnnouncement.say(screenshotNote) }
            }
            #endif
            if let note {
                KitNote(text: note, tone: isWrong ? .danger : nil)
            }
        }
        // what is typed next is hidden again
        .onChange(of: entry.isEmpty) {
            if $0 {
                isShown = false
            }
        }
        #if os(iOS)
        .onAppear { isCaptured = UIScreen.main.isCaptured }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
            isCaptured = UIScreen.main.isCaptured
        }
        #endif
    }

    private var field: some View {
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
    }

    private var eye: some View {
        Button { isShown.toggle() } label: {
            Image(systemName: isRead ? "eye.slash" : "eye")
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .frame(minWidth: KitSpace.icon, minHeight: KitSpace.icon)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(entry.isEmpty || !isEnabled || isCaptured)
        .accessibilityLabel(Text(verbatim: isRead ? String(localized: "Hide") : String(localized: "Show")))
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
