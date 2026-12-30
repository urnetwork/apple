//
//  FilePdfView.swift
//  URnetwork
//
//  A PDF file (DESIGN-UI T46): its pages, its form as an ordinary one, notes, and
//  a drawn name. The drawing is a picture of a name and no certificate, which the
//  sheet says.
//

import SwiftUI
import URnetworkSdk

struct FilePdfView: View {
    @EnvironmentObject private var themeManager: ThemeManager

    @ObservedObject var desk: FileDocumentDesk
    let pdf: FileDocument.Pdf
    let found: FileDocument.Found?
    let isEditable: Bool

    @StateObject private var pages = FilePdfPages()
    @State private var content: Data?
    @State private var contentRevision: Int64 = 0
    @State private var hasFailed = false
    @State private var isFilling = false
    @State private var isNoting = false
    @State private var notePlace: FilePdfPages.Place?
    @State private var note = ""
    @State private var isDrawing = false
    /// the drawing that stands over the pages, until it is put on one
    @State private var drawing: FileDrawing?
    /// "" until the person chose: the first that there is
    @State private var chosenColor = ""
    @State private var paintedWords: FileDocument.PdfWords?

    var body: some View {
        HStack(alignment: .top, spacing: KitSpace.l) {
            VStack(spacing: KitSpace.s) {
                shown
                if isNoting { KitNote(text: sidecarText("file_doc_note_place")) }
                if isEditable { tools }
            }
            #if os(macOS)
            if hasForm {
                KitColumn { FilePdfForm(desk: desk, pdf: pdf, isEditable: isEditable, onShow: pages.go(to:)) }
                    .frame(width: 280)
            }
            #endif
        }
        .onAppear {
            load()
            paint()
        }
        .onDisappear { desk.putDraft() }
        .kitOnChange(of: pdf.fileRevision) { _ in load() }
        .kitOnChange(of: pdf.words) { _ in paint() }
        .kitOnChange(of: found?.revision ?? 0) { _ in
            if let found, 0 <= found.page { pages.go(to: found.page) }
        }
        #if os(iOS)
        .signedInSheet(isPresented: $isFilling, onDismiss: { desk.putDraft() }) {
            KitSheet(heading: sidecarText("file_doc_fill", pdf.fields.count)) {
                FilePdfForm(desk: desk, pdf: pdf, isEditable: isEditable) { field in
                    isFilling = false
                    pages.go(to: field)
                }
            } foot: {
                KitButton(
                    action: KitAction(label: String(localized: "Done")) { isFilling = false }, weight: .primary,
                    isFullWidth: true
                )
            }
        }
        #endif
        .signedInSheet(isPresented: Binding(get: { notePlace != nil }, set: { if !$0 { notePlace = nil } })) { noteSheet }
        .signedInSheet(isPresented: $isDrawing) {
            FileDrawingSheet(colors: pdf.colors, color: color, onColor: { chosenColor = $0 }) { drawn in
                isDrawing = false
                if let drawn { drawing = drawn }
            }
        }
    }

    private var color: String { chosenColor.isEmpty ? pdf.colors.first ?? "" : chosenColor }
    private var width: Double { Double(pdf.widths.isEmpty ? 1 : pdf.widths[pdf.widths.count / 2]) }

    private var hasForm: Bool { !pdf.fields.isEmpty || !pdf.added.isEmpty }

