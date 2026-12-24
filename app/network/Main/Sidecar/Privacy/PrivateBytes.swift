//
//  PrivateBytes.swift
//  URnetwork
//
//  A secret's UTF-8 on its way to the sdk, in memory of its own that is
//  cleared after the one call that takes it. No copy of it goes to the
//  clipboard, a log or a saved state. What UIKit and Swift made of the text
//  before is theirs, and the app can't clear that.
//

import Foundation

final class PrivateBytes: @unchecked Sendable {
    private let memory: UnsafeMutableRawBufferPointer
    private let lock = NSLock()

    init<Text: StringProtocol>(_ text: Text) {
        let bytes = text.utf8
        memory = .allocate(byteCount: max(bytes.count, 1), alignment: 1)
        count = bytes.count
        for (index, byte) in bytes.enumerated() {
            memory[index] = byte
        }
    }

    /// All of a file, nil where it can't be read, is empty or has more than
    /// `most` bytes. Nothing else reads it, so no other copy stays behind.
    init?(file: URL, most: Int) {
        let descriptor = Darwin.open(file.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard 0 <= descriptor else { return nil }
        defer { Darwin.close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        // one byte more than it may have says that there is more
        let bytes = UnsafeMutableRawBufferPointer.allocate(byteCount: most + 1, alignment: 1)
        var length = 0
        var isRead = false
        while length < bytes.count, let base = bytes.baseAddress {
            let part = Darwin.read(descriptor, base + length, bytes.count - length)
            if part < 0, errno == EINTR {
                continue
            }
            guard 0 < part else {
                isRead = part == 0
                break
            }
            length += part
        }
        guard isRead, 0 < length, length <= most else {
            if let base = bytes.baseAddress {
                _ = memset_s(base, bytes.count, 0, bytes.count)
            }
            bytes.deallocate()
            return nil
        }
        memory = bytes
        count = length
    }

    private init(_ bytes: UnsafeRawBufferPointer) {
        memory = .allocate(byteCount: max(bytes.count, 1), alignment: 1)
        memory.copyMemory(from: bytes)
        count = bytes.count
    }

    /// For a call that overwrites what it is given, where this is needed for
    /// another try.
    func copy() -> PrivateBytes {
        lock.withLock { PrivateBytes(UnsafeRawBufferPointer(rebasing: memory[0..<count])) }
    }

    /// 0 once it is cleared
    private(set) var count: Int

    deinit {
        clear()
        memory.deallocate()
    }

    /// It points at this memory: only for a call that ends before `clear`.
    var data: Data {
        lock.withLock {
            guard 0 < count, let base = memory.baseAddress else { return Data() }
            return Data(bytesNoCopy: base, count: count, deallocator: .none)
        }
    }

    func clear() {
        lock.withLock {
            if let base = memory.baseAddress {
                _ = memset_s(base, memory.count, 0, memory.count)
            }
            count = 0
        }
    }

    /// The exact text of a selection, given in UTF-16 as the system's text
    /// views do. Nil for an empty one, and for one that splits a character.
    static func selected(_ range: NSRange, of text: String) -> PrivateBytes? {
        guard 0 < range.length, let part = Range(range, in: text),
              // Range rounds a split character away
              NSRange(part, in: text) == range else { return nil }
        return PrivateBytes(text[part])
    }
}
