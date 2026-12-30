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

    static let space = "file page"

    @StateObject private var selecting: FilePageSelecting
    @State private var link: BurnerLink?
    @State private var focusRevision: Int64 = 0
    @State private var foundRevision: Int64 = 0

    init(desk: FileDocumentDesk, page: FileDocument.Page, found: FileDocument.Found?, isEditable: Bool) {
        self.desk = desk
        self.page = page
        self.found = found
        self.isEditable = isEditable
        // a file that was just opened sends nobody anywhere
        _selecting = StateObject(
            wrappedValue: FilePageSelecting(desk: desk, arrivedRevision: page.focusRevision)
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            if isEditable { tools }
            #endif
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: KitSpace.s) {
                        ForEach(0..<page.rowCount, id: \.self) { index in
                            FilePageRowView(
                                desk: desk, selecting: selecting, row: desk.rows[index], focus: focus(index),
                                found: found(index), selected: selected(index), isEditable: isEditable,
                                onOpenLink: open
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
                .kitOnChange(of: page.focusRevision) { _ in go(scroll) }
                .kitOnChange(of: found?.revision ?? 0) { _ in go(scroll) }
                .kitOnChange(of: selecting.sight) { if let sight = $0 { scroll.scrollTo(sight.index) } }
                .background(FilePageRoom(ground: selecting.ground))
                .overlay(FilePageOver(selecting: selecting, marks: selecting.marks, isEditable: isEditable))
                .coordinateSpace(name: Self.space)
                .kitOnChange(of: desk.rows) { selecting.take($0) }
            }
            #if os(iOS)
            if isEditable, page.selectedRowId != 0 { tools }
            #endif
        }
        .burnerSheet(link, onClose: { link = nil }) { BurnerLinkSheet(link: $0) }
    }

    /// They are for one row, or a part of it.
    private var tools: some View {
        let isResting = selecting.range.map { !$0.isOneRow || $0.isEmpty || $0.head.isWhole } ?? false
        return FilePageTools(desk: desk, page: page, isResting: isResting, onOpenLink: open)
    }

    /// What is selected of a row, from 0 to 1 for one that goes whole.
    private func selected(_ index: Int) -> NSRange? {
        guard let range = selecting.range, let row = desk.rows[index] else { return nil }
        return range.within(index, last: row.lastPlace)
    }

    private func open(_ address: String) {
        link = BurnerLink(url: address, host: URL(string: address)?.host ?? "")
    }

    private func focus(_ index: Int) -> FileRowFocus? {
        guard selecting.arrivedRevision < page.focusRevision, desk.rows[index]?.id == page.focusRowId else { return nil }
        return FileRowFocus(at: page.focusAt, revision: page.focusRevision)
    }

    private func found(_ index: Int) -> FileDocument.Found? {
        desk.rows[index]?.id == found?.rowId ? found : nil
    }

    /// Goes to where the person writes on, and to a match, once each.
    private func go(_ scroll: ScrollViewProxy) {
        if focusRevision < page.focusRevision {
            focusRevision = page.focusRevision
            scroll.scrollTo(page.focusRow)
            // nobody writes in a table or a picture
            if desk.rows[page.focusRow]?.isText == false { selecting.unchoose() }
        }
        if let found, foundRevision < found.revision {
            foundRevision = found.revision
            scroll.scrollTo(found.rowIndex, anchor: .center)
        }
    }
}

