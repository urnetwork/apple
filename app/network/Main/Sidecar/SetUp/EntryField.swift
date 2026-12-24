//
//  EntryField.swift
//  URnetwork
//
//  The field for a secret that brings a device into its network: the 12 words
//  of a recovery code, or the passphrase that a computer's keys had.
//

import SwiftUI

struct EntryField: View {
    @Environment(\.presentationActive) private var presentationActive

    let label: String
    /// A secret: the page's own field alone has it, and it goes once it was
    /// used.
    @Binding var text: String
    var kind = BurnerFieldKind.lines
    var isEnabled = true
    /// grows with each entry that was used up
    let useCount: Int

    var body: some View {
        BurnerField(label: label, text: $text, kind: kind, isEnabled: isEnabled)
            // another field, whose undo has nothing of the last entry
            .id(useCount)
            .environment(\.layoutDirection, .leftToRight)
            .privacySensitive()
            // not in the app switcher's picture
            .opacity(presentationActive ? 1 : 0)
            #if os(macOS)
            .background(BittensorKeyWindowPrivacy())
            #endif
    }
}

/// The same with what it does, why the last entry did nothing, and the one
/// button that uses it.
struct EntryForm: View {
    let field: EntryField
    var help: String?
    let error: String?
    let isBusy: Bool
    let act: KitAction

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            field
            if let help {
                KitNote(text: help)
            }
            if let error {
                EntryError(text: error)
            }
            KitButton(
                action: KitAction(
                    label: act.label,
                    isDanger: act.isDanger,
                    isEnabled: act.isEnabled && field.isEnabled && !isBlank,
                    run: act.run
                ),
                weight: .primary,
                isFullWidth: true,
                isBusy: isBusy
            )
        }
    }

    private var isBlank: Bool {
        // a passphrase can be of spaces alone
        field.kind == .password
            ? field.text.isEmpty
            : field.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Why it did nothing, read out as it comes.
struct EntryError: View {
    let text: String

    var body: some View {
        KitNote(text: text, tone: .danger)
            .onAppear { KitAnnouncement.say(text) }
            .onChange(of: text) { KitAnnouncement.say($0) }
    }
}
