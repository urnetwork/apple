//
//  GivenFolderFiles.swift
//  URnetwork
//
//  The folders of an iPhone or iPad, and of the apps and clouds in its Files,
//  that the person gave to their agents (the sdk's sidecar_given_folders.go).
//  The core says which folder and which file. This opens the folder by its
//  security-scoped bookmark, asks iOS's file coordination for each file, so
//  that a cloud brings it and no other app writes it meanwhile, and touches
//  nothing outside the folder: a link in a path is never followed.
//

#if os(iOS)
import Foundation
@preconcurrency import URnetworkSdk

/// How a bookmark is made and opened, so a test can stand in for iOS.
struct GivenFolderGrants {
    var make: (URL) throws -> Data
    /// the folder, and whether iOS asks for a new bookmark
    var open: (Data) throws -> (folder: URL, isStale: Bool)
    var start: (URL) -> Bool
    var stop: (URL) -> Void

    static let system = GivenFolderGrants(
        make: { try $0.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) },
        open: { data in
            var isStale = false
            let folder = try URL(
                resolvingBookmarkData: data, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &isStale
            )
            return (folder, isStale)
        },
        start: { $0.startAccessingSecurityScopedResource() },
        stop: { $0.stopAccessingSecurityScopedResource() }
    )
}

/// Called on the sdk's threads, any number at a time.
final class GivenFolderFiles: NSObject, SdkSidecarGivenFolderHostProtocol, @unchecked Sendable {
    /// What went wrong, an SdkSidecarGivenFolderError*.
    private struct Refused: Error {
        let id: String
    }

    /// a cloud that doesn't answer is given up a little before the core does
    private static let coordinationSeconds: TimeInterval = 110

    private let grants: GivenFolderGrants

    init(grants: GivenFolderGrants = .system) {
        self.grants = grants
    }

    func checkFolder(_ bookmark: Data?) -> SdkSidecarGivenFolderCheck? {
        let check = SdkNewSidecarGivenFolderCheck()
        check?.errorId = inFolder(bookmark) { folder, isStale in
            guard try kind(of: folder) == S_IFDIR else { throw Refused(id: SdkSidecarGivenFolderErrorGone) }
            if isStale {
                check?.bookmark = try? grants.make(folder)
            }
            check?.name = (try? folder.resourceValues(forKeys: [.localizedNameKey]))?.localizedName ?? folder.lastPathComponent
        }
        if check?.errorId == SdkSidecarGivenFolderErrorNoFile {
            check?.errorId = SdkSidecarGivenFolderErrorGone
        }
        return check
    }

