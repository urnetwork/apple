//
//  FileCardView.swift
//  URnetwork
//
//  A file that somebody names or a search found (DESIGN-UI T43, T46): its
//  name, why it was found, where it is, who changed it last and its first
//  lines.
//

import SwiftUI

/// One row of a card's; its words are someone else's, and none is a link.
struct FileCardRow: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let card: FileEditorCard
    var isEnabled = true
    /// whether the rows under it are open, nil for a card that says all of it
    /// itself and opens the file
    var isExpanded: Bool?
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: KitSpace.m) {
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    Text(verbatim: card.name)
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    detail(KitRules.facts([
                        sidecarAddress(card.path), card.why.isEmpty || card.mail != nil ? nil : card.why,
                    ]))
                    if isExpanded == nil, let mail = card.mail {
                        FileMailText(mail: mail)
                    }
                    detail(KitRules.facts([
                        card.location.isEmpty ? nil : card.location, sidecarSize(card.byteCount),
                        FileEditorWords.changed(card.change),
                    ]))
                    if isExpanded == nil, !card.preview.isEmpty {
                        FilePreviewText(preview: card.preview)
                    }
                    if !card.readOnly.isEmpty {
                        detail(KitRules.facts([sidecarText("bot_file_cant_edit"), card.readOnly]))
                    }
                    if !card.draftIds.isEmpty {
                        detail(sidecarText("bot_file_draft"))
                    }
                    if !card.openIn.isEmpty {
                        detail(sidecarText("bot_file_open_in", sidecarName(card.openIn), sidecarName(card.openOn)))
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                chevron
            }
            .padding(.horizontal, KitSpace.edge)
            .padding(.vertical, KitSpace.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: isExpanded.map { sidecarText($0 ? "expanded" : "collapsed") } ?? ""))
    }

    private var chevron: some View {
        Image(systemName: isExpanded == nil ? "chevron.forward" : "chevron.down")
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textFaintColor)
            .rotationEffect(.degrees(isExpanded == false ? -90 : 0))
            .flipsForRightToLeftLayoutDirection(isExpanded == false)
            .accessibilityHidden(true)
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

/// A file that a search found. The first tap shows its first lines, and a tap
/// on those opens it; the words of a mail that it was found by open the mail.
struct FileFoundCard: View {
    @State private var isShown = false

    let card: FileEditorCard
    /// the contents are still looked in, so its lines are to come
    let isReading: Bool
    let isEnabled: Bool
    /// nil where no mail can be opened
    let onMail: ((_ messageId: String) -> Void)?
    let onOpen: (_ draftId: String) -> Void
    /// what the card itself offers where the editor can't take the file
    var handOver: [KitAction] = []

    private var hasPreview: Bool { isReading || !card.preview.isEmpty }

    // one draft is what the person goes on with
    private func open() { onOpen(card.draftIds.count == 1 ? card.draftIds[0] : "") }

    var body: some View {
        KitGroup {
            FileCardRow(card: card, isEnabled: isEnabled, isExpanded: hasPreview && isShown) {
                if hasPreview {
                    isShown.toggle()
                } else {
                    open()
                }
            }
            if let mail = card.mail {
                FileTapRow(isEnabled: true, onTap: mail.messageId.isEmpty ? nil : onMail.map { onMail in { onMail(mail.messageId) } }) {
                    FileMailText(mail: mail)
                }
            }
            if isShown, !card.preview.isEmpty {
                FileTapRow(isEnabled: isEnabled, onTap: open) {
                    FilePreviewText(preview: card.preview)
                }
            }
            if 1 < card.draftIds.count {
                ForEach(Array(card.draftIds.enumerated()), id: \.element) { index, id in
                    KitRow(
                        title: sidecarText("bot_file_draft_number", index + 1), end: .go(), isEnabled: isEnabled
                    ) { onOpen(id) }
                }
            }
            ForEach(handOver, id: \.label) { act in
                KitRow(title: act.label, isEnabled: isEnabled, action: act.run)
            }
        }
    }
}

/// A part of a found file's card with a tap of its own, nil for none.
private struct FileTapRow<Content: View>: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let isEnabled: Bool
    let onTap: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        if let onTap {
            Button(action: onTap) {
                HStack(spacing: KitSpace.m) {
                    content
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.forward")
                        .font(themeManager.currentTheme.kitDetailFont)
                        .foregroundColor(themeManager.currentTheme.textFaintColor)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, KitSpace.edge)
                .padding(.vertical, KitSpace.s)
                .frame(minHeight: KitSpace.target)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
        } else {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, KitSpace.edge)
                .padding(.vertical, KitSpace.s)
        }
    }
}

/// "Dana wrote “the hotel by the river” on Dec 14", with what was searched for
/// in bold.
private struct FileMailText: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let mail: FileEditorMail

    var body: some View {
        Text(FileEditorWords.found(by: mail))
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .privacySensitive()
    }
}

/// The first lines as they stand in the file. A line that is longer than the
/// card is cut there: the file is a tap away.
private struct FilePreviewText: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let preview: String

    private static let mostLines = 5

    var body: some View {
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
        preview.split(separator: "\n", maxSplits: Self.mostLines, omittingEmptySubsequences: false)
            .prefix(Self.mostLines).map(String.init)
    }
}