    @ViewBuilder
    private var shown: some View {
        if let content {
            FilePdfPagesView(
                content: content, revision: contentRevision, pages: pages,
                onTap: isNoting ? { place in
                    isNoting = false
                    note = ""
                    notePlace = place
                } : nil
            )
            .overlay {
                if let drawing {
                    FileDrawingPlace(drawing: drawing, color: color, width: width, pages: pages) { put in
                        self.drawing = nil
                        guard let put else { return }
                        let (color, width) = (color, width)
                        let points = FilePoints.text(put.lines, digits: 2)
                        desk.act { $0.addDrawing(put.page, color: color, width: width, points: points) }
                    }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        } else if hasFailed {
            // the form still stands
            FileDocumentGone()
        } else {
            KitSkeleton(count: 4)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func load() {
        let revision = pdf.fileRevision
        desk.ask({ $0.getFile() }) { file in
            hasFailed = file == nil
            contentRevision = revision
            content = file
        }
    }

    /// Paints words that the form's own letters don't have, once for each.
    private func paint() {
        guard let words = pdf.words, words != paintedWords else { return }
        paintedWords = words
        desk.act { $0.putWords(FilePdfInk.png(words)) }
    }

    private var tools: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: KitSpace.s) {
                #if os(iOS)
                if hasForm {
                    KitButton(action: KitAction(label: sidecarText("file_doc_fill", pdf.fields.count)) { isFilling = true })
                }
                #endif
                KitButton(action: KitAction(label: sidecarText("file_doc_note"), isEnabled: content != nil) {
                    drawing = nil
                    isNoting.toggle()
                })
                KitButton(action: KitAction(label: sidecarText("file_doc_sign"), isEnabled: content != nil) {
                    isNoting = false
                    drawing = nil
                    isDrawing = true
                })
            }
        }
    }

    private var noteSheet: some View {
        KitSheet(heading: sidecarText("file_doc_note")) {
            KitSection {
                TextField(sidecarText("file_doc_note_text"), text: $note, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(3...8)
                    .modifier(BotFieldShape())
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel")) { notePlace = nil },
                primary: KitAction(label: String(localized: "Done"), isEnabled: !note.isEmpty) {
                    guard let place = notePlace else { return }
                    let text = note
                    notePlace = nil
                    desk.act {
                        $0.addNote(place.page, left: Double(place.point.x), top: Double(place.point.y), text: text)
                    }
                }
            )
        }
    }
}

// MARK: the form

/// The fields one under the other, in the order that the sdk gives, then what the
/// person put on the pages and didn't save.
private struct FilePdfForm: View {
    @ObservedObject var desk: FileDocumentDesk
    let pdf: FileDocument.Pdf
    let isEditable: Bool
    let onShow: (FileDocument.PdfField) -> Void

    var body: some View {
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                ForEach(Array(pdf.fields.enumerated()), id: \.offset) { _, field in
                    FilePdfFieldView(
                        desk: desk, field: field, isEditable: isEditable && field.canEdit, onShow: { onShow(field) }
                    )
                }
            }
        }
        if !pdf.added.isEmpty {
            KitSection(title: sidecarText("file_doc_added")) {
                KitGroup {
                    ForEach(pdf.added) { added in
                        KitRow(
                            title: added.isNote ? added.text : sidecarText("file_doc_sign"),
                            end: .act(KitAction(label: String(localized: "Remove"), isEnabled: isEditable) {
                                desk.act { $0.removeAdded(added.id) }
                            })
                        )
                    }
                }
            }
        }
    }
}

private struct FilePdfFieldView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @FocusState private var isFocused: Bool

    @ObservedObject var desk: FileDocumentDesk
    let field: FileDocument.PdfField
    let isEditable: Bool
    let onShow: () -> Void

    private var name: String { field.label.isEmpty ? field.name : field.label }
    private var isOn: Bool { !field.onValue.isEmpty && field.value == field.onValue }
    private var stands: String {
        desk.filling.flatMap { $0.name == field.name ? $0.text : nil } ?? field.value
    }

    var body: some View {
        switch field.kindId {
        case SdkFilePdfFieldCheck:
            KitGroup {
                KitRow(title: name, end: .toggle(isOn: isOn) { fill($0 ? field.onValue : "") }, isEnabled: isEditable)
            }
        case SdkFilePdfFieldRadio:
            KitGroup {
                KitRow(
                    title: name, supporting: field.onValue == name ? nil : field.onValue,
                    end: .choice(isChosen: isOn), isEnabled: isEditable
                ) { fill(field.onValue) }
            }
        case SdkFilePdfFieldChoice:
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                if field.canTypeAny { text }
                KitGroup {
                    KitRow(
                        title: name, end: .menu(
                            field.options.map { option in
                                KitAction(label: option, isOn: option == field.value) { fill(option) }
                            },
                            label: name
                        ),
                        isEnabled: isEditable
                    )
                }
            }
        default:
            text
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Button(action: onShow) {
                Text(verbatim: field.isRequired ? "\(name) *" : name)
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.plain)
            Group {
                if field.isSecret {
                    SecureField("", text: typed)
                } else if field.isLong {
                    TextField("", text: typed, axis: .vertical)
                        .lineLimit(2...6)
                } else {
                    TextField("", text: typed)
                        .onSubmit { desk.putDraft() }
                }
            }
            .textFieldStyle(.plain)
            .focused($isFocused)
            .modifier(BotFieldShape())
            .disabled(!isEditable)
            .accessibilityLabel(Text(verbatim: name))
        }
        .kitOnChange(of: isFocused) { if !$0 { desk.putDraft() } }
    }

    private var typed: Binding<String> {
        Binding(
            get: { stands },
            set: { text in
                guard text != stands else { return }
                // the form's own limit, before the letters are drawn on the page
                desk.fill(0 < field.maxLength ? String(text.prefix(field.maxLength)) : text, in: field.name)
            }
        )
    }

    private func fill(_ value: String) {
        desk.putDraft()
        let name = field.name
        desk.act { $0.fillField(name, text: value) }
    }
}

