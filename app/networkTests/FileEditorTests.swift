//
//  FileEditorTests.swift
//  networkTests
//
//  What the person types in a file as the sdk takes it, the lines' numbers,
//  and what the pages say (DESIGN-UI T43 to T46).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct FileEditorTypingTests {
    /// The field's text, and the sdk's, which only hears of ranges.
    @MainActor
    private final class Field {
        let typing = FileEditorTyping()
        private(set) var text = NSMutableString(string: "")
        private(set) var sdk = NSMutableString(string: "")
        private(set) var edits: [FileEditorEdit] = []

        init(_ text: String) {
            self.text = NSMutableString(string: text)
            sdk = NSMutableString(string: text)
            _ = typing.take(revision: 1, text: text)
            typing.held = { [unowned self] in (self.text, 0) }
            typing.send = { [unowned self] edit, revision, _ in
                #expect(revision == 1)
                edits.append(edit)
                sdk.replaceCharacters(in: NSRange(location: edit.start, length: edit.end - edit.start), with: edit.text)
            }
        }

        func type(at start: Int, had: Int = 0, _ new: String) {
            text.replaceCharacters(in: NSRange(location: start, length: had), with: new)
            typing.changed(at: start, had: had, with: new as NSString)
        }
    }

    @MainActor @Test func aKeyIsSentAsTheOneUnitThatItIs() {
        let field = Field("one\ntwo")
        field.type(at: 3, "!")
        field.typing.flush()
        #expect(field.edits == [FileEditorEdit(start: 3, end: 3, text: "!")])
        #expect(field.sdk == field.text)
        // and once
        field.typing.flush()
        #expect(field.edits.count == 1)
    }

    @MainActor @Test func aWordThatIsStillComposedIsOneChange() {
        let field = Field("ab")
        field.type(at: 1, "n")
        field.type(at: 1, had: 1, "ni")
        field.type(at: 1, had: 2, "に")
        field.typing.flush()
        #expect(field.edits == [FileEditorEdit(start: 1, end: 1, text: "に")])
        #expect(field.sdk == field.text)
    }

    @MainActor @Test func changesApartFromEachOtherAreOneRangeThatHoldsThemAll() {
        let field = Field("0123456789")
        field.type(at: 8, had: 1, "eight")
        field.type(at: 1, had: 2, "")
        field.type(at: 4, had: 3, "x😀y")
        field.typing.flush()
        #expect(field.edits.count == 1)
        #expect(field.sdk == field.text)
    }

    @MainActor @Test func anyRunOfChangesGivesTheSdkTheSameText() {
        // the same runs each time
        var state: UInt64 = 7
        func next(_ most: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(most))
        }
        for _ in 0..<200 {
            let field = Field("a line\nand one more\n\nend")
            for _ in 0..<(1 + next(6)) {
                let start = next(field.text.length + 1)
                let had = next(min(field.text.length - start, 5) + 1)
                field.type(at: start, had: had, ["", "x", "\n", "two\nlines\n", "é"][next(5)])
                #expect(field.typing.lines == FileEditorLines(field.text))
            }
            field.typing.flush()
            #expect(field.sdk == field.text)
        }
    }

    @MainActor @Test func theSdksOtherTextReplacesWhatWasNotSent() {
        let field = Field("one")
        field.type(at: 0, "x")
        #expect(field.typing.take(revision: 2, text: "two\nlines"))
        #expect(!field.typing.take(revision: 2, text: "two\nlines"))
        field.typing.flush()
        #expect(field.edits.isEmpty)
        #expect(field.typing.lines.starts == [0, 4])
    }

    @Test func aLineHasItsNumberWhereItStarts() {
        let lines = FileEditorLines("a\n\nb\n")
        #expect(lines.starts == [0, 2, 3, 5])
        #expect(lines.number(at: 0) == 1)
        #expect(lines.number(at: 1) == nil)
        #expect(lines.number(at: 3) == 3)
        // the empty last one too
        #expect(lines.number(at: 5) == 4)
    }
}

struct FileEditorWordsTests {
    private func file(stateId: String = "opened", readOnly: String = "") -> FileEditorScreen.File {
        .init(path: "ur://laptop/site/index.html", readOnly: readOnly, stateId: stateId, change: .init())
    }

    @Test func aFileIsNamedByItsNameAndStandsInItsFolder() {
        #expect(file().name == "index.html")
        #expect(FileEditorWords.stands(FileEditorScreen(), file()) == sidecarAddress("ur://laptop/site"))
    }