    func listFolder(_ bookmark: Data?, directory: String?) -> SdkSidecarGivenFolderFiles? {
        let files = SdkNewSidecarGivenFolderFiles()
        files?.errorId = inFolder(bookmark) { folder, _ in
            let place = try place(directory ?? "", in: folder)
            try reading(place) {
                guard try kind(of: place) == S_IFDIR else { throw Refused(id: SdkSidecarGivenFolderErrorNoFile) }
                let keys: Set<URLResourceKey> = [
                    .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey,
                ]
                for entry in try FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: Array(keys)) {
                    guard let values = try? entry.resourceValues(forKeys: keys), values.isSymbolicLink != true else { continue }
                    if values.isDirectory == true {
                        files?.addFolder(entry.lastPathComponent)
                    } else if values.isRegularFile == true {
                        let changedAt = values.contentModificationDate?.timeIntervalSince1970 ?? 0
                        files?.addFile(
                            Self.nameInCloud(entry.lastPathComponent), byteCount: Int64(values.fileSize ?? 0),
                            modifiedMillis: Int64(changedAt * 1000)
                        )
                    }
                }
            }
        }
        return files
    }

    func openFile(_ bookmark: Data?, path: String?) -> SdkSidecarGivenFolderFile? {
        let file = SdkNewSidecarGivenFolderFile()
        file?.errorId = inFolder(bookmark) { folder, _ in
            let place = try place(path ?? "", in: folder)
            try reading(place) {
                // one that is no plain file, such as a pipe, never holds this up
                let descriptor = open(place.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
                guard 0 <= descriptor else { throw Self.refused(errno) }
                var status = stat()
                guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG,
                      Self.isInside(descriptor, folder)
                else {
                    close(descriptor)
                    throw Refused(id: SdkSidecarGivenFolderErrorNoFile)
                }
                // the sdk closes it
                file?.descriptor = descriptor
            }
        }
        return file
    }

    /// The bytes go to a file of their own first, which then takes the place in
    /// one step: a file is never half written.
    func writeFile(_ bookmark: Data?, path: String?, data: Data?, replaces: Bool) -> String {
        inFolder(bookmark) { folder, _ in
            let place = try place(path ?? "", in: folder)
            try writing(place, replaces ? .forReplacing : []) {
                let there = try? kind(of: place)
                if replaces {
                    guard there == S_IFREG else { throw Refused(id: SdkSidecarGivenFolderErrorNoFile) }
                } else {
                    guard there == nil else { throw Refused(id: SdkSidecarGivenFolderErrorExists) }
                    try FileManager.default.createDirectory(
                        at: place.deletingLastPathComponent(), withIntermediateDirectories: true
                    )
                }
                let part = place.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).part")
                do {
                    try (data ?? Data()).write(to: part, options: [.withoutOverwriting])
                    if replaces {
                        _ = try FileManager.default.replaceItemAt(place, withItemAt: part)
                    } else {
                        try FileManager.default.moveItem(at: part, to: place)
                    }
                } catch {
                    try? FileManager.default.removeItem(at: part)
                    throw error
                }
            }
        }
    }

    func removeFile(_ bookmark: Data?, path: String?) -> String {
        inFolder(bookmark) { folder, _ in
            let place = try place(path ?? "", in: folder)
            try writing(place, .forDeleting) {
                guard try kind(of: place) == S_IFREG else { throw Refused(id: SdkSidecarGivenFolderErrorNoFile) }
                // which takes no folder, whatever stands there by now
                guard unlink(place.path) == 0 else { throw Self.refused(errno) }
            }
        }
    }

    /// The bookmark was all there was of it.
    func dropFolder(_ bookmark: Data?) {}

    // MARK: the folder

    /// Answers "" where `act` did it. The app is in the folder that long.
    private func inFolder(_ bookmark: Data?, _ act: (_ folder: URL, _ isStale: Bool) throws -> Void) -> String {
        do {
            let (folder, isStale) = try grants.open(bookmark ?? Data())
            let isStarted = grants.start(folder)
            defer {
                if isStarted {
                    grants.stop(folder)
                }
            }
            // a folder of the app's own needs no such word
            guard isStarted || access(folder.path, R_OK) == 0 else { return SdkSidecarGivenFolderErrorRight }
            try act(folder, isStale)
            return ""
        } catch {
            return Self.errorId(error)
        }
    }

    /// Where `path` is in `folder`, with no link on the way. The last part, and
    /// those above a new file, need not be there.
    private func place(_ path: String, in folder: URL) throws -> URL {
        var place = folder
        for part in path.split(separator: "/", omittingEmptySubsequences: false) where !path.isEmpty {
            guard !part.isEmpty, part != ".", part != ".." else { throw Refused(id: SdkSidecarGivenFolderErrorNoFile) }
            place.appendPathComponent(String(part))
            if (try? kind(of: place)) == S_IFLNK {
                throw Refused(id: SdkSidecarGivenFolderErrorNoFile)
            }
        }
        return place
    }

    private func kind(of place: URL) throws -> mode_t {
        var status = stat()
        guard lstat(place.path, &status) == 0 else { throw Self.refused(errno) }
        return status.st_mode & S_IFMT
    }

    /// Whether an open file is in `folder` by the path that the system has for
    /// it: a folder on the way may have become a link meanwhile.
    private static func isInside(_ descriptor: Int32, _ folder: URL) -> Bool {
        let holder = open(folder.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard 0 <= holder else { return false }
        defer { close(holder) }
        guard let file = path(of: descriptor), let root = path(of: holder) else { return false }
        return file.hasPrefix(root + "/")
    }

    private static func path(of descriptor: Int32) -> String? {
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        return fcntl(descriptor, F_GETPATH, &path) == -1 ? nil : String(cString: path)
    }

    /// iCloud on older systems keeps ".a.pdf.icloud" for a file that isn't on
    /// the phone. Its name is a.pdf, and to read it brings it.
    static func nameInCloud(_ name: String) -> String {
        guard name.hasPrefix("."), name.hasSuffix(".icloud"), 8 < name.count else { return name }
        return String(name.dropFirst().dropLast(7))
    }

    // MARK: iOS's file coordination

    private func reading(_ place: URL, _ act: () throws -> Void) throws {
        try coordinated(place, act) { coordinator, failed, accessor in
            coordinator.coordinate(readingItemAt: place, options: [], error: failed, byAccessor: accessor)
        }
    }

    private func writing(_ place: URL, _ options: NSFileCoordinator.WritingOptions, _ act: () throws -> Void) throws {
        try coordinated(place, act) { coordinator, failed, accessor in
            coordinator.coordinate(writingItemAt: place, options: options, error: failed, byAccessor: accessor)
        }
    }

    private func coordinated(
        _ place: URL, _ act: () throws -> Void,
        _ ask: (NSFileCoordinator, NSErrorPointer, (URL) -> Void) -> Void
    ) throws {
        let coordinator = NSFileCoordinator()
        let givesUp = DispatchWorkItem { coordinator.cancel() }
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.coordinationSeconds, execute: givesUp)
        defer { givesUp.cancel() }
        var refused: NSError?
        var result = Result<Void, any Error>.failure(Refused(id: SdkSidecarGivenFolderErrorAway))
        ask(coordinator, &refused) { current in
            result = Result {
                // it was moved while this waited, maybe out of the folder
                guard current.standardizedFileURL.path == place.standardizedFileURL.path else {
                    throw Refused(id: SdkSidecarGivenFolderErrorNoFile)
                }
                try act()
            }
        }
        if let refused {
            throw refused
        }
        try result.get()
    }

    // MARK: errors

    private static func refused(_ code: Int32) -> Refused {
        switch code {
        case ENOENT, ENOTDIR, ELOOP: return Refused(id: SdkSidecarGivenFolderErrorNoFile)
        case EEXIST: return Refused(id: SdkSidecarGivenFolderErrorExists)
        case EACCES, EPERM: return Refused(id: SdkSidecarGivenFolderErrorRight)
        default: return Refused(id: SdkSidecarGivenFolderErrorFailed)
        }
    }

    static func errorId(_ error: any Error) -> String {
        if let refused = error as? Refused {
            return refused.id
        }
        let error = error as NSError
        guard error.domain == NSCocoaErrorDomain else {
            // the app or the cloud that has the folder
            return error.domain == NSPOSIXErrorDomain ? refused(Int32(error.code)).id : SdkSidecarGivenFolderErrorAway
        }
        switch error.code {
        case NSFileNoSuchFileError, NSFileReadNoSuchFileError: return SdkSidecarGivenFolderErrorNoFile
        case NSFileReadNoPermissionError, NSFileWriteNoPermissionError: return SdkSidecarGivenFolderErrorRight
        case NSFileWriteFileExistsError: return SdkSidecarGivenFolderErrorExists
        case NSUserCancelledError, NSUbiquitousFileUnavailableError, NSUbiquitousFileUbiquityServerNotAvailable:
            return SdkSidecarGivenFolderErrorAway
        default: return SdkSidecarGivenFolderErrorFailed
        }
    }
}
#endif
