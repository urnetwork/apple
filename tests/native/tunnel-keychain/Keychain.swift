// The keychain the tunnel's stores call, in memory: the four Security calls
// they make (SecItemCopyMatching, SecItemAdd, SecItemUpdate, SecItemDelete),
// declared in the stores' own module, where they stand in for the Security
// framework's that TunnelKeychain.swift imports. Nothing here reaches securityd
// or the user's keychain. Each call records whether it ran on the main thread,
// can be held at a gate as a busy securityd holds it, and reads or writes can
// be made to fail. Synthetic values only.

import Foundation
import Security

final class FakeKeychain: @unchecked Sendable {
    static let shared = FakeKeychain()

    private static let identityKeys: [String] = [
        kSecClass as String,
        kSecAttrService as String,
        kSecAttrAccount as String,
        kSecAttrAccessGroup as String,
    ]

    private let stateLock = NSCondition()
    private var items: [[String: Any]] = []
    private var gateClosed = false
    // runs once, as the gate holds its first call
    private var whenHeld: (() -> Void)?
    private var calls = 0
    private var mainThreadCalls = 0
    private var heldCalls = 0
    private var gateTimeouts = 0
    private var failReads = false
    private var failWrites = false
    // how long a held call waits for the gate: only a call held on the main
    // thread, which the main thread then never opens, waits it out, and is
    // recorded instead of hanging the test
    private let gateBound: TimeInterval = 10

    struct Counts {
        let calls: Int
        let mainThreadCalls: Int
        let heldCalls: Int
        let gateTimeouts: Int
    }

    var counts: Counts {
        stateLock.lock()
        defer { stateLock.unlock() }
        return Counts(calls: calls, mainThreadCalls: mainThreadCalls, heldCalls: heldCalls, gateTimeouts: gateTimeouts)
    }

    /// Every call from now on waits until `openGate`, as a busy securityd;
    /// `whenHeld` runs on the held call's thread as the first one waits.
    func closeGate(whenHeld: @escaping () -> Void) {
        stateLock.lock()
        defer { stateLock.unlock() }
        gateClosed = true
        self.whenHeld = whenHeld
    }

    func openGate() {
        stateLock.lock()
        defer { stateLock.unlock() }
        gateClosed = false
        stateLock.broadcast()
    }

    func setFailures(reads: Bool, writes: Bool) {
        stateLock.lock()
        defer { stateLock.unlock() }
        failReads = reads
        failWrites = writes
    }

    /// Stores `data` as the item of `service` and `account` as is, bypassing
    /// the stores: a corrupt item.
    func put(service: String, account: String, data: Data) {
        stateLock.lock()
        defer { stateLock.unlock() }
        items.removeAll { "\($0[kSecAttrService as String] ?? "")" == service && "\($0[kSecAttrAccount as String] ?? "")" == account }
        items.append([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
        ])
    }

    private func enter() {
        let held = { () -> (() -> Void)?? in
            stateLock.lock()
            defer { stateLock.unlock() }
            calls += 1
            if Thread.isMainThread {
                mainThreadCalls += 1
            }
            guard gateClosed else {
                return nil
            }
            heldCalls += 1
            let first = whenHeld
            whenHeld = nil
            return .some(first)
        }()
        guard let held else {
            return
        }
        held?()
        stateLock.lock()
        defer { stateLock.unlock() }
        let deadline = Date().addingTimeInterval(gateBound)
        while gateClosed {
            if !stateLock.wait(until: deadline) {
                // recorded, and the gate opens, so a failing run ends at one
                // bound
                gateTimeouts += 1
                gateClosed = false
                stateLock.broadcast()
                return
            }
        }
    }

    private func matches(_ item: [String: Any], _ query: [String: Any]) -> Bool {
        for key in Self.identityKeys {
            guard let wanted = query[key] else {
                continue
            }
            guard let held = item[key], "\(held)" == "\(wanted)" else {
                return false
            }
        }
        return true
    }

    func copyMatching(_ query: [String: Any], _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        enter()
        stateLock.lock()
        defer { stateLock.unlock() }
        if failReads {
            return errSecInteractionNotAllowed
        }
        let found = items.filter { matches($0, query) }
        guard let first = found.first else {
            return errSecItemNotFound
        }
        let returnData = query[kSecReturnData as String] as? Bool ?? false
        let returnAttributes = query[kSecReturnAttributes as String] as? Bool ?? false
        let all = "\(query[kSecMatchLimit as String] ?? "")" == "\(kSecMatchLimitAll)"
        let answer = { (item: [String: Any]) -> Any in
            if returnAttributes {
                var attributes = item
                if !returnData {
                    attributes.removeValue(forKey: kSecValueData as String)
                }
                return attributes
            }
            return item[kSecValueData as String] ?? Data()
        }
        if all {
            result?.pointee = found.map { answer($0) } as CFArray
        } else {
            result?.pointee = answer(first) as CFTypeRef
        }
        return errSecSuccess
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        enter()
        stateLock.lock()
        defer { stateLock.unlock() }
        if failWrites {
            return errSecInteractionNotAllowed
        }
        if items.contains(where: { matches($0, attributes) && matches(attributes, $0) }) {
            return errSecDuplicateItem
        }
        items.append(attributes)
        return errSecSuccess
    }

    func update(_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus {
        enter()
        stateLock.lock()
        defer { stateLock.unlock() }
        if failWrites {
            return errSecInteractionNotAllowed
        }
        var updated = false
        for index in items.indices where matches(items[index], query) {
            for (key, value) in attributes {
                items[index][key] = value
            }
            updated = true
        }
        return updated ? errSecSuccess : errSecItemNotFound
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        enter()
        stateLock.lock()
        defer { stateLock.unlock() }
        if failWrites {
            return errSecInteractionNotAllowed
        }
        let count = items.count
        items.removeAll { matches($0, query) }
        return items.count < count ? errSecSuccess : errSecItemNotFound
    }
}

func SecItemCopyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    FakeKeychain.shared.copyMatching(query as NSDictionary as? [String: Any] ?? [:], result)
}

func SecItemAdd(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    FakeKeychain.shared.add(attributes as NSDictionary as? [String: Any] ?? [:])
}

func SecItemUpdate(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus {
    FakeKeychain.shared.update(
        query as NSDictionary as? [String: Any] ?? [:],
        attributesToUpdate as NSDictionary as? [String: Any] ?? [:]
    )
}

func SecItemDelete(_ query: CFDictionary) -> OSStatus {
    FakeKeychain.shared.delete(query as NSDictionary as? [String: Any] ?? [:])
}
