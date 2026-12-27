//
//  MacBrowserManifests.swift
//  URnetwork
//
//  The small file with which a web browser on this Mac finds the app: one for
//  each browser, in the browser's own folder. The sdk says which, where and
//  what is in it (SidecarBrowserManifests). It names this app's program and
//  URnetwork's extension, and nothing of the person's.
//
//  The build from ur.io may write in those folders and does so at each start.
//  The App Store's is let into one only by the person, who picks it once; a
//  bookmark lets it in again later.
//

#if os(macOS)
import AppKit
import SwiftUI
import URnetworkSdk

struct MacBrowserManifest: Identifiable, Equatable {
    let name: String
    /// the browser's own folder, and the file, both under the person's home
    let folder: String
    let path: String
    let content: String

    var id: String { name }

    /// Those of the app's own program.
    static func all() -> [MacBrowserManifest] {
        guard let program = Bundle.main.executablePath, let list = SdkSidecarBrowserManifests(program) else { return [] }
        return sidecarValues(list.len(), { list.get($0) }) {
            MacBrowserManifest(name: $0.name, folder: $0.folder, path: $0.path, content: $0.content)
        }
    }

    /// Writes it where the browser has its folder. False where it hasn't, or
    /// where this app may not write there.
    @discardableResult
    func write(home: URL) -> Bool {
        let file = home.appendingPathComponent(path)
        let folder = file.deletingLastPathComponent()
        // without its parents: a browser that isn't here gets no folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let data = Data(content.utf8)
        if (try? Data(contentsOf: file)) == data {
            return true
        }
        do {
            try data.write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

/// Safe to call from any thread.
final class MacBrowserManifests: @unchecked Sendable {
    static let shared = MacBrowserManifests()

    #if DIRECT_DOWNLOAD
    static let needsPerson = false
    #else
    static let needsPerson = true
    #endif

    private static let key = "sidecar.browser_folders"

    private let defaults: UserDefaults
    private let grants: FolderGrants
    private let home: URL
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard, grants: FolderGrants = .system, home: URL = MacBrowserManifests.personsHome) {
        self.defaults = defaults
        self.grants = grants
        self.home = home
    }

    /// The person's, which a sandboxed app's own isn't.
    static var personsHome: URL {
        guard let entry = getpwuid(getuid()), let folder = entry.pointee.pw_dir else {
            return FileManager.default.homeDirectoryForCurrentUser
        }
        return URL(fileURLWithPath: String(cString: folder), isDirectory: true)
    }

    /// At each start: the app may have moved since, which another file says.
    func write(_ manifests: [MacBrowserManifest] = MacBrowserManifest.all(), needsPerson: Bool = needsPerson) {
        guard needsPerson else {
            manifests.forEach { $0.write(home: home) }
            return
        }
        lock.withLock {
            var kept = bookmarks
            for manifest in manifests {
                guard let bookmark = kept[manifest.name] else { continue }
                guard let (folder, isStale) = try? grants.open(bookmark), isFolder(folder, of: manifest),
                      grants.start(folder) else {
                    // the browser is gone, or its folder moved: it is asked
                    // for again
                    kept[manifest.name] = nil
                    continue
                }
                defer { grants.stop(folder) }
                manifest.write(home: home)
                if isStale, let next = try? grants.make(folder) {
                    kept[manifest.name] = next
                }
            }
            defaults.set(kept, forKey: Self.key)
        }
    }

    /// Whether the person let the app into this browser's folder.
    func isConnected(_ manifest: MacBrowserManifest) -> Bool {
        lock.withLock { bookmarks[manifest.name] != nil }
    }

    func folder(of manifest: MacBrowserManifest) -> URL {
        home.appendingPathComponent(manifest.folder, isDirectory: true)
    }

    /// The person picked `folder` for this browser. False for any other than
    /// the browser's own, and where the file couldn't be written.
    func connect(_ manifest: MacBrowserManifest, folder: URL) -> Bool {
        guard isFolder(folder, of: manifest), grants.start(folder) else { return false }
        defer { grants.stop(folder) }
        guard manifest.write(home: home), let bookmark = try? grants.make(folder) else { return false }
        lock.withLock {
            var kept = bookmarks
            kept[manifest.name] = bookmark
            defaults.set(kept, forKey: Self.key)
        }
        return true
    }

    private var bookmarks: [String: Data] { defaults.dictionary(forKey: Self.key) as? [String: Data] ?? [:] }

    private func isFolder(_ picked: URL, of manifest: MacBrowserManifest) -> Bool {
        PickedFolders.path(of: picked) == PickedFolders.path(of: folder(of: manifest))
    }
}

/// In the App Store's build: a button for each browser that the app isn't let
/// into yet. Nothing where the app needs no one's leave.
struct MacBrowserFolders: View {
    @State private var waiting: [MacBrowserManifest] = []
    @State private var failedName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !waiting.isEmpty {
                KitSection {
                    KitRows(rows: waiting) { manifest in
                        KitRow(
                            title: manifest.name,
                            supporting: failedName == manifest.name ? sidecarText("burner_unavailable") : nil,
                            end: .act(KitAction(label: sidecarText("browser_fill_connect_button")) { connect(manifest) }),
                            isWhole: true
                        )
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear(perform: read)
    }

    private func read() {
        guard MacBrowserManifests.needsPerson else { return }
        waiting = MacBrowserManifest.all().filter { !MacBrowserManifests.shared.isConnected($0) }
    }

    private func connect(_ manifest: MacBrowserManifest) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = MacBrowserManifests.shared.folder(of: manifest)
        panel.message = manifest.name
        panel.prompt = sidecarText("browser_fill_connect_button")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        failedName = MacBrowserManifests.shared.connect(manifest, folder: folder) ? "" : manifest.name
        read()
    }
}
#endif
