//
//  MailFiles.swift
//  URnetwork
//

import Foundation

/// The files on their way into and out of the app's mail, each in a folder
/// that only this app reads.
enum MailFiles {
    /// Where the sdk writes a file of a message, once the person asked for it.
    static var received: URL { folder("mail-files") }
    /// Copies of what the person picked, which the sdk removes once attached.
    static var picked: URL { folder("mail-attach") }

    private static func folder(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
    }

    /// Removes what an app that stopped left of both, as the app starts and
    /// shows no message yet.
    static func clear() {
        for folder in [received, picked] {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// Copies a file the person picked into `folder` and gives where. Of one
    /// longer than `maxByteCount` it takes no more than a byte past that: the
    /// sdk refuses it for its size, by its name. One that is stopped leaves nothing.
    static func copy(
        _ file: URL,
        into folder: URL,
        maxByteCount: Int64,
        isStopped: () -> Bool = { false }
    ) throws -> URL {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        try FileManager.default.createDirectory(
            at: folder,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let copy = folder.appendingPathComponent(UUID().uuidString)
        guard FileManager.default.createFile(atPath: copy.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            let output = try FileHandle(forWritingTo: copy)
            defer { try? output.close() }
            var left = max(0, maxByteCount) + 1
            while 0 < left, let part = try input.read(upToCount: Int(min(left, 1 << 20))), !part.isEmpty {
                guard !isStopped() else { throw CancellationError() }
                try output.write(contentsOf: part)
                left -= Int64(part.count)
            }
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
        return copy
    }
}
