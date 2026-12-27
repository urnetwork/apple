//
//  NameParts.swift
//  URnetwork
//
//  What the forms about a name have alike: a field, and the box that says who
//  reads what is sent.
//

import SwiftUI
import URnetworkSdk

/// A field of a form about a name. What is wrong with it is said once the person
/// has left it.
struct NameField: View {
    enum Kind {
        /// a name of a person or a thing
        case words
        /// a network's name or a number: no capitals, no correction
        case name
        case email
        /// several lines, one address each
        case links
        /// the person's own sentences
        case sentences
    }

    @EnvironmentObject private var themeManager: ThemeManager
    @FocusState private var isFocused: Bool
    @State private var wasLeft = false

    let label: String
    @Binding var text: String
    var kind = Kind.words
    var note: String?
    var error: String?
    /// what is wrong is said while the person types
    var saysErrorAtOnce = false
    var isEnabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: label)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityHidden(true)
            field
                .textFieldStyle(.plain)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(isEnabled ? ThemePalette.typedTextColor : themeManager.currentTheme.textMutedColor)
                .focused($isFocused)
                .disabled(!isEnabled)
                .autocorrectionDisabled(kind != .sentences)
                #if os(iOS)
                .textInputAutocapitalization(kind == .sentences ? .sentences : kind == .words ? .words : .never)
                .keyboardType(kind == .email ? .emailAddress : kind == .links ? .URL : .default)
                #endif
                .accessibilityLabel(Text(verbatim: label))
                .modifier(BotFieldShape())
            if let shownError {
                KitNote(text: shownError, tone: .caution)
            }
            if let note {
                KitNote(text: note)
            }
        }
        .onChange(of: isFocused) { isFocused in
            if !isFocused {
                wasLeft = true
            }
        }
    }

    private var shownError: String? { saysErrorAtOnce || wasLeft ? error : nil }

    @ViewBuilder
    private var field: some View {
        switch kind {
        case .words:
            TextField("", text: $text)
        case .name, .email:
            TextField("", text: $text)
                .environment(\.layoutDirection, .leftToRight)
        case .links:
            TextField("", text: $text, axis: .vertical)
                .lineLimit(2...8)
                .environment(\.layoutDirection, .leftToRight)
        case .sentences:
            TextField("", text: $text, axis: .vertical)
                .lineLimit(3...12)
        }
    }
}

/// How much of a text there is still room for, once that is little.
struct NameLeftOver: View {
    let count: Int64

    var body: some View {
        if count < 200 {
            KitNote(text: count.formatted(), tone: count < 0 ? .caution : nil)
        }
    }
}

/// "I've read who can see this", unticked at first, and the page that says who.
/// Nothing is sent without it.
struct NameDisclosure: View {
    @Binding var isAccepted: Bool
    var isEnabled = true

    @State private var isShown = false

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("name_disclosure_accept"), end: .toggle(isOn: isAccepted) { isAccepted = $0 },
                    isEnabled: isEnabled, isWhole: true
                )
                KitRow(title: sidecarText("name_disclosure_title"), end: .go(), action: { isShown = true })
            }
        }
        .signedInSheet(isPresented: $isShown) {
            NameDisclosureSheet { isShown = false }
        }
    }
}

private struct NameDisclosureSheet: View {
    let close: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("name_disclosure_title")) {
            KitPlainText(text: sidecarText("name_disclosure_summary"))
                .padding(.top, KitSpace.gap(.block))
            ForEach(lines, id: \.self) { line in
                KitPlainText(text: line)
                    .padding(.top, KitSpace.m)
            }
        } foot: {
            KitButton(
                action: KitAction(label: String(localized: "Done"), run: close), weight: .primary, isFullWidth: true
            )
        }
    }

    private var lines: [String] {
        [
            sidecarText("name_disclosure_kept"), sidecarText("name_disclosure_agent"),
            sidecarText("name_disclosure_person"), sidecarText("name_disclosure_other_side"),
            sidecarText("name_disclosure_private"), sidecarText("name_disclosure_law"),
        ]
    }
}

/// Pages that somebody named, each opened in the browser at a tap and shown as it
/// is written.
struct NameLinkRows: View {
    @Environment(\.openURL) private var openURL

    let links: [String]

    var body: some View {
        ForEach(Array(links.enumerated()), id: \.offset) { _, link in
            KitRow(
                title: sidecarAddress(link), end: NameWords.page(link) == nil ? .none : .go(), titleLines: 3,
                action: NameWords.page(link).map { url in { openURL(url) } }
            )
        }
    }
}

extension DeviceManager {
    /// The network has another name: the sign-in is renewed, whose token carries
    /// the name that every page shows.
    func takeNetworkName() {
        do {
            try device?.refreshToken(0)
        } catch {
            // the next renewal brings it
            print("[name] the sign-in couldn't be renewed: \(error.localizedDescription)")
        }
    }
}
