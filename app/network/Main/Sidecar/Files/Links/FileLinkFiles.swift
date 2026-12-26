//
//  FileLinkFiles.swift
//  URnetwork
//
//  The files on their way into a link and out of one, each in a folder of its
//  own that only this app reads. The core runs in this app, on a Mac too, and
//  may read a file of the person's only while the system lets the app in: so a
//  link is made of a copy, which goes with its sheet.
//

import Foundation

enum FileLinkFiles {
    private static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("file-links", isDirectory: true)
    /// those of an earlier start go once, before the first of this one
    private static let clean: Void = {
        try? FileManager.default.removeItem(at: folder)
    }()

    /// At the app's start.
    static func cleanUp() {
        _ = clean
    }

    /// Where a file of that name goes, nil for a name that is none.
    static func place(_ name: String) -> URL? {
        cleanUp()
        guard isName(name) else { return nil }
        let own = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        } catch {
            return nil
        }
        return own.appendingPathComponent(name, isDirectory: false)
    }

    static func stage(_ name: String, _ content: Data) -> URL? {
        guard let file = place(name) else { return nil }
        do {
            try content.write(to: file, options: .withoutOverwriting)
            return file
        } catch {
            drop(file)
            return nil
        }
    }

    /// The file, if it is there still, and its folder.
    static func drop(_ file: URL) {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    static func isName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && name.utf8.count <= 255
            && !name.contains { $0 == "/" || $0 == "\0" || $0.isNewline }
    }
}

/// A file that a link is to be made of: copied first, from wherever the person
/// picked it.
@MainActor
final class FileLinkPick: ObservableObject {
    enum State: Equatable {
        case copying
        case ready(URL)
        /// it can't be read
        case failed
    }

    let id = UUID().uuidString
    let name: String
    @Published private(set) var state = State.copying
    private var copier: FileLinkCopier?

    init(picked file: URL) {
        name = file.lastPathComponent
        let copier = FileLinkCopier(file)
        self.copier = copier
        Task { [weak self] in
            let copy = await Task.detached { copier.copy() }.value
            guard let self, self.copier != nil else {
                copy.map(FileLinkFiles.drop)
                return
            }
            self.copier = nil
            self.state = copy.map(State.ready) ?? .failed
        }
    }

    /// `file` is a copy already, and this one's from here on.
    init(copy file: URL) {
        name = file.lastPathComponent
        state = .ready(file)
    }

    /// Its link is made, which has a copy of its own, or its sheet is closed.
    func drop() {
        copier?.stop()
        copier = nil
        if case .ready(let file) = state {
            FileLinkFiles.drop(file)
        }
        state = .failed
    }
}

/// Copied on one thread, and stopped from any.
private final class FileLinkCopier: @unchecked Sendable {
    private let file: URL
    private let coordinator = NSFileCoordinator()

    init(_ file: URL) {
        self.file = file
    }

    /// One that is still coming from the cloud isn't waited for.
    func stop() { coordinator.cancel() }

    /// nil where it couldn't be read.
    func copy() -> URL? {
        // it can be read only inside the scope
        let isScoped = file.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                file.stopAccessingSecurityScopedResource()
            }
        }
        var copy: URL?
        var refusal: NSError?
        // one that is in the cloud comes here first
        coordinator.coordinate(readingItemAt: file, options: .withoutChanges, error: &refusal) { source in
            guard let place = FileLinkFiles.place(file.lastPathComponent) else { return }
            do {
                // on one volume it takes no room and no time, however long
                try FileManager.default.copyItem(at: source, to: place)
                copy = place
            } catch {
                FileLinkFiles.drop(place)
            }
        }
        return copy
    }
}

/// Where the file of a pasted link comes to, until the person said where it
/// goes. It has the same place at every try, so that a next one goes on, and
/// the name that the person gives once it is all there.
@MainActor
final class FileLinkFetch: ObservableObject {
    private static let part = "file"

    private var place: URL?
    /// all of it, under its name
    @Published private(set) var file: URL?

    func target() -> URL? {
        if place == nil {
            place = FileLinkFiles.place(Self.part)
        }
        return place
    }

    /// It is all there. One whose name the system doesn't take keeps the one
    /// it came with.
    func arrived(as name: String) {
        guard let place, file == nil else { return }
        let named = place.deletingLastPathComponent().appendingPathComponent(name, isDirectory: false)
        if named != place, FileLinkFiles.isName(name),
           (try? FileManager.default.moveItem(at: place, to: named)) != nil {
            file = named
        } else {
            file = place
        }
    }

    func drop() {
        if let place {
            FileLinkFiles.drop(place)
        }
        place = nil
        file = nil
    }
}
