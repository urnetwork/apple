//
//  GitTests.swift
//  networkTests
//
//  Git outside URnetwork and unsaved work (DESIGN-UI T78 to T85): what a yes
//  is about, which sheet stands in front, and what becomes of a key that the
//  person brings.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

@MainActor
struct GitTests {
    private let fingerprint = GitScreen.Fingerprint(typeName: "ED25519", text: "SHA256:0000")

    private func screen(_ change: (inout GitScreen) -> Void = { _ in }) -> GitScreen {
        var screen = GitScreen()
        screen.canChange = true
        change(&screen)
        return screen
    }

    private func ask(_ id: String, fingerprint: GitScreen.Fingerprint? = nil) -> GitScreen.Ask {
        .init(id: id, hostName: "git.example", repositoryName: "git.example/a/b", fingerprint: fingerprint)
    }

    // MARK: a yes is of what was shown whole

    @Test func eachYesWaitsForTheEndOfWhatItIsAbout() {
        let asks = GitAskSheet(
            ask: ask(SdkSidecarGitAskHostKey, fingerprint: fingerprint), screen: screen(), controller: nil, onClose: {}
        )
        let removes = GitRemoveSheet(
            title: "", message: "", named: "git.example", stops: ["git.example/a/b"], screen: screen(), onClose: {},
            onRemove: {}
        )
        for yes in [asks.matches(fingerprint), removes.remove] {
            #expect(yes.needsAll)
            #expect(yes.isEnabled)
        }
    }

    @Test func nothingIsAgreedToTwice() {
        let acting = screen { $0.actId = SdkSidecarGitActSaveKey }
        let asks = GitAskSheet(
            ask: ask(SdkSidecarGitAskHostKey, fingerprint: fingerprint), screen: acting, controller: nil, onClose: {}
        )
        #expect(!asks.matches(fingerprint).isEnabled)
    }

    // MARK: one sheet at a time

    @Test func aQuestionStandsBeforeAKeysWayAndThatBeforeWhatWasOpened() {
        let key = GitScreen.Key(id: "k")
        let waiting = ask(SdkSidecarGitAskKey)
        var screen = screen { $0.keys = [key] }
        #expect(GitSheet.shown(in: screen, opened: .person) == .person)
        screen.newKey = key
        #expect(GitSheet.shown(in: screen, opened: .person) == .steps("k"))
        screen.ask = waiting
        #expect(GitSheet.shown(in: screen, opened: .person) == .ask(waiting))
    }

    @Test func aSheetGoesWithWhatItIsAbout() {
        let screen = screen {
            $0.keys = [.init(id: "k")]
            $0.hosts = [.init(id: "git.example")]
            $0.repositories = [.init(id: "git.example/a/b")]
        }
        for (here, gone) in [
            (GitSheet.key("k"), GitSheet.key("x")),
            (.replaceKey("k"), .replaceKey("x")),
            (.removeKey("k"), .removeKey("x")),
            (.host("git.example"), .host("x")),
            (.removeHost("git.example"), .removeHost("x")),
            (.repository("git.example/a/b"), .repository("x")),
            (.repositoryKey("git.example/a/b"), .repositoryKey("x")),
            (.repositoryCloud("git.example/a/b"), .repositoryCloud("x")),
            (.removeRepository("git.example/a/b"), .removeRepository("x")),
        ] {
            #expect(GitSheet.shown(in: screen, opened: here) == here)
            #expect(GitSheet.shown(in: screen, opened: gone) == nil)
        }
        #expect(GitSheet.shown(in: screen, opened: nil) == nil)
    }

    // MARK: words

