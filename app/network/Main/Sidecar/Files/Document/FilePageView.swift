//
//  FilePageView.swift
//  URnetwork
//
//  Markdown and documents as a page (DESIGN-UI T44): one row under the other,
//  each a text of its own, and one line of tools that act on where the person
//  is. Only the rows in sight are there.
//

import SwiftUI
import URnetworkSdk

struct FilePageView: View {
    @ObservedObject var desk: FileDocumentDesk
    let page: FileDocument.Page
    let found: FileDocument.Found?
    let isEditable: Bool

    @State private var link: BurnerLink?
    @State private var focusRevision: Int64 = 0
    @State private var foundRevision: Int64 = 0

    var body: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            if isEditable { FilePageTools(desk: desk, page: page, onOpenLink: open) }
            #endif
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: KitSpace.s) {
                        ForEach(0..<page.rowCount, id: \.self) { index in
                            FilePageRowView(
                                desk: desk, row: desk.rows[index], focus: focus(index), found: found(index),
                                isEditable: isEditable, onOpenLink: open
                            )
                            .id(index)
                            .onAppear { desk.see(index, true) }
                            .onDisappear { desk.see(index, false) }
                        }
                    }
                    .padding(.vertical, KitSpace.s)
                    .frame(maxWidth: 760, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .kitOnChange(of: desk.rows) { rows in
                    go(scroll, in: rows)
                }
            }
            #if os(iOS)
            if isEditable, page.selectedRowId != 0 { FilePageTools(desk: desk, page: page, onOpenLink: open) }
            #endif
        }
        .burnerSheet(link, onClose: { link = nil }) { BurnerLinkSheet(link: $0) }
    }

    private func open(_ address: String) {
        link = BurnerLink(url: address, host: URL(string: address)?.host ?? "")
    }

    private func focus(_ index: Int) -> FileRowFocus? {
        guard 0 < page.focusRevision, desk.rows[index]?.id == page.focusRowId else { return nil }
        return FileRowFocus(at: page.focusAt, revision: page.focusRevision)
    }

    private func found(_ index: Int) -> FileDocument.Found? {
        desk.rows[index]?.id == found?.rowId ? found : nil
    }

    /// Goes to where the person writes on, and to a match, once each.
    private func go(_ scroll: ScrollViewProxy, in rows: [Int: FilePageRow]) {
        if focusRevision < page.focusRevision, let index = rows.first(where: { $0.value.id == page.focusRowId })?.key {
            focusRevision = page.focusRevision
            scroll.scrollTo(index)
        }
        if let found, foundRevision < found.revision,
           let index = rows.first(where: { $0.value.id == found.rowId })?.key {
            foundRevision = found.revision
            scroll.scrollTo(index, anchor: .center)
        }
    }
}

