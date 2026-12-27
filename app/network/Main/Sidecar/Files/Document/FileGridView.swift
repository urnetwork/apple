//
//  FileGridView.swift
//  URnetwork
//
//  A table or a workbook's sheet (DESIGN-UI T45): the cell line, the grid with
//  the names, the numbers and the frozen rows in sight, and the sheets. It can
//  have a million rows, so the cells are painted, and only those in sight. The
//  sdk reads what was typed, works out and formats: here is no number.
//

import SwiftUI
import URnetworkSdk

struct FileGridView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    #if os(iOS)
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 44
    #else
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 28
    #endif
    @ScaledMetric(relativeTo: .subheadline) private var letter: CGFloat = 8

    @ObservedObject var desk: FileDocumentDesk
    let grid: FileDocument.Grid
    let found: FileDocument.Found?
    let isEditable: Bool

    @State private var offset = CGPoint.zero
    /// where the selection ends, nil while it is the chosen cell alone
    @State private var selectedTo: FileGridPlace?
    /// the last one that the person went to, before the sdk says so
    @State private var going: FileGridPlace?
    @State private var fieldFocus = 0
    @State private var keysFocus = 0
    @State private var isInCell = false
    @State private var rowWindow = FileWindow(around: 40)
    @State private var columnWindow = FileWindow(around: 12)

    private var theme: Theme { themeManager.currentTheme }
    private var chosen: FileGridPlace { going ?? FileGridPlace(row: grid.row, column: grid.column) }
    /// What stands in the chosen cell. Until the sdk is there too, it is not the
    /// last cell's: the person may type on at once.
    private var stands: String {
        desk.draft ?? (desk.isMoving ? "" : grid.input)
    }
    private var selection: FileGridSelection { FileGridSelection(from: chosen, to: selectedTo ?? chosen) }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            cellLine
            GeometryReader { frame in
                let layout = FileGridLayout(grid, rowHeight: rowHeight, letter: letter, size: frame.size)
                sheet(layout, size: frame.size)
            }
            .clipped()
            // names and numbers stand where every spreadsheet has them
            .environment(\.layoutDirection, .leftToRight)
            if !grid.sheets.isEmpty {
                FileSheetChips(desk: desk, grid: grid, isEditable: isEditable)
            }
        }
        .kitOnChange(of: desk.isMoving) { if !$0 { going = nil } }
        .kitOnChange(of: grid.sheetId) { _ in
            going = nil
            selectedTo = nil
            rowWindow = FileWindow(around: 40)
            columnWindow = FileWindow(around: 12)
        }
        .onDisappear { desk.putDraft() }
    }

    // MARK: the cell line

    private var cellLine: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
                Text(verbatim: grid.cell)
                    .font(theme.kitDetailFont)
                    .foregroundColor(theme.textMutedColor)
                    .frame(width: 56, alignment: .leading)
                    .accessibilityHidden(true)
                if isInCell {
                    // the field is in the cell itself
                    Text(verbatim: stands)
                        .font(theme.kitCodeFont)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    field
                }
                if isEditable { KitMenuButton(actions: cellMenu, label: sidecarText("file_doc_cell", grid.cell)) }
            }
            if !grid.result.isEmpty {
                Text(verbatim: "= \(grid.result)")
                    .font(theme.kitDetailFont)
                    .foregroundColor(theme.textMutedColor)
                    .lineLimit(1)
                    .padding(.leading, 56 + KitSpace.s)
            }
        }
    }

    private var field: some View {
        FileCellField(
            text: stands, label: sidecarText("file_doc_cell", grid.cell),
            isEditable: isEditable, focus: fieldFocus,
            acts: FileCellActs(
                change: { desk.type($0) },
                put: move,
                drop: {
                    desk.dropDraft()
                    leaveField()
                },
                leave: {
                    desk.putDraft()
                    isInCell = false
                }
            )
        )
        // it belongs to one cell, and what is typed for one never goes into another
        .id(grid.sheetId)
    }

    private var cellMenu: [KitAction] {
        [
            KitAction(label: String(localized: "Copy"), run: { copy() }),
            KitAction(label: String(localized: "Paste"), run: paste),
            KitAction(label: sidecarText("file_doc_clear"), isDanger: true, run: clear),
        ]
    }

    // MARK: the grid

    private func sheet(_ layout: FileGridLayout, size: CGSize) -> some View {
        ScrollViewReader { scroll in
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .frame(width: max(layout.size.width, size.width), height: max(layout.size.height, size.height))
                    target(chosen, layout, id: Self.targetId)
                    if let foundPlace { target(foundPlace, layout, id: Self.foundId) }
                }
                .background(
                    GeometryReader { inner in
                        Color.clear.preference(key: FileGridOffset.self, value: inner.frame(in: .named(Self.space)).origin)
                    }
                )
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture(coordinateSpace: .named(Self.space)).onEnded { tap in
                    if let place = layout.place(at: tap.location, offset: offset) { choose(place) }
                })
            }
            .coordinateSpace(name: Self.space)
            .onPreferenceChange(FileGridOffset.self) { origin in
                offset = CGPoint(x: max(-origin.x, 0), y: max(-origin.y, 0))
                see(layout, size: size)
            }
            .overlay { painting(layout, size: size).allowsHitTesting(false) }
            .overlay(alignment: .topLeading) { heads(layout, size: size) }
            .overlay(alignment: .topLeading) { inCell(layout) }
            #if os(macOS)
            .background(FileGridKeys(focus: keysFocus) { key in press(key, layout) })
            #endif
            .onAppear { see(layout, size: size) }
            .kitOnChange(of: layout) { see($0, size: size) }
            .kitOnChange(of: chosen) { _ in scroll.scrollTo(Self.targetId) }
            .kitOnChange(of: found?.revision ?? 0) { _ in
                guard foundPlace != nil else { return }
                // the cell that is found is the chosen one, alone
                going = nil
                selectedTo = nil
                scroll.scrollTo(Self.foundId)
            }
        }
    }

    private static let space = "file grid"
    private static let targetId = "chosen"
    private static let foundId = "found"

    /// The cell that Find stands at.
    private var foundPlace: FileGridPlace? {
        guard let found, 0 <= found.row, 0 <= found.column else { return nil }
        return FileGridPlace(row: found.row, column: found.column)
    }

    /// Where a cell is, with the room that the frozen parts take, for the scroll
    /// view to go to.
    private func target(_ place: FileGridPlace, _ layout: FileGridLayout, id: String) -> some View {
        let box = layout.box(row: place.row, column: place.column, offset: .zero)
        let room = layout.corner
        let left = max(box.minX - room.x, 0)
        let top = max(box.minY - room.y, 0)
        return Color.clear
            .frame(width: max(box.maxX - left, 1), height: max(box.maxY - top, 1))
            .id(id)
            .padding(.leading, left)
            .padding(.top, top)
            .accessibilityHidden(true)
    }

    private func see(_ layout: FileGridLayout, size: CGSize) {
        let seen = layout.seen(offset: offset, size: size)
        let rows = rowWindow.next(seen: seen.rows, count: grid.rowCount)
        let columns = columnWindow.next(seen: seen.columns, count: grid.columnCount)
        if rows != nil || columns != nil {
            desk.seeGrid(rows: rowWindow.held, columns: columnWindow.held)
        }
    }

    private func painting(_ layout: FileGridLayout, size: CGSize) -> some View {
        let seen = layout.seen(offset: offset, size: size)
        let frozenRows = 0..<layout.frozenRowCount
        let frozenColumns = 0..<layout.frozenColumnCount
        return Canvas { context, _ in
            let corner = layout.corner
            let head = CGPoint(x: layout.headWidth, y: layout.rowHeight)
            // what scrolls goes under what is frozen
            paint(context, layout, seen.rows, seen.columns, in: CGRect(
                x: corner.x, y: corner.y, width: size.width - corner.x, height: size.height - corner.y
            ))
            paint(context, layout, frozenRows, seen.columns, in: CGRect(
                x: corner.x, y: head.y, width: size.width - corner.x, height: corner.y - head.y
            ))
            paint(context, layout, seen.rows, frozenColumns, in: CGRect(
                x: head.x, y: corner.y, width: corner.x - head.x, height: size.height - corner.y
            ))
            paint(context, layout, frozenRows, frozenColumns, in: CGRect(
                x: head.x, y: head.y, width: corner.x - head.x, height: corner.y - head.y
            ))
        }
        .accessibilityChildren {
            ForEach(Array(frozenRows) + Array(seen.rows), id: \.self) { row in
                ForEach(Array(frozenColumns) + Array(seen.columns), id: \.self) { column in
                    spoken(FileGridPlace(row: row, column: column))
                }
            }
        }
    }

    @ViewBuilder
    private func spoken(_ place: FileGridPlace) -> some View {
        if let cell = desk.cells[place], 0 < cell.rowCount {
            Button { choose(place) } label: { Text(verbatim: cell.text) }
                .accessibilityLabel(
                    Text(verbatim: "\(columnName(place.column))\(place.row + 1), \(cell.text)")
                )
                .accessibilityAddTraits(place == chosen ? .isSelected : [])
        }
    }

    private func columnName(_ column: Int) -> String {
        grid.columns.indices.contains(column) ? grid.columns[column].name : ""
    }

    private func paint(
        _ context: GraphicsContext, _ layout: FileGridLayout, _ rows: Range<Int>, _ columns: Range<Int>, in part: CGRect
    ) {
        guard !rows.isEmpty, !columns.isEmpty, 0 < part.width, 0 < part.height else { return }
        var context = context
        context.clip(to: Path(part))
        var lines = Path()
        for row in rows {
            let box = layout.box(row: row, column: columns.lowerBound, offset: offset)
            lines.move(to: CGPoint(x: part.minX, y: box.maxY))
            lines.addLine(to: CGPoint(x: part.maxX, y: box.maxY))
        }
        for column in columns {
            let box = layout.box(row: rows.lowerBound, column: column, offset: offset)
            lines.move(to: CGPoint(x: box.maxX, y: part.minY))
            lines.addLine(to: CGPoint(x: box.maxX, y: part.maxY))
        }
        context.stroke(lines, with: .color(theme.borderBaseColor), lineWidth: KitSpace.hairline / 2)
        if let foundPlace, rows.contains(foundPlace.row), columns.contains(foundPlace.column) {
            let box = layout.box(row: foundPlace.row, column: foundPlace.column, offset: offset)
            context.fill(Path(box), with: .color(KitTone.caution.tint))
        }
        for row in rows {
            for column in columns {
                guard let cell = desk.cells[FileGridPlace(row: row, column: column)], 0 < cell.rowCount else { continue }
                paint(context, cell, in: layout.box(
                    row: row, column: column, rowCount: cell.rowCount, columnCount: cell.columnCount, offset: offset
                ))
            }
        }
        let selection = selection
        let box = layout.box(
            row: selection.row, column: selection.column, rowCount: selection.rowCount,
            columnCount: selection.columnCount, offset: offset
        )
        if selectedTo != nil { context.fill(Path(box), with: .color(ThemePalette.accentMarkColor.opacity(0.12))) }
        context.stroke(Path(box.insetBy(dx: 1, dy: 1)), with: .color(ThemePalette.accentMarkColor), lineWidth: 2)
    }

    private func paint(_ context: GraphicsContext, _ cell: FileGridCell, in box: CGRect) {
        var context = context
        context.clip(to: Path(box))
        if 1 < cell.rowCount || 1 < cell.columnCount {
            // the lines under one that stands over others
            context.fill(Path(box.insetBy(dx: 0.5, dy: 0.5)), with: .color(theme.backgroundColor))
        }
        var words = Text(verbatim: cell.text)
            .font(theme.kitDetailFont)
            .foregroundColor(
                cell.isError ? KitTone.danger.textColor : cell.isOld ? theme.textMutedColor : theme.textColor
            )
        if cell.isBold { words = words.bold() }
        if cell.isItalic { words = words.italic() }
        let inner = box.insetBy(dx: KitSpace.s, dy: 0)
        switch cell.alignId {
        case "right": context.draw(words, at: CGPoint(x: inner.maxX, y: box.midY), anchor: .trailing)
        case "center": context.draw(words, at: CGPoint(x: box.midX, y: box.midY), anchor: .center)
        default: context.draw(words, at: CGPoint(x: inner.minX, y: box.midY), anchor: .leading)
        }
        if cell.isOld {
            let dot = CGRect(x: box.maxX - 7, y: box.minY + 3, width: 4, height: 4)
            context.fill(Path(ellipseIn: dot), with: .color(KitColor.caution))
        }
    }

    // MARK: names and numbers

    private func heads(_ layout: FileGridLayout, size: CGSize) -> some View {
        let seen = layout.seen(offset: offset, size: size)
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(seen.columns, id: \.self) { columnHead($0, layout) }
            }
            .frame(width: size.width, height: layout.rowHeight, alignment: .topLeading)
            .mask(alignment: .topLeading) {
                Rectangle().padding(.leading, layout.corner.x)
            }
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(seen.rows, id: \.self) { rowHead($0, layout) }
            }
            .frame(width: layout.headWidth, height: size.height, alignment: .topLeading)
            .mask(alignment: .topLeading) {
                Rectangle().padding(.top, layout.corner.y)
            }
            ForEach(0..<layout.frozenColumnCount, id: \.self) { columnHead($0, layout) }
            ForEach(0..<layout.frozenRowCount, id: \.self) { rowHead($0, layout) }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }

    @ViewBuilder
    private func columnHead(_ column: Int, _ layout: FileGridLayout) -> some View {
        let box = layout.box(row: 0, column: column, offset: offset)
        if 0 < box.width {
            head(columnName(column), isOn: selection.column <= column && column < selection.column + selection.columnCount)
                .frame(width: box.width, height: layout.rowHeight)
                .contextMenu {
                    if isEditable, grid.canChangeColumns {
                        headMenu(
                            before: sidecarText("file_doc_column_before"), after: sidecarText("file_doc_column_after"),
                            remove: sidecarText("file_doc_column_remove")
                        ) { after, isAdded in
                            desk.act { $0.changeColumns(column + after, count: 1, add: isAdded) }
                        }
                    }
                }
                .offset(x: box.minX)
        }
    }

    private func rowHead(_ row: Int, _ layout: FileGridLayout) -> some View {
        head(String(row + 1), isOn: selection.row <= row && row < selection.row + selection.rowCount)
            .frame(width: layout.headWidth, height: layout.rowHeight)
            .contextMenu {
                if isEditable, grid.canChangeRows {
                    headMenu(
                        before: sidecarText("file_doc_row_above"), after: sidecarText("file_doc_row_below"),
                        remove: sidecarText("file_doc_row_remove")
                    ) { after, isAdded in
                        desk.act { $0.changeRows(row + after, count: 1, add: isAdded) }
                    }
                }
            }
            .offset(y: layout.box(row: row, column: 0, offset: offset).minY)
    }

    private func head(_ words: String, isOn: Bool) -> some View {
        Text(verbatim: words)
            .font(theme.kitCaptionFont)
            .foregroundColor(isOn ? theme.textColor : theme.textMutedColor)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isOn ? KitColor.selected : theme.tintedBackgroundBase)
            .border(theme.borderBaseColor, width: KitSpace.hairline / 2)
    }

    @ViewBuilder
    private func headMenu(
        before: String, after: String, remove: String, _ run: @escaping (_ after: Int, _ isAdded: Bool) -> Void
    ) -> some View {
        Button { change { run(0, true) } } label: { Text(verbatim: before) }
        Button { change { run(1, true) } } label: { Text(verbatim: after) }
        Button(role: .destructive) { change { run(0, false) } } label: { Text(verbatim: remove) }
    }

    /// What was typed goes into its cell before the cells move.
    private func change(_ run: () -> Void) {
        desk.putDraft()
        selectedTo = nil
        run()
    }

    // MARK: in the cell

    @ViewBuilder
    private func inCell(_ layout: FileGridLayout) -> some View {
        if isInCell {
            let box = layout.box(row: chosen.row, column: chosen.column, offset: offset)
            field
                .padding(.horizontal, KitSpace.s)
                .frame(minWidth: box.width, maxWidth: max(box.width, 240), minHeight: box.height, alignment: .leading)
                .fixedSize(horizontal: true, vertical: true)
                .background(theme.backgroundColor)
                .border(ThemePalette.accentMarkColor, width: 2)
                .offset(x: box.minX, y: box.minY)
        }
    }

    private func write(_ text: String? = nil) {
        guard isEditable else { return }
        if let text { desk.type(text) }
        #if os(macOS)
        isInCell = true
        #endif
        fieldFocus += 1
    }

    private func leaveField() {
        isInCell = false
        keysFocus += 1
    }

    // MARK: what the person does

    private func choose(_ place: FileGridPlace) {
        if place == chosen, selectedTo == nil, going != nil || keysFocus != 0 {
            // a second tap on the same cell writes in it
            write()
            return
        }
        go(to: place)
    }

    private func go(to place: FileGridPlace) {
        selectedTo = nil
        desk.move { $0.chooseCell(place.row, column: place.column) }
        going = place
        leaveField()
    }

    /// The sdk knows which cell is next.
    private func move(_ moveId: String) {
        selectedTo = nil
        going = nil
        desk.move { $0.moveCell(moveId) }
        leaveField()
        #if os(iOS)
        // the keyboard stays, for a column of numbers
        fieldFocus += 1
        #endif
    }

    /// `then` once the clipboard has it.
    private func copy(then: @escaping () -> Void = {}) {
        let selection = selection
        desk.putDraft()
        desk.ask({
            $0.copyCells(
                selection.row, column: selection.column, rows: selection.rowCount, columns: selection.columnCount
            )
        }) { if FileClipboard.put($0) { then() } }
    }

    private func paste() {
        guard isEditable, let text = FileClipboard.text, !text.isEmpty else { return }
        let selection = selection
        desk.dropDraft()
        desk.act { $0.pasteCells(selection.row, column: selection.column, text: text) }
    }

    private func clear() { clear(selection) }

    private func clear(_ selection: FileGridSelection) {
        guard isEditable else { return }
        desk.dropDraft()
        desk.act {
            $0.clearCells(
                selection.row, column: selection.column, rows: selection.rowCount, columns: selection.columnCount
            )
        }
    }

    #if os(macOS)
    private func press(_ key: FileGridKey, _ layout: FileGridLayout) {
        switch key {
        case .go(let moveId): move(moveId)
        case .select(let step): selectedTo = layout.next(step, from: selectedTo ?? chosen)
        case .write(let text): write(text)
        case .copy: copy()
        case .cut:
            let selection = selection
            copy { clear(selection) }
        case .paste: paste()
        case .clear: clear()
        }
    }
    #endif
}

