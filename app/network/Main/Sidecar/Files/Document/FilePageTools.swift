//
//  FilePageTools.swift
//  URnetwork
//
//  The one line of tools of a page: the kind of the row, the styles, a link, and
//  how deep it stands. Over the keyboard on a phone, under the bar on a Mac.
//

import SwiftUI
import URnetworkSdk

struct FilePageTools: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let desk: FileDocumentDesk
    let page: FileDocument.Page
    /// several rows are selected, and these are for one
    let isResting: Bool
    let onOpenLink: (String) -> Void

    @State private var isLinking = false
    @State private var address = ""

    private struct Kind: Identifiable {
        let kindId: String
        let level: Int
        var id: String { "\(kindId) \(level)" }
    }

    private static let kinds = [
        Kind(kindId: SdkFileRowText, level: 0), Kind(kindId: SdkFileRowHeading, level: 1),
        Kind(kindId: SdkFileRowHeading, level: 2), Kind(kindId: SdkFileRowHeading, level: 3),
        Kind(kindId: SdkFileRowBullet, level: 0), Kind(kindId: SdkFileRowNumber, level: 0),
        Kind(kindId: SdkFileRowCheck, level: 0), Kind(kindId: SdkFileRowCode, level: 0),
    ]

    /// Underline is a document's, and code is Markdown's.
    private var kinds: [Kind] { Self.kinds.filter { !page.canUnderline || $0.kindId != SdkFileRowCode } }

    private var hasRow: Bool { page.selectedRowId != 0 && !isResting }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                kind
                style(SdkFileMarkBold, "bold", key: "b")
                style(SdkFileMarkItalic, "italic", key: "i")
                style(SdkFileMarkStrike, "strikethrough", key: "x", modifiers: [.command, .shift])
                if page.canUnderline {
                    style(SdkFileMarkUnderline, "underline", key: "u")
                } else {
                    style(SdkFileMarkCode, "chevron.left.forwardslash.chevron.right")
                }
                tool(
                    FileDocumentWords.style(SdkFileMarkLink), "link", isOn: !page.selectedLink.isEmpty,
                    isEnabled: hasRow
                ) {
                    address = page.selectedLink
                    isLinking = true
                }
                .keyboardShortcut("k", modifiers: .command)
                tool(sidecarText("file_doc_deeper"), "increase.indent", isEnabled: page.canIndent && !isResting) { indent(true) }
                tool(sidecarText("file_doc_less_deep"), "decrease.indent", isEnabled: page.canOutdent && !isResting) { indent(false) }
                add
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: sidecarText("file_doc_tools")))
        .signedInSheet(isPresented: $isLinking) { linkSheet }
    }

    private var kind: some View {
        Menu {
            ForEach(kinds) { kind in
                Toggle(isOn: Binding(
                    get: { page.selectedKindId == kind.kindId && (kind.level == 0 || page.selectedLevel == kind.level) },
                    set: { _ in
                        let id = page.selectedRowId
                        desk.act { $0.setRowKind(id, kindId: kind.kindId, level: kind.level) }
                    }
                )) {
                    Text(verbatim: FileDocumentWords.row(kind.kindId, level: kind.level))
                }
            }
        } label: {
            Text(verbatim: FileDocumentWords.row(page.selectedKindId, level: page.selectedLevel))
                .font(themeManager.currentTheme.kitDetailFont)
                .padding(.horizontal, KitSpace.s)
                .frame(height: KitSpace.target)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(!hasRow)
    }

    private var add: some View {
        Menu {
            ForEach([SdkFileRowTable, SdkFileRowLine], id: \.self) { kindId in
                Button {
                    let id = page.selectedRowId
                    desk.act { $0.addRow(id, kindId: kindId, level: 0) }
                } label: {
                    Text(verbatim: FileDocumentWords.row(kindId))
                }
            }
        } label: {
            Image(systemName: "plus")
                .frame(width: KitSpace.target, height: KitSpace.target)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!hasRow)
        .accessibilityLabel(Text(verbatim: sidecarText("file_doc_add")))
    }

    @ViewBuilder
    private func style(
        _ kindId: String, _ systemImage: String, key: KeyEquivalent? = nil, modifiers: EventModifiers = .command
    ) -> some View {
        let isOn = page.styleIds.contains(kindId)
        let button = tool(FileDocumentWords.style(kindId), systemImage, isOn: isOn, isEnabled: hasRow) {
            desk.act { $0.styleSelection(kindId, on: !isOn) }
        }
        if let key {
            button.keyboardShortcut(key, modifiers: modifiers)
        } else {
            button
        }
    }

    private func tool(
        _ label: String, _ systemImage: String, isOn: Bool = false, isEnabled: Bool, run: @escaping () -> Void
    ) -> some View {
        FileToolButton(label: label, systemImage: systemImage, isOn: isOn, isEnabled: isEnabled, run: run)
    }

    private func indent(_ isDeeper: Bool) {
        let id = page.selectedRowId
        desk.act { $0.indentRow(id, deeper: isDeeper) }
    }

    /// The address of the link that the person is in, which "" takes off.
    private var linkSheet: some View {
        let isLink = !page.selectedLink.isEmpty
        return KitSheet(heading: FileDocumentWords.style(SdkFileMarkLink)) {
            KitSection {
                ExactTextField(label: sidecarText("file_doc_link_address"), text: $address)
                if isLink {
                    KitButton(
                        action: KitAction(label: sidecarText("burner_link_open")) {
                            isLinking = false
                            onOpenLink(page.selectedLink)
                        },
                        weight: .text
                    )
                    KitButton(
                        action: KitAction(label: String(localized: "Remove"), isDanger: true) { link("") }, weight: .text
                    )
                }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel")) { isLinking = false },
                primary: KitAction(label: String(localized: "Done"), isEnabled: !address.isEmpty) { link(address) }
            )
        }
    }

    private func link(_ address: String) {
        isLinking = false
        desk.act { $0.linkSelection(address) }
    }
}

/// One tool, filled while it is on.
struct FileToolButton: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let label: String
    let systemImage: String
    var isOn = false
    var isEnabled = true
    let run: () -> Void

    var body: some View {
        Button(action: run) {
            Image(systemName: systemImage)
                .foregroundColor(
                    isEnabled ? themeManager.currentTheme.textColor : themeManager.currentTheme.textMutedColor
                )
                .frame(width: KitSpace.target, height: KitSpace.target)
                .background(isOn ? KitColor.selected : .clear, in: RoundedRectangle(cornerRadius: KitRadius.small))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(Text(verbatim: label))
    }
}
