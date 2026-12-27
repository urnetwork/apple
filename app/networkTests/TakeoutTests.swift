//
//  TakeoutTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Taking everything out: when a copy begins, what the page says, and the
/// folder that the app may write to.
struct TakeoutTests {

    // MARK: when it begins

    /// What was said of the folder before must not begin a copy in this one.
    @Test func aCopyBeginsOnlyInTheFolderThatWasPicked() {
        var screen = TakeoutScreen()
        screen.place = "/a/first"
        screen.canBegin = true
        #expect(screen.picked("/a/second") == .waits)
        screen.place = "/a/second"
        screen.isReadingPlace = true
        #expect(screen.picked("/a/second") == .waits)
        screen.isReadingPlace = false
        #expect(screen.picked("/a/second") == .begins)
    }

    @Test func aFolderWithoutRoomBeginsNothing() {
        var screen = TakeoutScreen()
        screen.place = "/a/folder"
        // nothing is known of it yet
        #expect(screen.picked("/a/folder") == .waits)
        screen.freeByteCount = 10
        screen.needByteCount = 100
        #expect(screen.picked("/a/folder") == .refused)
        #expect(TakeoutWords.room(screen) == sidecarText("takeout_no_room", sidecarSize(100), sidecarSize(10)))
        screen.freeByteCount = 1_000
        screen.hasRoom = true
        #expect(TakeoutWords.room(screen) == sidecarText("takeout_needs", sidecarSize(100), sidecarSize(1_000)))
        screen.canBegin = false
        screen.errorId = "folder"
        #expect(screen.picked("/a/folder") == .refused)
    }

    // MARK: the words

    @Test func theRowSaysHowFarItIs() {
        var screen = TakeoutScreen()
        #expect(TakeoutWords.row(screen) == sidecarText("takeout_row_line"))
        screen.isPlanEnded = true
        #expect(TakeoutWords.row(screen) == sidecarText("takeout_plan_ended"))
        screen.stateId = SdkSidecarTakeoutStateRunning
        screen.doneByteCount = 5_000
        screen.totalByteCount = 10_000
        #expect(TakeoutWords.row(screen) == sidecarText("takeout_progress", sidecarSize(5_000), sidecarSize(10_000)))
        #expect(screen.share == 0.5)
        screen.stateId = SdkSidecarTakeoutStateStopped
        #expect(TakeoutWords.row(screen) == sidecarText("takeout_stopped"))
    }

    @Test func whatANewerSdkNamesIsLeftOutAndAnErrorIsSaidAnyhow() {
        #expect(TakeoutWords.part("a newer part") == nil)
        #expect(TakeoutWords.left(.init(id: "a newer thing", count: 1)) == nil)
        #expect(TakeoutWords.left(.init(id: "team", count: 2)) == sidecarText("takeout_left_team", Int64(2)))
        #expect(TakeoutWords.error("") == nil)
        #expect(TakeoutWords.error("a newer error") == sidecarText("takeout_error_failed"))
        #expect(TakeoutWords.error("no_room") == sidecarText("takeout_error_no_room"))
    }

    @Test func anotherFolderIsOfferedWhereOnlyThatHelps() {
        var screen = TakeoutScreen()
        for (errorId, needsFolder) in [("folder_gone", true), ("folder_other", true), ("network", false), ("", false)] {
            screen.errorId = errorId
            #expect(screen.needsFolder == needsFolder)
        }
    }

    // MARK: the folder

    /// What the app was let into, by path.
    private final class Grants {
        var used: [String] = []
        var place = "/a/folder"

        var system: TakeoutGrants {
            TakeoutGrants(
                make: { Data($0.path.utf8) },
                open: { _ in URL(fileURLWithPath: self.place, isDirectory: true) },
                start: { self.used.append($0.path); return true },
                stop: { folder in self.used.removeAll { $0 == folder.path } }
            )
        }
    }

    private func defaults() throws -> UserDefaults {
        let name = "takeout.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func aCopyGoesOnInItsFolderAfterTheAppWasClosed() throws {
        let defaults = try defaults()
        let grants = Grants()
        #expect(TakeoutFolder(defaults: defaults, grants: grants.system).keep(URL(fileURLWithPath: "/a/folder")) == "/a/folder")
        grants.used = []
        // the app starts again
        let folder = TakeoutFolder(defaults: defaults, grants: grants.system)
        #expect(folder.reopen() == "")
        #expect(grants.used == ["/a/folder"])
        folder.forget()
        #expect(grants.used.isEmpty)
        // it was moved meanwhile
        _ = TakeoutFolder(defaults: defaults, grants: grants.system).keep(URL(fileURLWithPath: "/a/folder"))
        grants.place = "/b/folder"
        #expect(TakeoutFolder(defaults: defaults, grants: grants.system).reopen() == "/b/folder")
    }

    @Test func nothingLeadsIntoTheFolderOnceTheCopyIsDoneOrGivenUp() throws {
        let defaults = try defaults()
        let grants = Grants()
        let folder = TakeoutFolder(defaults: defaults, grants: grants.system)
        _ = folder.keep(URL(fileURLWithPath: "/a/folder"))
        folder.settle()
        // this run of the app can still show it
        #expect(grants.used == ["/a/folder"])
        grants.used = []
        #expect(TakeoutFolder(defaults: defaults, grants: grants.system).reopen() == "")
        #expect(grants.used.isEmpty)
        _ = folder.keep(URL(fileURLWithPath: "/a/other"))
        folder.forget()
        #expect(grants.used.isEmpty)
        #expect(folder.reopen() == "")
    }
}