    @Test func eachRefusalHasItsOwnWords() {
        let ids = [
            SdkSidecarGitRefusedAddress, SdkSidecarGitRefusedAddressNotSsh, SdkSidecarGitRefusedCantRead,
            SdkSidecarGitRefusedDevice, SdkSidecarGitRefusedHostChanged, SdkSidecarGitRefusedHostUnknown,
            SdkSidecarGitRefusedKeyNotPrivate, SdkSidecarGitRefusedKeyPassphrase, SdkSidecarGitRefusedKeyPublic,
            SdkSidecarGitRefusedKeyWaiting, SdkSidecarGitRefusedKeyWeak, SdkSidecarGitRefusedMaxCount,
            SdkSidecarGitRefusedName, SdkSidecarGitRefusedNetwork, SdkSidecarGitRefusedNoKey,
            SdkSidecarGitRefusedNotEnrolled, SdkSidecarGitRefusedNotFound, SdkSidecarGitRefusedOff,
            SdkSidecarGitRefusedOwnConnection, SdkSidecarGitRefusedOwnOff, SdkSidecarGitRefusedPolicyUnread,
            SdkSidecarGitRefusedUnavailable, SdkSidecarGitRefusedUnreachable, SdkSidecarGitRefusedWhichKey,
            SdkSidecarGitRefusedWrongPassphrase,
        ]
        let words = ids.map { GitWords.refusal($0, hostName: "git.example") }
        #expect(Set(words).count == ids.count)
        #expect(!words.contains(GitWords.refusal("one of a newer sdk")))
        #expect(!words.contains(""))
    }

    /// A host whose key changed isn't trusted, and the page says which host
    /// and what it shows.
    @Test func aChangedHostIsNamedWithWhatItShows() {
        let words = GitWords.refusal(SdkSidecarGitRefusedHostChanged, hostName: "git.example", shown: fingerprint)
        #expect(words.contains("git.example"))
        #expect(words.contains("SHA256:0000"))
        #expect(
            GitWords.refusal(SdkSidecarGitRefusedHostChanged) == GitWords.refusal(SdkSidecarGitRefusedHostUnknown)
        )
    }

    @Test func aFormSaysWhatFailedAndClosesOnWhatWasDone() {
        for id in [SdkSidecarGitNoticeRefused, SdkSidecarGitNoticeCheck, SdkSidecarGitNoticeNone] {
            #expect(!GitScreen.Notice(id: id).isDone)
        }
        for id in [
            SdkSidecarGitNoticePersonSaved, SdkSidecarGitNoticePersonNoAddress, SdkSidecarGitNoticeKeySaved,
            SdkSidecarGitNoticeKeyReplaced, SdkSidecarGitNoticeKeyRemoved, SdkSidecarGitNoticeHostAdded,
            SdkSidecarGitNoticeHostIsThere, SdkSidecarGitNoticeHostRemoved, SdkSidecarGitNoticeRepositoryAdded,
            SdkSidecarGitNoticeRepositoryKey, SdkSidecarGitNoticeRepositoryRemoved,
        ] {
            #expect(GitScreen.Notice(id: id).isDone)
        }
    }

    @Test func aKeyIsCalledWhatThePersonCallsItElseItsKind() {
        #expect(GitWords.name(.init(id: "k", name: "work", fingerprint: fingerprint)).contains("work"))
        #expect(GitWords.name(.init(id: "k", fingerprint: fingerprint)) == "ED25519")
        #expect(!GitWords.name(.init(id: "k")).isEmpty)
    }

    /// What the sdk knows is of the address it offered, and of no other.
    @Test func anotherAddressIsNotSaidToBeFree() {
        let screen = screen {
            $0.suggested = .init(name: "", email: "someone@mail.example")
            $0.addressId = SdkSidecarGitAddressFree
        }
        #expect(GitPersonSheet.addressId(of: " Someone@Mail.example ", in: screen) == SdkSidecarGitAddressFree)
        #expect(GitPersonSheet.addressId(of: "other@mail.example", in: screen) == SdkSidecarGitAddressUnknown)
        #expect(GitPersonSheet.addressId(of: "", in: self.screen()) == SdkSidecarGitAddressUnknown)
    }

    // MARK: a private key

    @Test func aPickedKeyIsOverwrittenByTheNextAndAsTheFormCloses() {
        let form = GitKeyForm(name: "")
        #expect(form.canSend)
        form.isBringing = true
        #expect(!form.canSend)

        let first = PrivateBytes("first")
        let second = PrivateBytes("second")
        form.take(GitBroughtKey(name: "a", bytes: first))
        #expect(form.canSend)
        form.take(GitBroughtKey(name: "b", bytes: second))
        #expect(first.count == 0)
        #expect(second.count == 6)

        form.passphrase.text = "zeros"
        form.clear()
        #expect(second.count == 0)
        #expect(form.passphrase.text.isEmpty)
        #expect(!form.canSend)
        #expect(!form.isUnreadable)
    }

    /// The controller overwrites what it is given, and a wrong passphrase
    /// needs the key once more.
    @Test func theFormKeepsItsKeyForAnotherTry() {
        let form = GitKeyForm(name: "")
        form.isBringing = true
        let key = PrivateBytes("key")
        form.take(GitBroughtKey(name: "a", bytes: key))
        form.send(replacing: "", nil)
        #expect(key.count == 3)
        #expect(form.canSend)
    }

    @Test func whatCantBeAKeyIsSaid() {
        let form = GitKeyForm(name: "")
        form.isBringing = true
        form.take(nil)
        #expect(form.isUnreadable)
        #expect(!form.canSend)
    }

    @Test func aCopyIsAnotherMemory() {
        let bytes = PrivateBytes("abc")
        let copy = bytes.copy()
        copy.clear()
        #expect(String(decoding: bytes.data, as: UTF8.self) == "abc")
        #expect(PrivateBytes("").copy().count == 0)
    }

    @Test func aFileIsReadWholeOrNotAtAll() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("key")

        try Data(repeating: 48, count: 8).write(to: file)
        #expect(PrivateBytes(file: file, most: 8)?.data == Data(repeating: 48, count: 8))
        #expect(PrivateBytes(file: file, most: 7) == nil)
        try Data().write(to: file)
        #expect(PrivateBytes(file: file, most: 8) == nil)
        #expect(PrivateBytes(file: folder, most: 8) == nil)
        #expect(PrivateBytes(file: folder.appendingPathComponent("none"), most: 8) == nil)
    }
}