/// One row, by its kind.
private struct FilePageRowView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @ScaledMetric(relativeTo: .body) private var step: CGFloat = 24

    @ObservedObject var desk: FileDocumentDesk
    /// nil until it was read
    let row: FilePageRow?
    let focus: FileRowFocus?
    let found: FileDocument.Found?
    let isEditable: Bool
    let onOpenLink: (String) -> Void

    private var theme: Theme { themeManager.currentTheme }

    var body: some View {
        if let row {
            HStack(alignment: .top, spacing: KitSpace.s) {
                ForEach(0..<row.quote, id: \.self) { _ in
                    Rectangle()
                        .fill(theme.borderEmphasisColor)
                        .frame(width: 3)
                        .accessibilityHidden(true)
                }
                mark(row)
                content(row)
            }
            .padding(.leading, step * CGFloat(row.indent))
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Color.clear.frame(height: KitSpace.xl)
        }
    }

    /// What stands before a list's text.
    @ViewBuilder
    private func mark(_ row: FilePageRow) -> some View {
        switch row.kindId {
        case SdkFileRowBullet:
            Text(verbatim: "•")
                .font(theme.kitBodyFont)
                .foregroundColor(theme.textMutedColor)
                .frame(width: step - KitSpace.s)
                .accessibilityHidden(true)
        case SdkFileRowNumber:
            Text(verbatim: row.label)
                .font(theme.kitBodyFont)
                .foregroundColor(theme.textMutedColor)
                .frame(minWidth: step - KitSpace.s, alignment: .trailing)
        case SdkFileRowCheck:
            Button {
                desk.act { $0.checkRow(row.id, on: !row.isChecked) }
            } label: {
                Image(systemName: row.isChecked ? "checkmark.square.fill" : "square")
                    .foregroundColor(row.isChecked ? KitColor.good : theme.textMutedColor)
                    .frame(width: step, height: step)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isEditable || !row.canEdit)
            .accessibilityLabel(Text(verbatim: row.text))
            // iOS 16 has no trait for a box to tick
            .accessibilityAddTraits(row.isChecked ? .isSelected : [])
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func content(_ row: FilePageRow) -> some View {
        switch row.kindId {
        case SdkFileRowCode, SdkFileRowSource:
            code(row)
        case SdkFileRowLine:
            KitHairline()
                .padding(.vertical, KitSpace.m)
                .accessibilityLabel(Text(verbatim: FileDocumentWords.row(row.kindId)))
        case SdkFileRowPicture:
            picture(row)
        case SdkFileRowKept:
            KitNote(text: FileDocumentWords.kept(row.keptId))
        case SdkFileRowTable:
            FilePageTable(desk: desk, row: row, found: found, isEditable: isEditable, onOpenLink: onOpenLink)
        default:
            field(row)
        }
    }

    private func ink(_ row: FilePageRow) -> FileRowInk {
        let isHeading = row.kindId == SdkFileRowHeading
        return FileRowInk(
            text: row.text, marks: row.marks, scale: isHeading ? FileRowInk.scale(level: row.level) : 1,
            isCode: row.kindId == SdkFileRowCode || row.kindId == SdkFileRowSource,
            isQuiet: row.kindId == SdkFileRowSource || row.isChecked, isStruck: row.isChecked, alignId: row.alignId,
            level: isHeading ? max(row.level, 1) : 0, match: found?.range,
            pictureKeys: row.marks.map(\.target).filter { desk.pictures[$0] != nil }
        )
    }

    private func field(_ row: FilePageRow) -> some View {
        FileRowField(
            ink: ink(row), isEditable: isEditable && row.canEdit,
            label: row.kindId == SdkFileRowHeading ? FileDocumentWords.row(row.kindId, level: row.level) : "",
            focus: focus, pictures: desk.pictures, acts: acts(row)
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            for mark in row.marks where mark.kindId == SdkFileMarkPicture { desk.loadPicture(mark.target) }
        }
    }

    private func acts(_ row: FilePageRow) -> FileRowActs {
        let id = row.id
        return FileRowActs(
            edit: { edit in desk.act { $0.editRow(id, start: edit.start, end: edit.end, text: edit.text) } },
            select: { range in
                desk.act { $0.selectRow(id, row: -1, column: -1, start: range.location, end: NSMaxRange(range)) }
            },
            join: { desk.act { $0.joinRow(id) } },
            indent: { isDeeper in desk.act { $0.indentRow(id, deeper: isDeeper) } },
            openLink: onOpenLink
        )
    }

    private func code(_ row: FilePageRow) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            field(row)
                .padding(KitSpace.m)
        }
        .overlay(alignment: .topTrailing) {
            if !row.language.isEmpty {
                Text(verbatim: row.language)
                    .font(theme.kitCaptionFont)
                    .foregroundColor(theme.textFaintColor)
                    .padding(KitSpace.xs)
            }
        }
        .background(
            row.kindId == SdkFileRowCode ? theme.tintedBackgroundBase : .clear,
            in: RoundedRectangle(cornerRadius: KitRadius.small)
        )
        // code reads left to right in every language
        .environment(\.layoutDirection, .leftToRight)
    }

    /// A picture of the file, or the words and the address of one that isn't in
    /// it, which nothing loads.
    @ViewBuilder
    private func picture(_ row: FilePageRow) -> some View {
        let words = row.words.isEmpty ? FileDocumentWords.row(row.kindId) : row.words
        if row.pictureKey.isEmpty {
            KitRow(
                title: words, supporting: sidecarAddress(row.target), end: row.target.isEmpty ? .none : .go(),
                action: row.target.isEmpty ? nil : { onOpenLink(row.target) }
            ) { KitRowIcon(systemImage: "photo") }
        } else {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                if let image = desk.pictures[row.pictureKey].flatMap(FilePlatformImage.init(data:)) {
                    Image(filePlatform: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 0 < row.width ? CGFloat(row.width) : image.size.width, alignment: .leading)
                        .accessibilityLabel(Text(verbatim: words))
                } else {
                    KitSkeleton(count: 1)
                }
                if !row.words.isEmpty { KitNote(text: row.words) }
            }
            .onAppear { desk.loadPicture(row.pictureKey) }
        }
    }
}

