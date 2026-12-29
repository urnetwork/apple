//
//  FileEditorController.swift
//  URnetwork
//
//  A file that is read and changed, over the sdk's FileEditorViewController:
//  which file, its text, and what to do when somebody else changed it too
//  (DESIGN-UI T43 to T46). The controller holds the text, saves and merges it.
//  Here the text is read only when it is not what the person typed.
//

import Foundation
import URnetworkSdk

/// What a page of a file is opened for.
struct FileEditorTarget: Hashable {
    /// a path, or the words to look for
    let words: String
    /// whose folder a path starts in that is no ur:// link, "" for none
    let agentId: String
    /// `words` is a path, and not something to look for
    var isExact = true
    /// the person's draft to go on with, "" for none
    var draftId = ""
    /// from 1, 0 for none. A file with a draft is a choice first, and opens
    /// there then
    var line = 0
}

/// Who changed a file, and where. The names are someone else's.
struct FileEditorLastChange: Equatable {
    /// an SdkFileEditorBy*, "" where it isn't known
    var byId = ""
    /// the agent's or the person's name, "" for this person
    var writer = ""
    /// the device's name, "" for this one and where it isn't known
    var device = ""
    var atMillis: Int64 = 0
    /// it was less than a minute ago
    var isNow = false
}

/// What a mail says of a file, in its sender's own words. It is someone's
/// mail, so it is never printed.
struct FileEditorMail: CustomStringConvertible, CustomReflectable {
    /// as the mail list has it, "" where it can't be opened
    let messageId: String
    /// the person wrote it
    let isOwn: Bool
    let from: String
    let words: String
    /// what of the words was looked for, in UTF-16
    let marks: [NSRange]
    let atMillis: Int64

    var description: String { "FileEditorMail" }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// A file found. It is no permission to open or change it, and its words are
/// someone else's.
struct FileEditorCard: Identifiable {
    let id: String
    let name: String
    let path: String
    /// the device and the folder that it is in
    let location: String
    /// its first lines
    let preview: String
    /// why it was found, and why it can only be read, "" for neither
    let why: String
    let readOnly: String
    let change: FileEditorLastChange
    let byteCount: Int64
    /// the person's drafts of it that wait on this device
    let draftIds: [String]
    /// the mail that it was found by, nil for another reason
    var mail: FileEditorMail?
    /// the editor can't take it, so Share and Export are the card's own
    var handsOver = false
    /// the person's own editor that has it open, and the device that runs on, ""
    /// for none
    var openIn = ""
    var openOn = ""
}

struct FileEditorScreen: SidecarScreenValue {
    struct File: Equatable {
        let path: String
        /// why it can only be read, "" when it can be changed
        let readOnly: String
        /// opened, draft, waiting, saved, merged, copied or draft_kept
        let stateId: String
        let change: FileEditorLastChange

        var name: String { path.split(separator: "/").last.map(String.init) ?? path }
        var folder: String { path.lastIndex(of: "/").map { String(path[..<$0]) } ?? "" }
    }

    /// Someone else's change to the same file: a line removed is the person's,
    /// one added is the other's.
    struct Conflict {
        let change: FileEditorLastChange
        let lines: [BotDiffLine]
        /// the two can be put together line by line; else one of them stays, or both
        var canResolve = true
    }

    /// The text of one revision. It is held here alone, never where a screen's
    /// state is kept.
    struct Text {
        let revision: Int64
        let text: String
        /// in UTF-16
        let cursor: Int

        static let empty = Text(revision: 0, text: "", cursor: 0)
    }

    var version: Int64 = 0
    /// nothing was asked for, or the person left: there is no page
    var isClosed = false
    var path = ""
    var words = ""
    var isNamesOnly = false
    /// nil until they are read
    var cards: [FileEditorCard]?
    var moreCount = 0
    /// the names stand, and the sessions, the contents and the mail are still
    /// looked in
    var isReading = false
    /// found by a mail that the person deleted: they stand apart
    var deletedCards: [FileEditorCard] = []
    var deletedCount = 0
    /// where was looked, or could not be
    var coverage: [String] = []
    /// how many repositories were not looked in because this device put their
    /// names away, and the line of `coverage` that says so
    var awayCount = 0
    var awayLine = ""
    var file: File?
    /// nil for a file that is text and nothing more
    var document: FileDocument?
    var conflict: Conflict?
    /// a file's alone
    var text: Text?
    var cursor = 0
    var find = ""
    var matchCount = 0
    /// an agent waits to change this file, "" for none
    var waiter = ""
    var isBusy = false
    /// an SdkFileEditorAct*, "" for nothing
    var failedId = ""
    var isOffline = false
    var isDirty = false
    var isEditable = false
    var canUndo = false
    var canRedo = false
    var canSave = false
    var canDiscard = false
    var canExport = false
    /// it is source of a Go app, which can be built from this app
    var canBuildGoApp = false
    var canSearch = false
    /// those of `awayCount` too
    var canSearchMore = false
    var canAdvance = false
}

final class FileEditorController: SidecarScreenController {
    /// What to do with the text, where someone changed the file too.
    enum Choice: String {
        case save = ""
        case mine
        case theirs
        case copy
        case resolve
    }