struct KeptTests {
    private let folder = KeptScreen.Folder(
        id: "f", name: "notes", isUnread: true,
        repositories: [
            .init(id: ".", name: "git.example/a/b", commitCount: 3, fileCount: 2, wayId: SdkSidecarKeptPushes),
            .init(id: "x", wayId: SdkSidecarKeptStays),
        ]
    )

    @Test @MainActor func eachYesWaitsForTheEndOfWhatItIsAbout() {
        let deletes = KeptDeleteSheet(folder: folder, screen: KeptScreen(), onClose: {}, onDelete: {})
        #expect(deletes.delete.needsAll)
        #expect(deletes.delete.isDanger)
        #expect(deletes.delete.isEnabled)
        var acting = KeptScreen()
        acting.actId = SdkSidecarKeptActDelete
        #expect(!KeptDeleteSheet(folder: folder, screen: acting, onClose: {}, onDelete: {}).delete.isEnabled)
    }

    /// Each repository that goes is named, and that there may be more.
    @Test func aDeleteNamesAllThatGoes() {
        let lost = KeptWords.lost(folder)
        #expect(lost.count == 4)
        #expect(lost[0].contains("notes"))
        #expect(lost[1].contains("git.example/a/b"))
        #expect(lost[1].contains("3"))
        #expect(lost[1].contains("2"))
        #expect(!lost.contains(""))
    }

    @Test func aWayThatIsNotKnownPromisesNothing() {
        #expect(KeptWords.way("of a newer sdk") == KeptWords.way(SdkSidecarKeptStays))
        #expect(KeptWords.way(SdkSidecarKeptSaves) != KeptWords.way(SdkSidecarKeptStays))
        #expect(!KeptScreen.Repository(id: ".", wayId: "of a newer sdk").canPush)
    }

    @Test func eachRefusalHasItsOwnWords() {
        let ids = [
            SdkSidecarKeptRefusedBusy, SdkSidecarKeptRefusedNotListed, SdkSidecarKeptRefusedNothing,
            SdkSidecarKeptRefusedChanged, SdkSidecarKeptRefusedHost, SdkSidecarKeptRefusedUncertain,
            // a git host's own
            SdkSidecarGitRefusedUnreachable, SdkSidecarGitRefusedNoKey,
        ]
        let words = ids.map(KeptWords.refusal)
        #expect(Set(words).count == ids.count)
        #expect(!words.contains(KeptWords.refusal("of a newer sdk")))
    }

    /// Nobody could tell isn't none.
    @Test func leftOpenHasARowWhereThereIsAnyOrNobodyCouldTell() {
        var screen = KeptScreen()
        #expect(!screen.isWaiting)
        screen.count = 1
        #expect(screen.isWaiting)
        screen.count = 0
        screen.shown = KitShown(body: .failed)
        #expect(screen.isWaiting)
        screen.shown = KitShown(body: .unavailable)
        #expect(!screen.isWaiting)
    }
}
