//
//  RefundCodeView.swift
//  URnetwork
//
//  A crypto payment's refund code (CryptoRefundCode), as the invoice shows it
//  while it is open and the success view after a paid invoice shows it again:
//  the code with Copy, the one line on why to keep it, and "Save as a text
//  file", which writes URnetwork-refund-code.txt where the buyer picks in the
//  save panel. The same block, words and order as ur.io's RefundCode and the
//  other apps'. The app tells the server it shows the code, so the payment is
//  unlinked from its account once it is credited and final on its chain, and
//  the code is then the only way to a refund. Nothing here sends, logs or
//  records it anywhere.
//
//  Direct-download build only, like every crypto view.
//

#if DIRECT_DOWNLOAD

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct RefundCodeView: View {

    @EnvironmentObject var themeManager: ThemeManager

    let code: String
    /// On the success view's pale card, in its ink; otherwise the invoice's
    /// colors.
    var onCard: Bool = false
    var copyToPasteboard: (String) -> Void = { text in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    /// Saves the file's text where the buyer picks (the save panel), and calls
    /// back once the file is there.
    var saveText: (String, @escaping () -> Void) -> Void = RefundCodeView.saveWithPanel

    @State private var copied = false
    /// copied or saved at least once: the buyer has the code
    @State private var kept = false

    /// The label and the line, in the app's language: on screen and in the
    /// saved file alike.
    private var label: String {
        String(localized: "Your refund code")
    }

    private var why: String {
        String(localized: "Keep it. It's the only way to get a refund: once your payment is final, it isn't linked to your account.")
    }

    private var textColor: Color {
        onCard ? themeManager.currentTheme.inverseTextColor : themeManager.currentTheme.textColor
    }

    private var mutedColor: Color {
        onCard ? themeManager.currentTheme.inverseTextColor.opacity(0.7) : themeManager.currentTheme.textMutedColor
    }

    private var actionColor: Color {
        onCard ? themeManager.currentTheme.inverseTextColor : themeManager.currentTheme.accentTextColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // set off from what is above it by a hairline, as on ur.io
            Rectangle()
                .fill(onCard ? themeManager.currentTheme.inverseTextColor.opacity(0.14) : themeManager.currentTheme.borderBaseColor)
                .frame(height: 1)
                .padding(.bottom, 8)

            Text(verbatim: label)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(mutedColor)

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                // one long word: left to right in every language, wrapping at
                // its dashes, selectable
                Text(verbatim: code)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(textColor)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .leftToRight)
                    .accessibilityIdentifier("acceptance.refundCode.value")

                Button(action: {
                    copyToPasteboard(code)
                    copied = true
                    kept = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copied = false
                    }
                }) {
                    if copied {
                        Text("Copied")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                    } else {
                        Text("Copy")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                    }
                }
                .buttonStyle(.plain)
                .foregroundColor(actionColor)
                .accessibilityLabel(Text(verbatim: "\(String(localized: "Copy")): \(label)"))
            }

            // why to keep it: the one line a buyer must not miss
            Text(verbatim: why)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(textColor)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: {
                saveText(CryptoRefundCode.fileText(code: code, label: label, why: why)) {
                    kept = true
                }
            }) {
                Text("Save as a text file")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .underline()
            }
            .buttonStyle(.plain)
            .foregroundColor(actionColor)
            .accessibilityIdentifier("acceptance.refundCode.save")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("acceptance.refundCode")
        // the paid invoice's code shows nowhere else; an open invoice shows
        // it again
        .sheetHeld(onCard && !kept)
    }

    /// The save panel, with URnetwork-refund-code.txt suggested: the text is
    /// written only where the buyer picks, as UTF-8. Cancel does nothing; a
    /// write that fails says why in the system's words.
    static func saveWithPanel(_ text: String, saved: @escaping () -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = CryptoRefundCode.fileName
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.begin { response in
            do {
                try write(text, to: response == .OK ? panel.url : nil, saved: saved)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    /// Writes the file; nil is Cancel. `saved` runs only once it is written.
    static func write(_ text: String, to url: URL?, saved: () -> Void) throws {
        guard let url else {
            return
        }
        try Data(text.utf8).write(to: url, options: .atomic)
        saved()
    }
}

#endif