/// One row, by its kind.
private struct FilePageRowView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @ScaledMetric(relativeTo: .body) private var step: CGFloat = 24

    @ObservedObject var desk: FileDocumentDesk
    let selecting: FilePageSelecting
    /// nil until it was read
    let row: FilePageRow?
    let focus: FileRowFocus?
    let found: FileDocument.Found?
    let selected: NSRange?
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                if row.isWhole, selected != nil {
                    RoundedRectangle(cornerRadius: KitRadius.small)
                        .fill(FilePageTint.color)
                        .allowsHitTesting(false)
                }
            }
            .background(FilePageRowPlace(ground: selecting.ground, rowId: row.id))
            #if os(macOS)
            .simultaneousGesture(drag, including: row.isText || row.selectsInside ? .subviews : .all)
            #endif
        } else {
            Color.clear.frame(height: KitSpace.xl)
        }
    }

    #if os(macOS)
    /// The mouse over a picture or a line, which have no letters to begin in.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(FilePageView.space))
            .onChanged { drag in
                if selecting.range == nil, let spot = selecting.spot(at: drag.startLocation) { selecting.hold(spot) }
                selecting.drag(to: drag.location)
            }
            .onEnded { _ in selecting.settle() }
    }
    #endif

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
            let checked = Binding(
                get: { row.isChecked },
                set: { isOn in desk.act { $0.checkRow(row.id, on: isOn) } }
            )
            Button {
                checked.wrappedValue.toggle()
            } label: {
                KitBoxMark(isOn: row.isChecked)
                    .frame(width: step, height: step)
                    .contentShape(Rectangle())
            }
            .buttonStyle(KitControlButtonStyle())
            .disabled(!isEditable || !row.canEdit)
            // a screen reader hears a box to tick, named by its line
            .accessibilityRepresentation {
                Toggle(isOn: checked) {
                    Text(verbatim: row.text)
                }
                .disabled(!isEditable || !row.canEdit)
            }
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
                .modifier(FilePageTap(isOn: isEditable && row.canEdit, row: row, selecting: selecting))
        case SdkFileRowPicture:
            picture(row)
        case SdkFileRowKept:
            KitNote(text: FileDocumentWords.kept(row.keptId))
        case SdkFileRowTable:
            FilePageTable(
                desk: desk, selecting: selecting, row: row, found: found, isEditable: isEditable,
                onOpenLink: onOpenLink
            )
        default:
            field(row)
        }
    }

    private func ink(_ row: FilePageRow) -> FileRowInk {
        let isHeading = row.kindId == SdkFileRowHeading
        return FileRowInk(
            text: row.text, revision: row.revision, marks: row.marks, scale: isHeading ? FileRowInk.scale(level: row.level) : 1,
            isCode: row.kindId == SdkFileRowCode || row.kindId == SdkFileRowSource,
            isQuiet: row.kindId == SdkFileRowSource || row.isChecked, isStruck: row.isChecked, alignId: row.alignId,
            level: isHeading ? max(row.level, 1) : 0, match: found?.range, selected: row.isWhole ? nil : selected,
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
                desk.look { $0.selectRow(id, row: -1, column: -1, start: range.location, end: NSMaxRange(range)) }
            },
            join: { selecting.join(id) },
            indent: { isDeeper in desk.act { $0.indentRow(id, deeper: isDeeper) } },
            openLink: onOpenLink,
            began: { selecting.began(id) },
            ended: { selecting.ended(id) },
            waiting: { selecting.arrive(desk.document?.page?.focusRevision ?? 0) },
            page: FilePageRowLink(selecting: selecting, rowId: id, isWhole: row.isWhole)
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
            .modifier(FilePageTap(isOn: isEditable && row.canEdit, row: row, selecting: selecting))
        }
    }
}

/// A tap selects a row that has no letters, for the bar over it.
private struct FilePageTap: ViewModifier {
    let isOn: Bool
    let row: FilePageRow
    let selecting: FilePageSelecting

    @ViewBuilder
    func body(content: Content) -> some View {
        if isOn {
            content
                .contentShape(Rectangle())
                .onTapGesture { selecting.chooseRow(row.id) }
                .accessibilityAction(named: Text(verbatim: sidecarText("file_doc_delete"))) {
                    selecting.chooseRow(row.id)
                    selecting.replace("")
                }
        } else {
            content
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
    let selecting: FilePageSelecting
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
                text: cell.text, revision: row.revision, marks: cell.marks, isBold: cell.row == 0, match: isFound ? found?.range : nil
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
                    desk.look {
                        $0.selectRow(
                            id, row: cell.row, column: cell.column, start: range.location, end: NSMaxRange(range)
                        )
                    }
                },
                openLink: onOpenLink,
                began: { selecting.began(id) },
                ended: { selecting.ended(id) }
            )
        )
        .padding(KitSpace.s)
        .frame(width: columnWidth * CGFloat(cell.columnCount), alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .border(themeManager.currentTheme.borderBaseColor, width: KitSpace.hairline / 2)
    }

    private func menu(_ place: FileGridPlace) -> [KitAction] {
        let id = self.row.id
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