    /// where the person works on the file. Everything that changes it goes there,
    /// in the order that it was done
    let desk: FileDocumentDesk
    private let editor: SdkFileEditorViewController
    private let target: FileEditorTarget
    private let picker: FileEditorPicker
    // on the holder's queue, as start, stop and read are
    private var isRunning = false
    private var isAsked = false

    init?(_ source: SidecarSource, target: FileEditorTarget, picker: FileEditorPicker) {
        guard let editor = source.sidecar.openFileEditorViewController(source.api) else { return nil }
        source.sidecar.setFileHost(FileEditorHost.shared)
        if let folder = FileEditorHost.elsewhere { editor.setElsewhereFolder(folder.path) }
        self.editor = editor
        desk = FileDocumentDesk(editor)
        self.target = target
        self.picker = picker
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = editor.add(FileEditorChanges(changed))
        return { sub?.close() }
    }

    func start() {
        editor.start()
        isRunning = true
        guard !isAsked else { return }
        isAsked = true
        if 0 < target.line {
            editor.showLine(target.words, agent: target.agentId, line: target.line)
        } else if target.draftId.isEmpty {
            editor.show(target.words, agent: target.agentId, exact: target.isExact)
        } else {
            editor.showDraft(target.words, agent: target.agentId, draftId: target.draftId)
        }
    }

    /// It keeps what was typed as a draft first.
    func stop() {
        isRunning = false
        // what was typed last is in it
        desk.finish()
        editor.stop()
    }

    func close() { editor.close() }

    func read(after held: FileEditorScreen?) -> FileEditorScreen? {
        // a stopped editor says that it is closed, and the page goes on
        guard isRunning, let view = editor.getView(), view.version != held?.version else { return nil }
        var next = FileEditorScreen()
        next.version = view.version
        next.isClosed = view.closed
        next.path = view.path
        next.words = view.words
        next.isNamesOnly = view.namesOnly
        next.cards = view.cards.map { cards in
            sidecarValues(cards.len(), { cards.get($0) }, FileEditorCard.init)
        }
        next.moreCount = view.moreCount
        next.isReading = view.reading
        next.deletedCards = sidecarValues(
            view.deletedCards?.len(), { view.deletedCards?.get($0) }, FileEditorCard.init
        )
        next.deletedCount = Int(view.deletedCount)
        next.coverage = view.coverage.map(sidecarStrings) ?? []
        next.awayCount = view.awayCount
        next.awayLine = view.awayLine
        next.file = view.file.map(FileEditorScreen.File.init)
        next.document = view.document.map(FileDocument.init)
        next.conflict = view.conflict.map(FileEditorScreen.Conflict.init)
        if next.file != nil {
            // a file alone has a text, and its revision is read with the text
            if let text = held?.text, text.revision == view.textRevision {
                next.text = text
            } else {
                next.text = editor.getText().map { .init(revision: $0.revision, text: $0.text, cursor: $0.cursor) }
            }
        }
        next.cursor = view.cursor
        next.find = view.find
        next.matchCount = view.matchCount
        next.waiter = view.waiter
        next.isBusy = view.busy
        next.failedId = view.failed
        next.isOffline = view.offline
        next.isDirty = view.dirty
        next.isEditable = view.editable
        next.canUndo = view.canUndo
        next.canRedo = view.canRedo
        next.canSave = view.canSave
        next.canDiscard = view.canDiscard
        next.canExport = view.canExport
        next.canBuildGoApp = view.canBuildGoApp
        next.canSearch = view.canSearch
        next.canSearchMore = view.canSearchMore
        next.canAdvance = view.canAdvance
        return next
    }

    // MARK: what the person does. Each returns at once