private struct FileGridOffset: PreferenceKey {
    static let defaultValue = CGPoint.zero

    static func reduce(value: inout CGPoint, nextValue: () -> CGPoint) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

/// The clipboard, for cells and rows.
enum FileClipboard {
    static var text: String? {
        #if os(iOS)
        return UIPasteboard.general.string
        #elseif os(macOS)
        return NSPasteboard.general.string(forType: .string)
        #endif
    }

    /// Whether the clipboard has it now: only then is anything cut.
    static func put(_ text: String) -> Bool {
        #if os(iOS)
        let count = UIPasteboard.general.changeCount
        UIPasteboard.general.string = text
        return UIPasteboard.general.changeCount != count
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

// MARK: the sheets

private struct FileSheetChips: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let desk: FileDocumentDesk
    let grid: FileDocument.Grid
    let isEditable: Bool

    /// a sheet that is named: a new one, or one with another name
    private struct Naming {
        let sheet: FileDocument.Sheet?
    }

    @State private var naming: Naming?
    @State private var isNaming = false
    @State private var name = ""
    @State private var confirmation: KitConfirmation?

    private var canChange: Bool { isEditable && grid.canChangeSheets }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: KitSpace.xs) {
                ForEach(grid.sheets) { chip($0) }
                if canChange {
                    FileToolButton(label: sidecarText("file_doc_sheet_add"), systemImage: "plus") { ask(nil) }
                }
            }
        }
        .kitConfirmation($confirmation)
        .signedInSheet(isPresented: $isNaming) { sheet }
    }

    private func chip(_ sheet: FileDocument.Sheet) -> some View {
        let isOn = sheet.id == grid.sheetId
        return Button {
            desk.putDraft()
            desk.look { $0.chooseSheet(sheet.id) }
        } label: {
            Text(verbatim: sheet.name)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(
                    isOn ? themeManager.currentTheme.textColor : themeManager.currentTheme.textMutedColor
                )
                .lineLimit(1)
                .padding(.horizontal, KitSpace.m)
                .frame(minHeight: KitSpace.target)
                .background(isOn ? KitColor.selected : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .contextMenu {
            if canChange {
                Button { ask(sheet) } label: { Text(verbatim: sidecarText("file_doc_sheet_rename")) }
                Button(role: .destructive) { remove(sheet) } label: {
                    Text(verbatim: sidecarText("file_doc_sheet_remove"))
                }
            }
        }
    }

    private func ask(_ sheet: FileDocument.Sheet?) {
        naming = Naming(sheet: sheet)
        name = sheet?.name ?? ""
        isNaming = true
    }

    private func remove(_ sheet: FileDocument.Sheet) {
        confirmation = KitConfirmation(
            title: sidecarText("file_doc_sheet_remove_title", sheet.name),
            message: sidecarText("file_doc_sheet_remove_body"),
            action: KitAction(label: sidecarText("file_doc_sheet_remove"), isDanger: true) {
                desk.putDraft()
                desk.act { $0.removeSheet(sheet.id) }
            }
        )
    }

    private var sheet: some View {
        let sheet = naming?.sheet
        let label = sheet == nil ? sidecarText("file_doc_sheet_add") : sidecarText("file_doc_sheet_rename")
        return KitSheet(heading: label) {
            KitSection {
                ExactTextField(label: sidecarText("file_doc_sheet_name"), text: $name)
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel")) { isNaming = false },
                primary: KitAction(label: String(localized: "Done"), isEnabled: !name.isEmpty) {
                    let name = name
                    isNaming = false
                    desk.putDraft()
                    if let sheet {
                        desk.act { $0.renameSheet(sheet.id, name: name) }
                    } else {
                        desk.act { $0.addSheet(name) }
                    }
                }
            )
        }
    }
}

// MARK: the keys of a Mac

#if os(macOS)
import AppKit

enum FileGridKey: Equatable {
    /// an SdkFileMove*
    case go(String)
    case select(FileGridStep)
    /// types over the cell; nil goes on with what stands in it
    case write(String?)
    case copy, cut, paste, clear
}

/// Has the keyboard while nobody types in a cell.
private struct FileGridKeys: NSViewRepresentable {
    let focus: Int
    let press: (FileGridKey) -> Void

    func makeNSView(context: Context) -> FileGridKeysView { FileGridKeysView() }

    func updateNSView(_ view: FileGridKeysView, context: Context) {
        view.press = press
        view.take(focus)
    }
}

private final class FileGridKeysView: NSView {
    var press: ((FileGridKey) -> Void)?
    private var focusCount = 0

    override var acceptsFirstResponder: Bool { true }

    func take(_ focus: Int) {
        guard focusCount < focus else { return }
        focusCount = focus
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
        }
    }

    override func keyDown(with event: NSEvent) { interpretKeyEvents([event]) }

    override func insertText(_ text: Any) {
        guard let text = text as? String, !text.isEmpty else { return }
        press?(.write(text))
    }

    override func moveUp(_ sender: Any?) { press?(.go(SdkFileMoveUp)) }
    override func moveDown(_ sender: Any?) { press?(.go(SdkFileMoveDown)) }
    override func moveLeft(_ sender: Any?) { press?(.go(SdkFileMoveLeft)) }
    override func moveRight(_ sender: Any?) { press?(.go(SdkFileMoveRight)) }
    override func insertTab(_ sender: Any?) { press?(.go(SdkFileMoveNext)) }
    override func insertBacktab(_ sender: Any?) { press?(.go(SdkFileMoveBack)) }
    override func insertNewline(_ sender: Any?) { press?(.write(nil)) }
    override func moveUpAndModifySelection(_ sender: Any?) { press?(.select(.up)) }
    override func moveDownAndModifySelection(_ sender: Any?) { press?(.select(.down)) }
    override func moveLeftAndModifySelection(_ sender: Any?) { press?(.select(.left)) }
    override func moveRightAndModifySelection(_ sender: Any?) { press?(.select(.right)) }
    override func deleteBackward(_ sender: Any?) { press?(.clear) }
    override func deleteForward(_ sender: Any?) { press?(.clear) }
    @objc func copy(_ sender: Any?) { press?(.copy) }
    @objc func cut(_ sender: Any?) { press?(.cut) }
    @objc func paste(_ sender: Any?) { press?(.paste) }
}
#endif
