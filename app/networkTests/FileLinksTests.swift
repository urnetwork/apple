//
//  FileLinksTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Sharing a file by link inside the network (owner decision 1433).
struct FileLinksTests {

    private func link(
        name: String = "plan.pdf", usesLeft: Int? = 1, isServing: Bool = true, isUnread: Bool = false
    ) -> FileLinksScreen.Link {
        .init(
            id: "t", name: name, usesLeft: usesLeft, endsAt: Date(timeIntervalSince1970: 1_800_000_000),
            isServing: isServing, isUnread: isUnread, isEnding: false
        )
    }

    @Test func aRowSaysWhatIsLeftOfTheLink() throws {
        let once = try #require(FileLinksWords.row(link()))
        #expect(once.contains(sidecarText("filelink_left", 1)))
        #expect(!once.contains(sidecarText("filelink_waiting")))
        #expect(FileLinksWords.row(link(usesLeft: nil))?.contains(sidecarText("filelink_uses_any")) == true)
        #expect(FileLinksWords.row(link(isServing: false))?.contains(sidecarText("filelink_waiting")) == true)
        // nothing else of one that can't be read is known
        #expect(FileLinksWords.row(link(name: "", isUnread: true)) == sidecarText("filelink_unread"))
        #expect(FileLinksWords.title(link(name: "")) == sidecarText("filelink_title"))
    }

    /// Once and for a day, unless the person says otherwise.
    @Test func theChoicesHaveWordsOfTheirOwn() {
        #expect(Set(FileLinksWords.useCounts.map(FileLinksWords.uses)).count == 3)
        #expect(Set(FileLinksWords.lasts.map { FileLinksWords.lasts($0) }).count == 4)
        #expect(FileLinksWords.useCounts.first == 1)
        #expect(FileLinksWords.lasts.contains(86_400_000))
    }

    @Test func everyErrorHasItsOwnWords() {
        let ids = [
            SdkSidecarFileLinkErrorFailed, SdkSidecarFileLinkErrorOffline, SdkSidecarFileLinkErrorFileChanged,
            SdkSidecarFileLinkErrorNoFile, SdkSidecarFileLinkErrorNoSpace, SdkSidecarFileLinkErrorNoLink,
            SdkSidecarFileLinkErrorOtherNetwork, SdkSidecarFileLinkErrorNotAllowed, SdkSidecarFileLinkErrorNotServed,
            SdkSidecarFileLinkErrorEnded, SdkSidecarFileLinkErrorSpent, SdkSidecarFileLinkErrorChanged,
            SdkSidecarFileLinkErrorCutOff, SdkSidecarFileLinkErrorExists,
        ]
        #expect(Set(ids.map(FileLinksWords.error)).count == ids.count)
        #expect(FileLinksWords.error("a newer one") == sidecarText("filelink_error_failed"))
        #expect(ids.filter(FileLinksWords.canTryAgain) == [
            SdkSidecarFileLinkErrorFailed, SdkSidecarFileLinkErrorOffline, SdkSidecarFileLinkErrorFileChanged,
            SdkSidecarFileLinkErrorNotServed, SdkSidecarFileLinkErrorCutOff,
        ])
    }

    @Test func aFileThatComesSaysHowMuch() {
        var screen = FileLinksScreen()
        screen.openByteCount = 5
        #expect(FileLinksWords.progress(screen) == .indefinite)
        screen.openTotalByteCount = 10
        #expect(FileLinksWords.progress(screen).share == 0.5)
    }

    @Test(arguments: [
        ("plan.pdf", true), ("année 1.txt", true), (".notes", true), ("", false), (".", false), ("..", false),
        ("a/b", false), ("a\nb", false), (String(repeating: "a", count: 256), false),
    ])
    func aNameIsOneFilesOwn(name: String, isName: Bool) {
        #expect(FileLinkFiles.isName(name) == isName)
    }

    /// The person's own file stays as it is.
    @MainActor
    @Test func aPickedFileIsCopied() async throws {
        let own = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).txt")
        try Data("own".utf8).write(to: own)
        defer { try? FileManager.default.removeItem(at: own) }
        let pick = FileLinkPick(picked: own)
        while pick.state == .copying {
            try await Task.sleep(for: .milliseconds(10))
        }
        guard case .ready(let copy) = pick.state else {
            Issue.record("the file was not copied")
            return
        }
        #expect(copy != own)
        #expect(copy.lastPathComponent == own.lastPathComponent)
        #expect(try Data(contentsOf: copy) == Data("own".utf8))
        pick.drop()
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        #expect(FileManager.default.fileExists(atPath: own.path))
    }

    @MainActor
    @Test func aFileThatIsGoneIsSaid() async throws {
        let pick = FileLinkPick(picked: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        while pick.state == .copying {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(pick.state == .failed)
    }

    /// A next try goes on where the last one stopped, so the place stays; the
    /// name comes at the end.
    @MainActor
    @Test func aFetchedFileGetsItsNameOnceItIsThere() throws {
        let fetch = FileLinkFetch()
        let place = try #require(fetch.target())
        #expect(fetch.target() == place)
        try Data("sent".utf8).write(to: place)
        fetch.arrived(as: "plan.pdf")
        let file = try #require(fetch.file)
        #expect(file.lastPathComponent == "plan.pdf")
        #expect(try Data(contentsOf: file) == Data("sent".utf8))
        fetch.drop()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(fetch.file == nil)
    }
}
