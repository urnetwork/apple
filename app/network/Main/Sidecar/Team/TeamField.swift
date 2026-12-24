//
//  TeamField.swift
//  URnetwork
//
//  A field of the Team's and the Bridge's forms. It shows what the person
//  typed; the controller hears each change, and once they have left the field
//  it may say what is wrong with it.
//

import SwiftUI

struct TeamField: View {
    enum Kind {
        /// a name of the person's own
        case words
        /// an address, a domain, a link or a path: no capitals, no
        /// correction, and left to right
        case address
        /// digits alone
        case number
        /// masked, and no keyboard learns it
        case secret
    }

    @EnvironmentObject private var themeManager: ThemeManager
    @FocusState private var isFocused: Bool

    let label: String
    @Binding var text: String
    let kind: Kind
    /// under the field, nil while nothing is wrong with it
    var error: String?
    var isEnabled = true
    var onSubmit: () -> Void = {}
    /// the person has left it, with something in it
    var onLeave: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: label)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityHidden(true)
            field
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(isEnabled ? ThemePalette.typedTextColor : themeManager.currentTheme.textMutedColor)
                .focused($isFocused)
                .onSubmit(onSubmit)
                .disabled(!isEnabled)
                .padding(.horizontal, KitSpace.m)
                .frame(minHeight: KitSpace.target)
                .accessibilityLabel(Text(verbatim: label))
                .accessibilityHint(Text(verbatim: error ?? ""))
                .background(
                    themeManager.currentTheme.tintedBackgroundBase,
                    in: RoundedRectangle(cornerRadius: KitRadius.group)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: KitRadius.group)
                        .strokeBorder(
                            error == nil ? themeManager.currentTheme.borderEmphasisColor : themeManager.currentTheme.dangerColor,
                            lineWidth: KitSpace.hairline
                        )
                )
            if let error {
                KitNote(text: error)
            }
        }
        .onChange(of: isFocused) { isFocused in
            if !isFocused, !text.isEmpty {
                onLeave()
            }
        }
    }

    @ViewBuilder
    private var field: some View {
        switch kind {
        case .words:
            TextField("", text: $text)
                #if os(iOS)
                .textInputAutocapitalization(.sentences)
                #endif
        case .address:
            TextField("", text: $text)
                #if os(iOS)
                .keyboardType(.emailAddress)
                #endif
                .environment(\.layoutDirection, .leftToRight)
        case .number:
            TextField("", text: digits)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
        case .secret:
            SecureField("", text: $text)
                .privacySensitive()
        }
    }

    private var digits: Binding<String> {
        Binding(get: { text }, set: { next in
            if next.allSatisfy({ $0.isASCII && $0.isNumber }), next.count <= Self.mostDigits {
                text = next
            }
        })
    }

    private static let mostDigits = 7
}