extension Image {
    init(filePlatform image: FilePlatformImage) {
        #if os(iOS)
        self.init(uiImage: image)
        #elseif os(macOS)
        self.init(nsImage: image)
        #endif
    }
}

// MARK: a table in a page

private struct FilePageTable: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @ScaledMetric(relativeTo: .body) private var columnWidth: CGFloat = 144

    @ObservedObject var desk: FileDocumentDesk
    let row: FilePageRow
    let found: FileDocument.Found?
    let isEditable: Bool
    let onOpenLink: (String) -> Void

    /// the cell that the person is in, for the menu
    @State private var chosen: FileGridPlace?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<row.rowCount, id: \.self) { index in
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(cells(index), id: \.column) { cell in
                                self.cell(cell)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: KitRadius.small)
                        .strokeBorder(themeManager.currentTheme.borderBaseColor, lineWidth: KitSpace.hairline)
                )
            }
            if isEditable, row.canEdit, let chosen {
                KitMenuButton(actions: menu(chosen), label: FileDocumentWords.row(row.kindId))
            }
        }
    }

    private func cells(_ index: Int) -> [FilePageRow.Cell] {
        row.cells.filter { $0.row == index && 0 < $0.columnCount }
    }

    private func cell(_ cell: FilePageRow.Cell) -> some View {
        let id = row.id
        let isFound = found?.row == cell.row && found?.column == cell.column
        return FileRowField(
            ink: FileRowInk(
                text: cell.text, marks: cell.marks, isBold: cell.row == 0, match: isFound ? found?.range : nil
            ),
            isEditable: isEditable && cell.canEdit,
            acts: FileRowActs(
                edit: { edit in
                    desk.act {
                        $0.editTableCell(
                            id, row: cell.row, column: cell.column, start: edit.start, end: edit.end, text: edit.text
                        )
                    }
                },
                select: { range in
                    chosen = FileGridPlace(row: cell.row, column: cell.column)
                    desk.act {
                        $0.selectRow(
                            id, row: cell.row, column: cell.column, start: range.location, end: NSMaxRange(range)
                        )
                    }
                },
                openLink: onOpenLink
            )
        )
        .padding(KitSpace.s)
        .frame(width: columnWidth * CGFloat(cell.columnCount), alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .border(themeManager.currentTheme.borderBaseColor, width: KitSpace.hairline / 2)
    }

    private func menu(_ place: FileGridPlace) -> [KitAction] {
        let id = row.id
        func row(_ label: String, _ at: Int, _ isAdded: Bool) -> KitAction {
            KitAction(label: label, isDanger: !isAdded) { desk.act { $0.changeTableRow(id, row: at, add: isAdded) } }
        }
        func column(_ label: String, _ at: Int, _ isAdded: Bool) -> KitAction {
            KitAction(label: label, isDanger: !isAdded) {
                desk.act { $0.changeTableColumn(id, column: at, add: isAdded) }
            }
        }
        return [
            row(sidecarText("file_doc_row_above"), place.row, true),
            row(sidecarText("file_doc_row_below"), place.row + 1, true),
            row(sidecarText("file_doc_row_remove"), place.row, false),
            column(sidecarText("file_doc_column_before"), place.column, true),
            column(sidecarText("file_doc_column_after"), place.column + 1, true),
            column(sidecarText("file_doc_column_remove"), place.column, false),
        ]
    }
}
