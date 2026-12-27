//
//  GivenFolderFilesTests.swift
//  networkTests
//
//  What an agent may touch in a folder of the phone that its person gave it:
//  the folder's own files and nothing beside it, whatever a path or a link
//  says. And what the notices of a session behind the screen say.
//

#if os(iOS)
import Foundation
import Testing
@preconcurrency import URnetworkSdk
@testable import URnetwork

struct GivenFolderFilesTests {
    /// The folder, a file beside it, and iOS's part: a bookmark is the path.
    private final class Place {
        let root: URL
        let folder: URL
        var isAllowed = true

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            folder = root.appendingPathComponent("given")
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("notes"), withIntermediateDirectories: true)
            try Data("theirs".utf8).write(to: folder.appendingPathComponent("notes/a.txt"))
            try Data("secret".utf8).write(to: root.appendingPathComponent("beside.txt"))
        }

        deinit { try? FileManager.default.removeItem(at: root) }

        var bookmark: Data { Data(folder.path.utf8) }

        var files: GivenFolderFiles {
            GivenFolderFiles(grants: .init(
                make: { Data($0.path.utf8) },
                open: { [unowned self] data in
                    guard isAllowed else { throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError) }
                    return (URL(fileURLWithPath: String(decoding: data, as: UTF8.self)), false)
                },
                start: { _ in true },
                stop: { _ in }
            ))
        }

        func text(_ path: String) -> String? {
            (try? Data(contentsOf: folder.appendingPathComponent(path))).map { String(decoding: $0, as: UTF8.self) }
        }

        func read(_ path: String) -> (text: String?, errorId: String) {
            guard let file = files.openFile(bookmark, path: path) else { return (nil, "no answer") }
            guard file.errorId.isEmpty else { return (nil, file.errorId) }
            let handle = FileHandle(fileDescriptor: file.descriptor, closeOnDealloc: true)
            return ((try? handle.readToEnd()).map { String(decoding: $0 ?? Data(), as: UTF8.self) }, "")
        }
    }

    @Test func aFileIsReadMadeReplacedAndDeleted() throws {
        let place = try Place()
        #expect(place.read("notes/a.txt").text == "theirs")
        #expect(place.files.writeFile(place.bookmark, path: "new/b.txt", data: Data("one".utf8), replaces: false) == "")
        #expect(place.text("new/b.txt") == "one")
        #expect(place.files.writeFile(place.bookmark, path: "new/b.txt", data: Data("two".utf8), replaces: false) == SdkSidecarGivenFolderErrorExists)
        #expect(place.files.writeFile(place.bookmark, path: "new/b.txt", data: Data("two".utf8), replaces: true) == "")
        #expect(place.text("new/b.txt") == "two")
        #expect(place.files.writeFile(place.bookmark, path: "new/c.txt", data: Data(), replaces: true) == SdkSidecarGivenFolderErrorNoFile)
        #expect(place.files.removeFile(place.bookmark, path: "new") == SdkSidecarGivenFolderErrorNoFile)
        #expect(place.files.removeFile(place.bookmark, path: "new/b.txt") == "")
        // no part of a file stays behind
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.folder.appendingPathComponent("new").path).isEmpty)
    }

    @Test func nothingBesideTheFolderIsReached() throws {
        let place = try Place()
        let links = FileManager.default
        try links.createSymbolicLink(at: place.folder.appendingPathComponent("link.txt"), withDestinationURL: place.root.appendingPathComponent("beside.txt"))
        try links.createSymbolicLink(at: place.folder.appendingPathComponent("up"), withDestinationURL: place.root)
        for path in ["../beside.txt", "notes/../../beside.txt", "link.txt", "up/beside.txt", "/beside.txt", "notes//a.txt", "."] {
            #expect(place.read(path).text == nil, "\(path)")
            #expect(place.files.writeFile(place.bookmark, path: path, data: Data("changed".utf8), replaces: true) != "", "\(path)")
            #expect(place.files.removeFile(place.bookmark, path: path) != "", "\(path)")
        }
        #expect(place.files.writeFile(place.bookmark, path: "up/new.txt", data: Data(), replaces: false) != "")
        #expect(try String(contentsOf: place.root.appendingPathComponent("beside.txt"), encoding: .utf8) == "secret")
        let listed = place.files.listFolder(place.bookmark, directory: "")
        #expect(listed?.errorId == "")
    }

    @Test func aLostRightAndALostFolderAreToldApart() throws {
        let place = try Place()
        #expect(place.files.checkFolder(place.bookmark)?.errorId == "")
        place.isAllowed = false
        #expect(place.files.checkFolder(place.bookmark)?.errorId == SdkSidecarGivenFolderErrorRight)
        place.isAllowed = true
        try FileManager.default.removeItem(at: place.folder)
        #expect(place.files.checkFolder(place.bookmark)?.errorId == SdkSidecarGivenFolderErrorGone)
    }

    @Test func aFileThatIsStillInTheCloudHasItsName() {
        #expect(GivenFolderFiles.nameInCloud(".plan.pdf.icloud") == "plan.pdf")
        #expect(GivenFolderFiles.nameInCloud(".icloud") == ".icloud")
        #expect(GivenFolderFiles.nameInCloud("plan.pdf") == "plan.pdf")
    }
}

struct SidecarWorkTimeTests {
    @Test func theEndOfASessionHasItsWords() {
        #expect(SidecarWorkTime.endText(stateId: SdkSidecarAppWorkRunning, reasonId: "") == nil)
        #expect(SidecarWorkTime.endText(stateId: SdkSidecarAppWorkDone, reasonId: "") == sidecarText("work_notice_done"))
        #expect(SidecarWorkTime.endText(stateId: SdkSidecarAppWorkPaused, reasonId: SdkSidecarAppWorkHot) == sidecarText("work_notice_paused_hot"))
        #expect(SidecarWorkTime.endText(stateId: SdkSidecarAppWorkPaused, reasonId: "another") == sidecarText("work_notice_paused_os"))
    }

    /// iOS answers a number without end while the app is still in front.
    @Test func theTimeThatIsLeftIsANumber() {
        #expect(SidecarWorkTime.limitMillis(remaining: .greatestFiniteMagnitude) == 24 * 60 * 60 * 1000)
        #expect(SidecarWorkTime.limitMillis(remaining: 29.5) == 29_500)
        #expect(SidecarWorkTime.limitMillis(remaining: -1) == 0)
    }
}
#endif
