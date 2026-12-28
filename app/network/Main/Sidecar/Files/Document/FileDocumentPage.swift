//
//  FileDocumentPage.swift
//  URnetwork
//
//  What stands between the bar and the foot of the file screen where a file is
//  more than plain text (DESIGN-UI T43 to T46): its lines, the document in the
//  form that the sdk names, and its copy in another app.
//

import SwiftUI
import URnetworkSdk

struct FileDocumentPage: View {
    @ObservedObject var desk: FileDocumentDesk
    let screen: FileEditorScreen
    let file: FileEditorScreen.File
    let document: FileDocument

    /// The document of one moment with its rows, once that was read.
    private var read: FileDocument { desk.document ?? document }
    private var isEditable: Bool { screen.isEditable && document.readOnlyId.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            ForEach(FileDocumentWords.notes(document), id: \.self) { KitNote(text: $0) }
            if let refusal = desk.refusal, let words = FileDocumentWords.refused(refusal.id) {
                KitNote(text: words, tone: .danger)
                    .onAppear { KitAnnouncement.say(words) }
                    // the same reason twice is said twice
                    .id(refusal.number)
                    .task(id: refusal.number) {
                        try? await Task.sleep(nanoseconds: 6_000_000_000)
                        if !Task.isCancelled { desk.dismiss(refusal) }
                    }
            }
            FileElsewhereRow(document: document, desk: desk)
            shown
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let kept = FileDocumentWords.kept(document.keptIds) {
                KitNote(text: kept)
            }
        }
        .onAppear { desk.follow(true) }
        .onDisappear { desk.follow(false) }
        .kitOnChange(of: screen.version) { _ in desk.refresh() }
    }

    @ViewBuilder
    private var shown: some View {
        if desk.document == nil {
            KitSkeleton(count: 6)
                .frame(maxHeight: .infinity, alignment: .top)
        } else if let page = read.page {
            FilePageView(desk: desk, page: page, found: read.found, isEditable: isEditable)
                // a document keeps its own lines
                .lineSpacing(0)
        } else if let grid = read.grid {
            FileGridView(desk: desk, grid: grid, found: read.found, isEditable: isEditable)
        } else if let picture = read.picture {
            FilePictureView(
                desk: desk, picture: picture, isEditable: isEditable, name: file.name
            )
        } else if let pdf = read.pdf {
            FilePdfView(desk: desk, pdf: pdf, found: read.found, isEditable: isEditable)
        } else {
            FileFactsView(desk: desk, file: file, document: document)
        }
    }
}

/// "Page | Text", where a file can be shown as the text it is written in.
struct FileSourceSwitch: View {
    let isText: Bool
    let desk: FileDocumentDesk
    /// what was typed goes first
    let onLeave: () -> Void

    var body: some View {
        KitChoice(
            label: sidecarText("file_doc_tools"),
            options: [
                KitOption(id: false, label: sidecarText("file_doc_page")),
                KitOption(id: true, label: sidecarText("file_doc_text")),
            ],
            selected: isText
        ) { isText in
            onLeave()
            desk.look { $0.showSource(isText) }
        }
        .fixedSize()
    }
}

/// A file that nothing here draws: what it is, and another app for it.
private struct FileFactsView: View {
    let desk: FileDocumentDesk
    let file: FileEditorScreen.File
    let document: FileDocument

    var body: some View {
        KitColumn {
            KitSection {
                KitGroup {
                    KitRow(
                        title: file.name,
                        supporting: KitRules.facts([
                            document.mediaType, sidecarSize(document.byteCount), FileEditorWords.changed(file.change),
                        ]),
                        isWhole: true
                    )
                }
            }
            if document.canOpenElsewhere {
                KitSection {
                    KitButton(
                        action: KitAction(label: sidecarText("file_doc_elsewhere")) { desk.openElsewhere() },
                        weight: .primary,
                        isFullWidth: true
                    )
                }
            }
        }
    }
}
