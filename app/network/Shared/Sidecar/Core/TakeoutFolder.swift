//
//  TakeoutFolder.swift
//  URnetwork
//
//  The folder that the person's copy of everything goes into (Account >
//  Storage > Take everything out). The system lets this app into a folder of
//  the person's only while it says that it uses it, and after the app was
//  closed only by a bookmark, which a copy that stopped needs to go on. It is
//  kept until the copy is done or given up. What the folder is called goes
//  into no log.
//

import Foundation

/// How a bookmark is made and opened, so a test can stand in for the system.
struct TakeoutGrants {
    var make: (URL) -> Data?
    var open: (Data) -> URL?
    var start: (URL) -> Bool
    var stop: (URL) -> Void

    #if os(macOS)
    private static let making: URL.BookmarkCreationOptions = [.withSecurityScope]
    // never asks the person, nor mounts a disk that isn't there
    private static let opening: URL.BookmarkResolutionOptions = [.withSecurityScope, .withoutUI, .withoutMounting]
    #else
    private static let making: URL.BookmarkCreationOptions = []
    private static let opening: URL.BookmarkResolutionOptions = [.withoutUI]
    #endif

    static let system = TakeoutGrants(
        make: { try? $0.bookmarkData(options: making, includingResourceValuesForKeys: nil, relativeTo: nil) },
        open: { data in
            var isStale = false
            return try? URL(resolvingBookmarkData: data, options: opening, relativeTo: nil, bookmarkDataIsStale: &isStale)
        },
        start: { $0.startAccessingSecurityScopedResource() },
        stop: { $0.stopAccessingSecurityScopedResource() }
    )
}

/// Safe to call from any thread.
final class TakeoutFolder: @unchecked Sendable {
    static let shared = TakeoutFolder()

    private static let bookmarkKey = "sidecar.takeout.folder"
    private static let pathKey = "sidecar.takeout.path"

    private let defaults: UserDefaults
    private let grants: TakeoutGrants
    private let lock = NSLock()
    private var held: URL?

    init(defaults: UserDefaults = .standard, grants: TakeoutGrants = .system) {
        self.defaults = defaults
        self.grants = grants
    }

    /// Keeps the folder that the person has just picked in place of the last
    /// one, and answers the path that the core knows it by.
    func keep(_ folder: URL) -> String {
        lock.withLock {
            hold(folder)
            store(folder)
        }
        return folder.path
    }

    /// Lets the app into it again. "" where it is where it was, or can't be
    /// opened, which the core then says; else where it is now.
    func reopen() -> String {
        lock.withLock {
            guard held == nil, let bookmark = defaults.data(forKey: Self.bookmarkKey), let folder = grants.open(bookmark)
            else { return "" }
            let last = defaults.string(forKey: Self.pathKey)
            hold(folder)
            store(folder)
            return folder.path == last ? "" : folder.path
        }
    }

    /// The copy is done: nothing leads into the folder after this run of the
    /// app, which can still show it.
    func settle() {
        lock.withLock { store(nil) }
    }

    /// The copy is given up or put away, or the person has left.
    func forget() {
        lock.withLock {
            store(nil)
            held.map(grants.stop)
            held = nil
        }
    }

    // MARK: with the lock held

    private func hold(_ folder: URL) {
        let isHeld = grants.start(folder)
        held.map(grants.stop)
        held = isHeld ? folder : nil
    }

    private func store(_ folder: URL?) {
        if let folder, let bookmark = grants.make(folder) {
            defaults.set(bookmark, forKey: Self.bookmarkKey)
            defaults.set(folder.path, forKey: Self.pathKey)
        } else {
            defaults.removeObject(forKey: Self.bookmarkKey)
            defaults.removeObject(forKey: Self.pathKey)
        }
    }
}
