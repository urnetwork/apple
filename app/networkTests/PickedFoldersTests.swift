//
//  PickedFoldersTests.swift
//  networkTests
//

#if os(macOS)
import Foundation
import Testing
@testable import URnetwork

/// The folders a person picked for their agents, over quits of the app and
/// changes of the network, with a stand-in for macOS's bookmarks.
final class PickedFoldersTests {

    /// macOS: a bookmark is the folder's path, and says who is let in.
    private final class Grants {
        /// where a folder is now, by where it was as it was picked
        var moved: [String: URL] = [:]
        var gone: Set<String> = []
        var stale: Set<String> = []
        private(set) var made = 0
        private(set) var inside: [String] = []

        var system: FolderGrants {
            FolderGrants(
                make: { [unowned self] in
                    made += 1
                    return Data($0.path.utf8)
                },
                open: { [unowned self] data in
                    let path = String(decoding: data, as: UTF8.self)
                    if gone.contains(path) {
                        throw CocoaError(.fileNoSuchFile)
                    }
                    return (moved[path] ?? URL(filePath: path), stale.contains(path))
                },
                start: { [unowned self] in
                    inside.append($0.path)
                    return true
                },
                stop: { [unowned self] folder in
                    if let index = inside.firstIndex(of: folder.path) {
                        inside.remove(at: index)
                    }
                }
            )
        }
    }

    private let suite = "PickedFoldersTests.\(UUID().uuidString)"
    private let root = FileManager.default.temporaryDirectory.appending(path: "folders-\(UUID().uuidString)")
    private let grants = Grants()

    deinit {
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    /// The app from one start to its end.
    private func start(_ networkId: String? = "one") throws -> PickedFolders {
        let folders = PickedFolders(defaults: try #require(UserDefaults(suiteName: suite)), grants: grants.system)
        folders.open(networkId: networkId)
        return folders
    }

    private func folder(_ name: String) throws -> URL {
        let folder = root.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return URL(filePath: PickedFolders.path(of: folder))
    }

    @Test func aPickedFolderIsOpenAgainAtTheNextStart() throws {
        let work = try folder("work")
        #expect(try start().keep(work) == work.path)
        #expect(grants.inside == [work.path])
        // a new process holds nothing until it opens the bookmark
        grants.system.stop(work)
        _ = try start()
        #expect(grants.inside == [work.path])
    }

    /// The sidecar knows a folder by its path with every link resolved.
    @Test func itAnswersThePathTheSidecarHas() throws {
        let work = try folder("work")
        let link = root.appending(path: "link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: work)
        #expect(try start().keep(link) == work.path)
    }

    @Test func aFolderTheSidecarNoLongerListsIsClosedAndForgotten() throws {
        let (work, notes) = (try folder("work"), try folder("notes"))
        let folders = try start()
        folders.keep(work)
        folders.keep(notes)
        folders.keepOnly([work.path, notes.path])
        folders.keepOnly([notes.path])
        #expect(grants.inside == [notes.path])
        grants.system.stop(notes)
        _ = try start()
        #expect(grants.inside == [notes.path])
    }

    /// A network that was deleted elsewhere is erased while somebody else, or
    /// nobody, is signed in: only its own folders go.
    @Test func aDeletedNetworksFoldersAreForgottenByItsId() throws {
        let (work, notes) = (try folder("work"), try folder("notes"))
        try start("gone").keep(work)
        let folders = try start("kept")
        folders.keep(notes)
        folders.forget(networkId: "gone")
        folders.forget(networkId: "")
        #expect(grants.inside.contains(notes.path))
        [work, notes].forEach(grants.system.stop)
        _ = try start("gone")
        #expect(grants.inside.isEmpty)
        _ = try start("kept")
        #expect(grants.inside == [notes.path])
    }

    /// The person at a signed-out Mac erased all that earlier sign-ins left.
    @Test func everyNetworksFoldersAreForgottenTogether() throws {
        let (work, notes) = (try folder("work"), try folder("notes"))
        try start("one").keep(work)
        let folders = try start("two")
        folders.keep(notes)
        folders.forgetAll()
        [work, notes].forEach(grants.system.stop)
        for networkId in ["one", "two"] {
            _ = try start(networkId)
            #expect(grants.inside.isEmpty)
        }
    }

    /// They erased one network, and left the other out.
    @MainActor @Test func aNetworkLeftOutOfTheEraseKeepsItsFolders() throws {
        let (work, notes) = (try folder("work"), try folder("notes"))
        try start("one").keep(work)
        try start("two").keep(notes)
        LeftBehind.forgetFolders(
            LeftDataScreen(networks: [
                LeftDataScreen.Network(id: "1", networkId: "one"),
                LeftDataScreen.Network(id: "2", networkId: "two", isChosen: false),
            ]),
            in: try start(nil)
        )
        [work, notes].forEach(grants.system.stop)
        _ = try start("one")
        #expect(grants.inside.isEmpty)
        _ = try start("two")
        #expect(grants.inside == [notes.path])
    }

    /// The list is read again before the sidecar has taken the new folder.
    @Test func aFolderJustPickedOutlivesAListWithoutIt() throws {
        let work = try folder("work")
        let folders = try start()
        folders.keep(work)
        folders.keepOnly([])
        #expect(grants.inside == [work.path])
    }

    @Test func aDiskThatComesBackIsOpenedThen() throws {
        let disk = try folder("disk")
        try start().keep(disk)
        grants.system.stop(disk)
        grants.gone = [disk.path]
        let folders = try start()
        #expect(grants.inside.isEmpty)
        grants.gone = []
        folders.reopen()
        folders.reopen()
        #expect(grants.inside == [disk.path])
    }

    /// The sidecar looks for it where it was, so the app stays out of it.
    @Test func aFolderThatMovedStaysClosed() throws {
        let (work, elsewhere) = (try folder("work"), try folder("elsewhere"))
        try start().keep(work)
        grants.system.stop(work)
        grants.moved = [work.path: elsewhere]
        _ = try start()
        #expect(grants.inside.isEmpty)
    }

    @Test func aStaleBookmarkIsMadeAgain() throws {
        let work = try folder("work")
        try start().keep(work)
        grants.system.stop(work)
        grants.stale = [work.path]
        _ = try start()
        #expect(grants.made == 2)
    }

    @Test func anotherNetworkHasItsOwn() throws {
        let (work, theirs) = (try folder("work"), try folder("theirs"))
        let folders = try start()
        folders.keep(work)
        folders.open(networkId: "two")
        #expect(grants.inside.isEmpty)
        folders.keep(theirs)
        folders.open(networkId: "one")
        #expect(grants.inside == [work.path])
        folders.open(networkId: nil)
        #expect(grants.inside.isEmpty)
    }

    /// Nothing is left of a network that this Mac has left, of the others all.
    @Test func leavingTheNetworkForgetsItsFolders() throws {
        let (work, theirs) = (try folder("work"), try folder("theirs"))
        let folders = try start("two")
        folders.keep(theirs)
        folders.open(networkId: "one")
        folders.keep(work)
        folders.forget()
        #expect(grants.inside.isEmpty)
        let left = UserDefaults().persistentDomain(forName: suite) ?? [:]
        #expect(Array(left.keys) == ["sidecar.folders.two"])
        folders.open(networkId: "one")
        #expect(grants.inside.isEmpty)
    }
}
#endif