// MARK: a drawn name

private struct FileDrawingSheet: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let colors: [String]
    let color: String
    let onColor: (String) -> Void
    /// nil where the person went back
    let onDone: (FileDrawing?) -> Void

    @State private var drawing = FileDrawing()
    @State private var isNewLine = true

    var body: some View {
        KitSheet(heading: sidecarText("file_doc_sign")) {
            KitSection {
                FileDrawingLines(drawing: drawing, color: FileInk.color(color), width: 3)
                    .frame(maxWidth: .infinity)
                    .frame(height: 180)
                    // as the paper that it goes on
                    .background(ThemePalette.filePaperColor, in: RoundedRectangle(cornerRadius: KitRadius.group))
                    .overlay(
                        RoundedRectangle(cornerRadius: KitRadius.group)
                            .strokeBorder(themeManager.currentTheme.borderBaseColor, lineWidth: KitSpace.hairline)
                    )
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .local)
                            .onChanged {
                                if isNewLine { drawing.lines.append([]) }
                                isNewLine = false
                                drawing.lines[drawing.lines.count - 1].append($0.location)
                            }
                            .onEnded { _ in isNewLine = true }
                    )
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: sidecarText("file_doc_sign")))
                    // a drawing needs the finger itself
                    .accessibilityAddTraits(.allowsDirectInteraction)
                HStack(spacing: KitSpace.s) {
                    FileInkColors(colors: colors, chosen: color, onChoose: onColor)
                    Spacer()
                    KitButton(
                        action: KitAction(label: String(localized: "Clear"), isEnabled: !drawing.isEmpty) {
                            drawing = FileDrawing()
                        },
                        weight: .text
                    )
                }
                KitNote(text: sidecarText("file_doc_sign_note"))
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel")) { onDone(nil) },
                primary: KitAction(label: String(localized: "Next"), isEnabled: !drawing.isEmpty) { onDone(drawing) }
            )
        }
    }
}

private struct FileDrawingLines: View {
    let drawing: FileDrawing
    let color: Color
    let width: CGFloat

    var body: some View {
        Canvas { context, _ in
            for line in drawing.lines {
                var path = Path()
                path.addLines(line)
                if line.count == 1, let first = line.first { path.addLine(to: first) }
                context.stroke(
                    path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
                )
            }
        }
    }
}

/// The drawing over the pages: it is moved with a finger and sized, and goes on
/// the page that its middle is on.
private struct FileDrawingPlace: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let drawing: FileDrawing
    let color: String
    /// in points of the page
    let width: Double
    let pages: FilePdfPages
    let onDone: ((page: Int, lines: [[CGPoint]])?) -> Void

    @State private var size: CGFloat = 160
    @State private var moved = CGSize.zero
    @GestureState private var drag = CGSize.zero

    var body: some View {
        GeometryReader { frame in
            let fitted = drawing.fitted(width: size)
            let covered = fitted.box.size
            let origin = CGPoint(
                x: (frame.size.width - covered.width) / 2 + moved.width + drag.width,
                y: (frame.size.height - covered.height) / 2 + moved.height + drag.height
            )
            ZStack(alignment: .topLeading) {
                FileDrawingLines(drawing: fitted, color: FileInk.color(color), width: CGFloat(width))
                    .frame(width: covered.width, height: covered.height)
                    .padding(KitSpace.s)
                    .overlay(Rectangle().strokeBorder(ThemePalette.accentMarkColor, lineWidth: KitSpace.hairline))
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture()
                            .updating($drag) { value, state, _ in state = value.translation }
                            .onEnded {
                                moved.width += $0.translation.width
                                moved.height += $0.translation.height
                            }
                    )
                    .offset(x: origin.x - KitSpace.s, y: origin.y - KitSpace.s)
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: sidecarText("file_doc_sign")))
                VStack(spacing: KitSpace.s) {
                    KitSlider(value: $size, range: 40...max(frame.size.width * 0.9, 80))
                        .accessibilityLabel(Text(verbatim: sidecarText("file_doc_sign_size")))
                    KitButtonPair(
                        secondary: KitAction(label: String(localized: "Cancel")) { onDone(nil) },
                        primary: KitAction(label: sidecarText("file_doc_put")) {
                            let middle = CGPoint(x: origin.x + covered.width / 2, y: origin.y + covered.height / 2)
                            onDone(pages.places(
                                fitted.lines.map { line in
                                    line.map { CGPoint(x: $0.x + origin.x, y: $0.y + origin.y) }
                                },
                                middle: middle
                            ))
                        }
                    )
                }
                .padding(KitSpace.m)
                .background(themeManager.currentTheme.backgroundColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
    }
}
