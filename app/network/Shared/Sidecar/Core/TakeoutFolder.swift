//
//  TakeoutFolder.swift
//  URnetwork
//
//  The folder that the person's copy of everything goes into (Account >
//  Storage > Take everything out). The system lets this app into a folder of
//  the person's only while it says that it uses it, and after the app was
//  closed only by a bookmark, which a copy that stopped needs to go on. It is
//  kept from when the copy runs there until it is done or given up. What the
//  folder is called goes into no log.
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

    /// How the core is told of a folder.
    struct Place: Equatable {
        /// "" for where the copy is already
        var path = ""
        /// as the system shows it, "" where the path says it
        var name = ""
    }

    private static let bookmarkKey = "sidecar.takeout.folder"
    private static let pathKey = "sidecar.takeout.path"

    private let defaults: UserDefaults
    private let grants: TakeoutGrants
    private let lock = NSLock()
    /// the one that the copy is in
    private var held: URL?
    /// the one that was just picked, until a copy runs in it, and whether the app
    /// says that it uses it: one of the app's own needs no such word
    private var offered: (folder: URL, isUsed: Bool)?

    init(defaults: UserDefaults = .standard, grants: TakeoutGrants = .system) {
        self.defaults = defaults
        self.grants = grants
    }

    /// A copy has its folder, from this run of the app or one before.
    var isKept: Bool {
        lock.withLock { defaults.data(forKey: Self.bookmarkKey) != nil }
    }

    /// Lets the app into the folder that the person has just picked. The one of
    /// the copy so far stays until the core has taken this one: it can be the
    /// wrong one.
    func offer(_ folder: URL) -> Place {
        lock.withLock {
            let isUsed = grants.start(folder)
            dropOffered()
            offered = (folder, isUsed)
        }
        return Self.place(folder)
    }

    /// A copy runs in the one that was picked last.
    func accept() {
        lock.withLock {
            guard let folder = takeOffered() else { return }
            store(folder)
        }
    }

    /// Lets the app into the copy's folder again. An empty place where it is
    /// where it was, or can't be opened, which the core then says; else where it
    /// is now.
    func reopen() -> Place {
        lock.withLock {
            dropOffered()
            guard held == nil, let bookmark = defaults.data(forKey: Self.bookmarkKey), let folder = grants.open(bookmark)
            else { return Place() }
            let last = defaults.string(forKey: Self.pathKey)
            held = grants.start(folder) ? folder : nil
            store(folder)
            return folder.path == last ? Place() : Self.place(folder)
        }
    }

    /// The copy is done: nothing leads into the folder after this run of the
    /// app, which can still show it.
    func settle() {
        lock.withLock {
            _ = takeOffered()
            store(nil)
        }
    }

    /// The copy is given up or put away, or the person has left.
    func forget() {
        lock.withLock {
            store(nil)
            dropOffered()
            held.map(grants.stop)
            held = nil
        }
    }

    private static func place(_ folder: URL) -> Place {
        #if os(macOS)
        return Place(path: folder.path)
        #else
        return Place(path: folder.path, name: FileManager.default.displayName(atPath: folder.path))
        #endif
    }

    // MARK: with the lock held

    /// The copy is in the offered one from now on.
    private func takeOffered() -> URL? {
        guard let offered else { return nil }
        held.map(grants.stop)
        held = offered.isUsed ? offered.folder : nil
        self.offered = nil
        return offered.folder
    }

    private func dropOffered() {
        if let offered, offered.isUsed {
            grants.stop(offered.folder)
        }
        offered = nil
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