    @Test func whatStandsInTheWayIsSaidBeforeTheFolder() {
        var screen = FileEditorScreen()
        #expect(FileEditorWords.stands(screen, file(stateId: "waiting")) == sidecarText("bot_file_waiting"))
        screen.isDirty = true
        #expect(FileEditorWords.stands(screen, file()) == sidecarText("bot_file_draft"))
        #expect(FileEditorWords.stands(screen, file(readOnly: "larger than 4 MB")).contains("larger than 4 MB"))
        screen.waiter = "build-helper"
        #expect(FileEditorWords.stands(screen, file()).contains("build-helper"))
    }

    @Test func whatWasNotSavedIsSaidToBeKept() {
        var screen = FileEditorScreen()
        #expect(FileEditorWords.problem(screen) == nil)
        for act in [SdkFileEditorActSave, SdkFileEditorActDraft, SdkFileEditorActLeave] {
            screen.failedId = act
            screen.isOffline = false
            #expect(FileEditorWords.problem(screen) == sidecarText("bot_file_save_failed"))
            screen.isOffline = true
            #expect(FileEditorWords.problem(screen) == sidecarText("bot_file_save_offline"))
        }
    }

    @Test func aChangeOfTodayHasItsTimeAlone() throws {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let millis = Int64(now.timeIntervalSince1970) * 1000
        let time = now.formatted(date: .omitted, time: .shortened)
        #expect(FileEditorWords.changed(.init(atMillis: millis), now: now) == sidecarText("bot_file_changed", time))
        let later = try #require(FileEditorWords.changed(
            .init(byId: SdkFileEditorByPerson, writer: "dana", atMillis: millis), now: now.addingTimeInterval(3 * 86_400)
        ))
        #expect(later.contains(now.formatted(date: .abbreviated, time: .shortened)))
        #expect(later.contains("dana"))
        #expect(FileEditorWords.changed(.init()) == nil)
    }

    @Test func whoChangedAFileAndWhereIsSaidWithWhatIsKnown() {
        func said(_ byId: String, _ writer: String = "", _ device: String = "", isNow: Bool = true) -> String? {
            FileEditorWords.changed(.init(byId: byId, writer: writer, device: device, isNow: isNow))
        }
        let codex = sidecarName("Codex")
        let laptop = sidecarName("laptop")
        #expect(said(SdkFileEditorByYou) == sidecarText("bot_file_changed_now_you"))
        #expect(said(SdkFileEditorByYou, "", "laptop") == sidecarText("bot_file_changed_now_you_on", laptop))
        #expect(said(SdkFileEditorByAgent, "Codex") == sidecarText("bot_file_changed_now_by", codex))
        #expect(said(SdkFileEditorByAgent, "Codex", "laptop") == sidecarText("bot_file_changed_now_by_on", codex, laptop))
        // a device alone would read as if it had changed the file
        #expect(said("", "", "laptop") == sidecarText("bot_file_changed_now"))
        #expect(said(SdkFileEditorByAgent, "Codex", isNow: false) == codex)
    }

    private func mail(_ words: String, from: String = "Dana", marks: [NSRange] = []) -> FileEditorMail {
        .init(messageId: "m1", isOwn: false, from: from, words: words, marks: marks, atMillis: 1_798_000_000_000)
    }

    private func bold(_ mail: FileEditorMail) -> [String] {
        let line = FileEditorWords.found(by: mail)
        return line.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
            .map { String(line[$0.range].characters) }
    }

    @Test func whatWasLookedForIsBoldInTheMailsWordsAlone() {
        #expect(bold(mail("the hotel by the river", marks: [NSRange(location: 4, length: 5)])) == ["hotel"])
        // the sender's name can be made of the same words
        let same = mail("river", from: "river", marks: [NSRange(location: 0, length: 5)])
        #expect(bold(same) == ["river"])
        // in UTF-16, as the sdk counts
        #expect(bold(mail("🏨 hotel", marks: [NSRange(location: 3, length: 5)])) == ["hotel"])
    }

    @Test func aMarkThatDoesntFitTheWordsIsLeftOut() {
        let marks = [NSRange(location: 1, length: 39), NSRange(location: -3, length: 4), NSRange(location: 0, length: 0)]
        #expect(bold(mail("hi", marks: marks)).isEmpty)
        #expect(String(FileEditorWords.found(by: mail("hi", marks: marks)).characters).contains("hi"))
    }

    @Test func aMailIsNeverPrinted() {
        #expect(!String(describing: mail("the hotel")).contains("hotel"))
        #expect(!String(reflecting: mail("the hotel")).contains("hotel"))
    }

    @Test func namesStandUnderTheirPlacesInTheirOrder() {
        func card(_ name: String, in place: String) -> FileEditorCard {
            .init(
                id: "\(place)/\(name)", name: name, path: "\(place)/\(name)", location: place, preview: "", why: "",
                readOnly: "", change: .init(), byteCount: 0, draftIds: []
            )
        }
        let places = FileEditorWords.places([card("b", in: "two"), card("a", in: "one"), card("c", in: "two")])
        #expect(places.map(\.place) == ["two", "one"])
        #expect(places.map { $0.cards.map(\.name) } == [["b", "c"], ["a"]])
    }
}

