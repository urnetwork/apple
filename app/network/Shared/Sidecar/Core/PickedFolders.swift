//
//  PickedFolders.swift
//  URnetwork
//
//  The folders the person picked for their agents on this Mac (Settings,
//  Agents). macOS lets a sandboxed app into a folder that the person picks,
//  until the app quits; a security-scoped bookmark lets it in again later.
//  The sidecar knows a folder by its path alone, so this keeps the bookmarks,
//  and opens them before the sidecar does. The same in both Mac builds.
//

#if os(macOS)
import Foundation

/// How a bookmark is made and opened, so a test can stand in for macOS.
struct FolderGrants {
    var make: (URL) throws -> Data
    /// the folder, and whether macOS asks for a new bookmark
    var open: (Data) throws -> (folder: URL, isStale: Bool)
    var start: (URL) -> Bool
    var stop: (URL) -> Void

    static let system = FolderGrants(
        make: { try $0.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) },
        open: { data in
            var isStale = false
            // never asks the person, nor mounts a disk that isn't there
            let folder = try URL(
                resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                relativeTo: nil, bookmarkDataIsStale: &isStale
            )
            return (folder, isStale)
        },
        start: { $0.startAccessingSecurityScopedResource() },
        stop: { $0.stopAccessingSecurityScopedResource() }
    )
}

/// Safe to call from any thread.
final class PickedFolders: @unchecked Sendable {
    static let shared = PickedFolders()

    private let defaults: UserDefaults
    private let grants: FolderGrants
    private let lock = NSLock()
    private var networkId: String?
    /// what the app is in now, by the path the sidecar has
    private var held: [String: URL] = [:]
    /// picked since the app started, and not listed by the sidecar yet
    private var asked: Set<String> = []

    init(defaults: UserDefaults = .standard, grants: FolderGrants = .system) {
        self.defaults = defaults
        self.grants = grants
    }

    /// The folders of one network's person, nil signed out: those of the one
    /// before are closed first. Asked again, it opens what it couldn't yet,
    /// such as a folder on a disk that has been connected since.
    func open(networkId next: String?) {
        lock.withLock {
            if next != networkId {
                held.values.forEach(grants.stop)
                held = [:]
                asked = []
                networkId = next
            }
            openMissing()
        }
    }

    func reopen() {
        lock.withLock { openMissing() }
    }

    /// Keeps a folder that the person has just picked, and answers the path
    /// the sidecar knows it by.
    @discardableResult
    func keep(_ folder: URL) -> String {
        let path = Self.path(of: folder)
        lock.withLock {
            if held[path] == nil, grants.start(folder) {
                held[path] = folder
            }
            asked.insert(path)
            do {
                store(try grants.make(folder), for: path)
            } catch {
                print("[PickedFolders]usable until the app quits: \(error.localizedDescription)")
            }
        }
        return path
    }

    /// The sidecar's whole list, as just read: a folder that is no longer in
    /// it is closed and forgotten.
    func keepOnly(_ listed: [String]) {
        lock.withLock {
            asked.subtract(listed)
            let wanted = asked.union(listed)
            for path in Set(stored.keys).union(held.keys).subtracting(wanted) {
                held.removeValue(forKey: path).map(grants.stop)
                store(nil, for: path)
            }
        }
    }

    /// This Mac has left the network: nothing of its folders stays, nor where
    /// they were.
    func forget() {
        lock.withLock {
            held.values.forEach(grants.stop)
            held = [:]
            asked = []
            if let key {
                defaults.removeObject(forKey: key)
            }
        }
    }

    /// The same for a network that was deleted, whoever is signed in now.
    func forget(networkId gone: String) {
        guard !gone.isEmpty else { return }
        lock.withLock {
            if gone == networkId {
                held.values.forEach(grants.stop)
                held = [:]
                asked = []
            }
            defaults.removeObject(forKey: Self.key(of: gone))
        }
    }

    /// The same for every network that was signed in to on this Mac.
    func forgetAll() {
        lock.withLock {
            held.values.forEach(grants.stop)
            held = [:]
            asked = []
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.keyPrefix) {
                defaults.removeObject(forKey: key)
            }
        }
    }

    // MARK: with the lock held

    private func openMissing() {
        for (path, bookmark) in stored where held[path] == nil {
            guard let (folder, isStale) = try? grants.open(bookmark), grants.start(folder) else { continue }
            guard Self.path(of: folder) == path else {
                // moved: the sidecar looks for it where it was
                grants.stop(folder)
                continue
            }
            held[path] = folder
            if isStale, let next = try? grants.make(folder) {
                store(next, for: path)
            }
        }
    }

    private var key: String? { networkId.map(Self.key(of:)) }

    private static let keyPrefix = "sidecar.folders."
    private static func key(of networkId: String) -> String { keyPrefix + networkId }

    private var stored: [String: Data] {
        key.flatMap { defaults.dictionary(forKey: $0) as? [String: Data] } ?? [:]
    }

    private func store(_ bookmark: Data?, for path: String) {
        guard let key else { return }
        var next = stored
        next[path] = bookmark
        if next.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(next, forKey: key)
        }
    }

    /// With every link resolved, as the sidecar has it. Foundation's own way
    /// leaves out /private.
    static func path(of folder: URL) -> String {
        guard let resolved = realpath(folder.path, nil) else { return folder.path }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
#endif
