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
