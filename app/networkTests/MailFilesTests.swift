//
//  MailFilesTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/// The app's own copy of a file the person attaches.
struct MailFilesTests {

    private func withFolder(_ run: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mail-files-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try run(folder)
    }

    @Test func aFileIsCopiedWhole() throws {
        try withFolder { folder in
            // more than one part of it
            let bytes = Data((0..<(3 << 20) + 7).map { UInt8(truncatingIfNeeded: $0) })
            let file = folder.appendingPathComponent("a report.pdf")
            try bytes.write(to: file)
            let copy = try MailFiles.copy(file, into: folder.appendingPathComponent("copies"), maxByteCount: Int64(bytes.count))
            #expect(try Data(contentsOf: copy) == bytes)
            #expect(try Data(contentsOf: file) == bytes)
        }
    }

    @Test func ofOneThatIsTooLongAByteMoreThanFitsIsTaken() throws {
        try withFolder { folder in
            let file = folder.appendingPathComponent("long.bin")
            try Data(count: 5000).write(to: file)
            let copy = try MailFiles.copy(file, into: folder, maxByteCount: 1000)
            #expect(try Data(contentsOf: copy).count == 1001)
        }
    }

    @Test func oneThatIsStoppedLeavesNothing() throws {
        try withFolder { folder in
            let file = folder.appendingPathComponent("long.bin")
            try Data(count: 3 << 20).write(to: file)
            let copies = folder.appendingPathComponent("copies")
            var parts = 0
            #expect(throws: CancellationError.self) {
                try MailFiles.copy(file, into: copies, maxByteCount: 4 << 20, isStopped: {
                    parts += 1
                    return parts == 2
                })
            }
            #expect(parts == 2)
            #expect(try FileManager.default.contentsOfDirectory(atPath: copies.path) == [])
        }
    }

    @Test func oneThatCannotBeReadLeavesNothing() throws {
        try withFolder { folder in
            let copies = folder.appendingPathComponent("copies")
            #expect(throws: (any Error).self) {
                try MailFiles.copy(folder.appendingPathComponent("gone.txt"), into: copies, maxByteCount: 1000)
            }
            #expect((try? FileManager.default.contentsOfDirectory(atPath: copies.path)) ?? [] == [])
        }
    }
}