    /// At each letter. Names answer at once, and the rest once the typing rests.
    func type(_ words: String) { editor.type(words) }
    /// Looks again: with "" for what was looked for before.
    func search(_ words: String, isNamesOnly: Bool) { editor.search(words, namesOnly: isNamesOnly) }
    /// Looks in the repositories too whose names this device put away.
    func searchMore() { editor.searchMore() }
    /// Opens a file that is listed, or one of the person's drafts of it.
    func choose(_ card: FileEditorCard, draftId: String = "") { editor.choose(card.id, draftId: draftId) }
    func edit(_ edit: FileEditorEdit, revision: Int64, cursor: Int) {
        desk.look { $0.editRange(revision, start: edit.start, end: edit.end, text: edit.text, cursor: cursor) }
    }
    func undo() { work { $0.history(false) } }
    func redo() { work { $0.history(true) } }
    func find(_ words: String) { work { $0.find(words, advance: false) } }
    func findNext(_ words: String) { work { $0.find(words, advance: true) } }
    func save(_ choice: Choice = .save) { work { $0.save(choice.rawValue) } }
    /// Hands the saved file to the system's picker, once the person was warned.
    func export(as use: FileEditorPicker.Use) {
        picker.use = use
        FileEditorHost.shared.isAsked(from: picker)
        work { $0.export(use != .copy) }
    }
    /// The same with a file that the editor can't take, from its card.
    func handOver(_ card: FileEditorCard, as use: FileEditorPicker.Use) {
        picker.use = use
        FileEditorHost.shared.isAsked(from: picker)
        work { $0.handOver(card.path, share: use != .copy) }
    }
    /// Leaves the file, and keeps what isn't saved as a draft unless it is
    /// discarded. The page goes once it is done.
    func leave(isDiscarded: Bool = false) { work { $0.back(isDiscarded) } }
    func checkpoint() { work { $0.checkpoint() } }

    /// After what was typed in a cell or a field and stands only here.
    private func work(_ run: @escaping (SdkFileEditorViewController) -> Void) {
        desk.putDraft()
        desk.look(run)
    }
}

/// The controller's listener, on an sdk thread.
private final class FileEditorChanges: NSObject, SdkFileEditorListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func onFileEditorChanged() {
        changed()
    }
}

extension FileEditorCard {
    init(_ card: SdkFileEditorCard) {
        self.init(
            id: card.key, name: card.name, path: card.path, location: card.location, preview: card.preview,
            why: card.why, readOnly: card.readOnly,
            change: FileEditorLastChange(
                byId: card.changedById, writer: card.writer, device: card.writerDevice,
                atMillis: card.changedAtMillis, isNow: card.changedNow
            ),
            byteCount: card.byteCount, draftIds: card.draftIds.map(sidecarStrings) ?? [], mail: FileEditorMail(card),
            handsOver: card.handOver, openIn: card.openIn, openOn: card.openOn
        )
    }
}

private extension FileEditorMail {
    /// Nil for a file that was found by something else.
    init?(_ card: SdkFileEditorCard) {
        guard card.whyKindId == SdkFileEditorWhyMail || card.whyKindId == SdkFileEditorWhyMailYou else { return nil }
        let ends = (0..<(card.whyMarks?.len() ?? 0)).map { Int(card.whyMarks?.get($0) ?? 0) }
        self.init(
            messageId: card.whyMessageId, isOwn: card.whyKindId == SdkFileEditorWhyMailYou, from: card.whyFrom,
            words: card.whyWords,
            // a start and an end each
            marks: stride(from: 0, to: ends.count - 1, by: 2).map {
                NSRange(location: ends[$0], length: ends[$0 + 1] - ends[$0])
            },
            atMillis: card.whyMillis
        )
    }
}

private extension FileEditorScreen.File {
    init(_ file: SdkFileEditorFile) {
        self.init(
            path: file.path, readOnly: file.readOnly, stateId: file.state,
            change: FileEditorLastChange(
                byId: file.changedById, writer: file.writer, device: file.writerDevice,
                atMillis: file.changedAtMillis, isNow: file.changedNow
            )
        )
    }
}

private extension FileEditorScreen.Conflict {
    init(_ conflict: SdkFileEditorConflict) {
        self.init(
            change: FileEditorLastChange(
                byId: conflict.changedById, writer: conflict.writer, device: conflict.writerDevice,
                atMillis: conflict.changedAtMillis
            ),
            lines: conflict.changes.map(BotDiffLine.all) ?? [], canResolve: conflict.canResolve
        )
    }
}
