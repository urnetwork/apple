//
//  TakeoutTests.swift
//  networkTests
//

import Foundation
import LocalAuthentication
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

    /// A computer that can't ask for its unlock says so once a folder is picked.
    @Test func theFolderIsNotAskedForAgainWhereOnlyTheWordWasMissing() {
        var screen = TakeoutScreen()
        screen.askedWord = "copy"
        #expect(!screen.goesOnWithWord)
        screen.place = "/a/folder"
        #expect(!screen.goesOnWithWord)
        screen.canBegin = true
        #expect(screen.goesOnWithWord)
        screen.askedWord = ""
        #expect(!screen.goesOnWithWord)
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

    /// Whoever deletes their account after it must not take it for whole.
    @Test func aCopyThatIsNotWholeNeverSaysThatItIsReady() {
        var screen = TakeoutScreen()
        screen.stateId = SdkSidecarTakeoutStateDone
        screen.done = TakeoutScreen.Done()
        #expect(TakeoutWords.done(screen) == sidecarText("takeout_done"))
        #expect(TakeoutWords.more(screen) == nil)
        screen.missingCount = 3
        #expect(TakeoutWords.done(screen) == sidecarText("takeout_missing_done"))
        #expect(TakeoutWords.row(screen) == sidecarText("takeout_missing_done"))
        #expect(TakeoutWords.more(screen) == sidecarText("takeout_missing_more", Int64(3)))
        // the lines name what they can, one that a newer sdk names too
        screen.missing = [
            .init(partId: "mail"), .init(partId: "a newer part", name: "Plans"), .init(partId: "a newer part"),
        ]
        #expect(screen.missing.map(TakeoutWords.missing) == [sidecarText("takeout_part_mail"), sidecarName("Plans"), nil])
        #expect(TakeoutWords.more(screen) == sidecarText("takeout_missing_more", Int64(1)))
        #expect(TakeoutWords.missing(.init(partId: "repositories", name: "site"))
            == sidecarText("takeout_missing_named", sidecarText("takeout_part_repositories"), sidecarName("site")))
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
        let first = TakeoutFolder(defaults: defaults, grants: grants.system)
        #expect(first.offer(URL(fileURLWithPath: "/a/folder")).path == "/a/folder")
        first.accept()
        grants.used = []
        // the app starts again
        let folder = TakeoutFolder(defaults: defaults, grants: grants.system)
        #expect(folder.isKept)
        #expect(folder.reopen() == TakeoutFolder.Place())
        #expect(grants.used == ["/a/folder"])
        folder.forget()
        #expect(grants.used.isEmpty)
        #expect(!folder.isKept)
        // it was moved meanwhile
        let next = TakeoutFolder(defaults: defaults, grants: grants.system)
        _ = next.offer(URL(fileURLWithPath: "/a/folder"))
        next.accept()
        grants.place = "/b/folder"
        #expect(TakeoutFolder(defaults: defaults, grants: grants.system).reopen().path == "/b/folder")
    }

    /// The core may say that the picked folder is another one: the way back to
    /// the copy's own stays until a copy runs in the new one.
    @Test func aWrongFolderTakesNothingFromTheRightOne() throws {
        let defaults = try defaults()
        let grants = Grants()
        let folder = TakeoutFolder(defaults: defaults, grants: grants.system)
        _ = folder.offer(URL(fileURLWithPath: "/a/folder"))
        TakeoutWatch.look(at: SdkSidecarTakeoutStateRunning, in: folder)
        _ = folder.offer(URL(fileURLWithPath: "/a/wrong"))
        TakeoutWatch.look(at: SdkSidecarTakeoutStateStopped, in: folder)
        #expect(Set(grants.used) == ["/a/folder", "/a/wrong"])
        #expect(folder.reopen() == TakeoutFolder.Place())
        #expect(grants.used == ["/a/folder"])
        // and after the app was closed
        grants.used = []
        #expect(TakeoutFolder(defaults: defaults, grants: grants.system).reopen() == TakeoutFolder.Place())
        #expect(grants.used == ["/a/folder"])
    }

    @Test func aFolderThatNoCopyRanInIsNotKept() throws {
        let defaults = try defaults()
        let grants = Grants()
        _ = TakeoutFolder(defaults: defaults, grants: grants.system).offer(URL(fileURLWithPath: "/a/folder"))
        grants.used = []
        #expect(TakeoutFolder(defaults: defaults, grants: grants.system).reopen() == TakeoutFolder.Place())
        #expect(grants.used.isEmpty)
    }

    // MARK: the device's unlock

    /// Only a device without a passcode may do with a typed word.
    @Test func onlyAMissingPasscodeCountsAsNoUnlock() {
        func failed(_ code: LAError.Code) -> NSError { NSError(domain: LAError.errorDomain, code: code.rawValue) }
        #expect(DeviceUnlock.isMissing(canAsk: false, error: failed(.passcodeNotSet)))
        #expect(!DeviceUnlock.isMissing(canAsk: true, error: nil))
        #expect(!DeviceUnlock.isMissing(canAsk: false, error: nil))
        for code in [LAError.Code.biometryLockout, .notInteractive, .systemCancel, .authenticationFailed] {
            #expect(!DeviceUnlock.isMissing(canAsk: false, error: failed(code)))
        }
    }

    @Test func nothingLeadsIntoTheFolderOnceTheCopyIsDoneOrGivenUp() throws {
        let defaults = try defaults()
        let grants = Grants()
        let folder = TakeoutFolder(defaults: defaults, grants: grants.system)
        _ = folder.offer(URL(fileURLWithPath: "/a/folder"))
        folder.accept()
        #expect(TakeoutWatch.look(at: SdkSidecarTakeoutStateDone, in: folder))
        // this run of the app can still show it
        #expect(grants.used == ["/a/folder"])
        grants.used = []
        #expect(TakeoutFolder(defaults: defaults, grants: grants.system).reopen() == TakeoutFolder.Place())
        #expect(grants.used.isEmpty)
        _ = folder.offer(URL(fileURLWithPath: "/a/other"))
        folder.accept()
        folder.forget()
        #expect(grants.used.isEmpty)
        #expect(folder.reopen() == TakeoutFolder.Place())
    }
}
