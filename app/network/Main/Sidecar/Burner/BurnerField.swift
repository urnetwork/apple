//
//  BurnerField.swift
//  URnetwork
//
//  The fields of Burner's forms. What is typed goes to the controller at once.
//

import SwiftUI

enum BurnerFieldKind {
    case text
    /// an address, a name for one, or a domain: no capitals, no correction,
    /// and left to right
    case address
    /// a name of a login: as typed, and no keyboard learns it
    case login
    /// masked
    case password
    /// more than one line
    case lines
}

/// A field with its name over it, which a screen reader says too.
struct BurnerField: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let label: String
    @Binding var text: String
    var prompt = ""
    var kind = BurnerFieldKind.text
    var isEnabled = true
    var onSubmit: () -> Void = {}

    // room for some lines, more of it with larger text
    @ScaledMetric(relativeTo: .body) private var linesHeight: CGFloat = 112

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: label)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityHidden(true)
            field
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(isEnabled ? ThemePalette.typedTextColor : themeManager.currentTheme.textMutedColor)
                .disabled(!isEnabled)
                .accessibilityLabel(Text(verbatim: label))
                .background(
                    themeManager.currentTheme.tintedBackgroundBase,
                    in: RoundedRectangle(cornerRadius: KitRadius.group)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: KitRadius.group)
                        .strokeBorder(themeManager.currentTheme.borderEmphasisColor, lineWidth: KitSpace.hairline)
                )
        }
    }

    private var hint: Text {
        Text(verbatim: prompt).foregroundColor(themeManager.currentTheme.textFaintColor)
    }

    @ViewBuilder
    private var field: some View {
        switch kind {
        case .text:
            line(TextField("", text: $text, prompt: hint))
        case .address:
            plain(line(TextField("", text: $text, prompt: hint)))
                #if os(iOS)
                .keyboardType(.emailAddress)
                #endif
                .environment(\.layoutDirection, .leftToRight)
        case .login:
            plain(line(TextField("", text: $text, prompt: hint)))
        case .password:
            plain(line(SecureField("", text: $text, prompt: hint)))
        case .lines:
            plain(
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .padding(KitSpace.xs)
                    .frame(height: linesHeight)
            )
        }
    }

    private func line(_ field: some View) -> some View {
        field
            .textFieldStyle(.plain)
            .onSubmit(onSubmit)
            .padding(.horizontal, KitSpace.m)
            .frame(minHeight: KitSpace.target)
    }

    // as typed: no capitals, no correction, nothing learned
    private func plain(_ field: some View) -> some View {
        field
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
    }
}

/// A field that begins with what is there, and hands each edit on. What is
/// typed is in the field alone, and goes with it.
struct BurnerEditField: View {
    let label: String
    var begins = ""
    var kind = BurnerFieldKind.text
    var isEnabled = true
    let onEdit: (String) -> Void

    @State private var text = ""
    @State private var last: String?

    var body: some View {
        BurnerField(label: label, text: $text, kind: kind, isEnabled: isEnabled)
            .onAppear {
                guard last == nil else { return }
                last = begins
                text = begins
            }
            .onChange(of: text) { next in
                guard let last, next != last else { return }
                self.last = next
                onEdit(next)
            }
    }
}
