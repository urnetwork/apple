//
//  FileCardView.swift
//  URnetwork
//
//  A file that somebody names (DESIGN-UI T43): its name, why it was found,
//  where it is, who changed it last and its first lines. The whole card opens
//  it.
//

import SwiftUI

/// One row of a card's; its words are someone else's, and none is a link.
struct FileCardRow: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let card: FileEditorCard
    var isEnabled = true
    let onOpen: () -> Void

    private static let previewLines = 5

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: KitSpace.m) {
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    Text(verbatim: card.name)
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    detail(KitRules.facts([sidecarAddress(card.path), card.why.isEmpty ? nil : card.why]))
                    detail(KitRules.facts([
                        card.location.isEmpty ? nil : card.location, sidecarSize(card.byteCount),
                        FileEditorWords.changed(by: card.writer, at: card.changedAtMillis),
                    ]))
                    if !card.preview.isEmpty {
                        preview
                    }
                    if !card.readOnly.isEmpty {
                        detail(KitRules.facts([sidecarText("bot_file_cant_edit"), card.readOnly]))
                    }
                    if !card.draftIds.isEmpty {
                        detail(sidecarText("bot_file_draft"))
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textFaintColor)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, KitSpace.edge)
            .padding(.vertical, KitSpace.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityElement(children: .combine)
    }

    /// The first lines as they stand in the file. A line that is longer than
    /// the card is cut there: the file is a tap away.
    private var preview: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line.isEmpty ? " " : KitCodeBreaks.spaced(line))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .font(themeManager.currentTheme.kitCodeFont)
        .foregroundColor(themeManager.currentTheme.textColor)
        .environment(\.layoutDirection, .leftToRight)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lines: [String] {
        card.preview.split(separator: "\n", maxSplits: Self.previewLines, omittingEmptySubsequences: false)
            .prefix(Self.previewLines).map(String.init)
    }

    @ViewBuilder
    private func detail(_ text: String?) -> some View {
        if let text {
            Text(verbatim: text)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
