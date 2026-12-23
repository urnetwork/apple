//
//  KitOutcome.swift
//  URnetwork
//
//  Words on a page of their own: what came of the last thing the person did,
//  and a text shown whole on a card.
//

import SwiftUI

/// What came of what the person did, over the content it changed. It is said
/// to a screen reader as it comes. Nothing at all for nil or no words.
struct KitOutcome: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String?
    /// one thing to do about it
    let action: KitAction?

    init(_ text: String?, action: KitAction? = nil) {
        self.text = text
        self.action = action
    }

    var body: some View {
        if let text, !text.isEmpty {
            HStack(spacing: KitSpace.s) {
                Text(verbatim: text)
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let action {
                    KitButton(action: action, weight: .text)
                }
            }
            .padding(.leading, KitSpace.edge)
            .padding(.top, KitSpace.gap(.block))
            .onAppear { KitAnnouncement.say(text) }
            .onChange(of: text) { KitAnnouncement.say($0) }
        }
    }
}

/// A text whole on its card, to read and to copy: what an act does, or a
/// number to compare, which reads left to right in every language.
struct KitCardText: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    var isCode = false
    var isMuted = false
    /// what a person reads before they agree, in the size of a message
    var isLarge = false

    var body: some View {
        let words = Text(verbatim: text)
            .foregroundColor(isMuted ? themeManager.currentTheme.textMutedColor : themeManager.currentTheme.textColor)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, KitSpace.edge)
            .padding(.vertical, KitSpace.m)
        if isCode {
            words
                .font(themeManager.currentTheme.kitCodeFont)
                .environment(\.layoutDirection, .leftToRight)
        } else {
            words
                .font(isLarge ? themeManager.currentTheme.kitBodyFont : themeManager.currentTheme.kitDetailFont)
        }
    }
}
