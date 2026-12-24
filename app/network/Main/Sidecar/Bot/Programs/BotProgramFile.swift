//
//  BotProgramFile.swift
//  URnetwork
//
//  A program's file between the document the person picks and the sdk, which
//  reads and writes a path. On a Mac ur daemon opens that path, so the copy
//  stands where both the app and it can reach: the build's own app group. It
//  lives for one page and is deleted with it.
//

import Combine
import Foundation

struct BotProgramFile: Equatable {
    /// larger than any program's file
    static let maxByteCount = 64 * 1024 * 1024
    static let name = "program.agentx"

    let url: URL

    var path: String { url.path }

    /// A place for a file that isn't there yet, in a folder of its own.
    static func empty() -> BotProgramFile? {
        let files = parent()
        deleteLeft(in: files, before: Date(timeIntervalSinceNow: -24 * 60 * 60))
        let folder = files.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        } catch {
            return nil
        }
        return BotProgramFile(url: folder.appendingPathComponent(name, isDirectory: false))
    }

    /// A copy of the document, nil where it can't be read or is larger than any
    /// program's file.
    static func copy(of document: URL) async -> BotProgramFile? {
        await Task.detached(priority: .userInitiated) { copyNow(of: document) }.value
    }

    static func copyNow(of document: URL, maxByteCount: Int = maxByteCount) -> BotProgramFile? {
        let isScoped = document.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                document.stopAccessingSecurityScopedResource()
            }
        }
        // read in parts: what it says of its size may not be so
        guard let file = empty(), let input = try? FileHandle(forReadingFrom: document) else { return nil }
        defer { try? input.close() }
        guard FileManager.default.createFile(
            atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]
        ), let output = try? FileHandle(forWritingTo: file.url) else {
            file.delete()
            return nil
        }
        defer { try? output.close() }
        var byteCount = 0
        do {
            while let part = try input.read(upToCount: 1 << 16), !part.isEmpty {
                byteCount += part.count
                guard byteCount <= maxByteCount else {
                    file.delete()
                    return nil
                }
                try output.write(contentsOf: part)
            }
        } catch {
            file.delete()
            return nil
        }
        return file
    }

    /// With its folder.
    func delete() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    /// Those of an app that ended with its page open.
    static func deleteLeft(in parent: URL, before: Date) {
        let folders = try? FileManager.default.contentsOfDirectory(
            at: parent, includingPropertiesForKeys: [.contentModificationDateKey]
        )
        for folder in folders ?? [] {
            let values = try? folder.resourceValues(forKeys: [.contentModificationDateKey])
            if let changedAt = values?.contentModificationDate, changedAt < before {
                try? FileManager.default.removeItem(at: folder)
            }
        }
    }

    private static func parent() -> URL {
        #if os(macOS)
        if let group = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: DiagnosticsLogContract.appGroupIdentifier
        ) {
            return group.appendingPathComponent("ProgramFiles", isDirectory: true)
        }
        #endif
        return FileManager.default.temporaryDirectory.appendingPathComponent("program-files", isDirectory: true)
    }
}

/// The file a page has now. It goes with the next one, and with the page, but
/// stays while another tab shows.
final class BotProgramFileHolder: ObservableObject {
    @Published var file: BotProgramFile? {
        didSet {
            oldValue?.delete()
        }
    }

    deinit {
        file?.delete()
    }
}