struct FileEditorPickerTests {
    private static func packet(_ name: String) -> String {
        "{\"name\":\"\(name)\",\"content\":\"aGk=\",\"version\":\"1\",\"warning\":\"\"}"
    }

    @MainActor @Test func aCopyThatWasPlacedIsAnswered() async {
        let picker = FileEditorPicker()
        picker.isShown = true
        let answer = Task.detached { picker.place(Self.packet("notes.txt"), isShared: false) }
        while picker.request == nil { await Task.yield() }
        let request = picker.request
        #expect(request?.name == "notes.txt")
        #expect(request?.content == Data("hi".utf8))
        if let request { picker.saved(request) }
        #expect(await answer.value == "{\"kind\":\"folder\"}")
        #expect(picker.request == nil)
    }

    @MainActor @Test func aPageThatGoesAnswersForIt() async {
        let picker = FileEditorPicker()
        picker.isShown = true
        let answer = Task.detached { picker.place(Self.packet("notes.txt"), isShared: false) }
        while picker.request == nil { await Task.yield() }
        picker.isShown = false
        #expect(await answer.value.isEmpty)
        // and nothing waits for a page that isn't there
        #expect(await Task.detached { picker.place(Self.packet("notes.txt"), isShared: false) }.value.isEmpty)
    }

    @MainActor @Test func aSharedCopyIsThereUntilItWentNowhere() async throws {
        let picker = FileEditorPicker()
        picker.isShown = true
        let answer = Task.detached { picker.place(Self.packet("notes.txt"), isShared: true) }
        while picker.request == nil { await Task.yield() }
        let request = try #require(picker.request)
        let url = try #require(request.shared)
        #expect(try Data(contentsOf: url) == Data("hi".utf8))
        #expect(url.lastPathComponent == "notes.txt")
        picker.cancel(request)
        #expect(await answer.value.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    /// The file counts as shared once its link is there, and only then; a page
    /// that goes while the link is made counts too.
    @MainActor @Test(arguments: [
        (SdkSidecarFileLinkStepDone, true, true), (SdkSidecarFileLinkStepRuns, false, true),
        (SdkSidecarFileLinkStepFailed, false, false),
    ])
    func aLinkIsWrittenDownOnceItIsThere(stepId: String, isAnswered: Bool, isShared: Bool) async throws {
        let picker = FileEditorPicker()
        picker.isShown = true
        picker.use = .link
        let answer = Task.detached { picker.place(Self.packet("notes.txt"), isShared: true) }
        while picker.request == nil { await Task.yield() }
        let request = try #require(picker.request)
        #expect(request.isLink)
        let url = try #require(request.shared)
        #expect(try Data(contentsOf: url) == Data("hi".utf8))
        picker.linked(request, stepId: SdkSidecarFileLinkStepRuns)
        #expect(picker.request != nil)
        picker.linked(request, stepId: stepId)
        #expect((picker.request == nil) == isAnswered)
        picker.isShown = false
        #expect(await answer.value.contains("\"kind\":\"share\"") == isShared)
        // what no link took is gone
        #expect(FileManager.default.fileExists(atPath: url.path) == isShared)
        FileLinkFiles.drop(url)
    }

    /// Share after a link that was given up is a share.
    @MainActor @Test func theNextShareIsNoLink() async throws {
        let picker = FileEditorPicker()
        picker.isShown = true
        picker.use = .link
        picker.use = .share
        let answer = Task.detached { picker.place(Self.packet("notes.txt"), isShared: true) }
        while picker.request == nil { await Task.yield() }
        let request = try #require(picker.request)
        #expect(!request.isLink)
        picker.cancel(request)
        #expect(await answer.value.isEmpty)
    }

    @Test func aNameLeadsOutOfNoFolder() {
        for name in ["", ".", "..", "../secret", "a/b"] {
            #expect(FileEditorShares.stage(name, Data(), id: UUID()) == nil)
        }
    }
}
