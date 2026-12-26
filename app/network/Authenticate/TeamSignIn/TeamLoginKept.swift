//
//  TeamLoginKept.swift
//  URnetwork
//
//  A sign-in through a Team that waits for the browser or for the person's own
//  account, for an app whose process ends meanwhile. It holds what redeems the
//  sign-in, so it is in the app's own Keychain, on this device alone and in no
//  backup, and goes as soon as nothing waits for it.
//

import Foundation
import Security

/// One text in the app's private storage. Its calls may block, so they are
/// made off the main actor.
protocol TeamLoginStore: AnyObject {
    func text() -> String?
    /// nil deletes it
    func set(_ text: String?)
}

/// An item of its own in the Keychain, in the app's own group, which neither
/// its extensions nor another program reads. A build that names no such group
/// keeps nothing: the sign-in then goes on for as long as the app runs. The
/// sidecar's own secrets are the sdk's alone (SidecarKeychainStore), and never
/// come here.
final class TeamLoginKeychain: TeamLoginStore {
    static let service = "network.ur.team-login"
    private static let name = "waiting"

    private let keychain: SidecarKeychain
    private let accessGroup: String?

    init(
        keychain: SidecarKeychain = SystemSidecarKeychain(),
        accessGroup: String? = SidecarKeychainStore.bundleAccessGroup()
    ) {
        self.keychain = keychain
        self.accessGroup = accessGroup
    }

    /// What finds the item, and only that. With no group an add would land in
    /// the one that the tunnel extension shares, so there is none then.
    private var identity: [String: Any]? {
        guard let accessGroup, !accessGroup.isEmpty else { return nil }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.name,
            kSecAttrAccessGroup as String: accessGroup,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrSynchronizable as String: false,
        ]
    }

    func text() -> String? {
        guard var query = identity else { return nil }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard keychain.copyMatching(query, result: &result) == errSecSuccess, let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func set(_ text: String?) {
        guard let identity else { return }
        // the one before goes first: where the new one can't be kept, an old
        // one that redeems something else doesn't stay
        _ = keychain.delete(identity)
        guard let text else { return }
        _ = keychain.add(identity.merging([
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: Data(text.utf8),
        ]) { $1 })
    }
}

/// The sign-in that waits, and the server that gave it. Its calls come one
/// after the other, on the controller's queue.
final class TeamLoginKept: @unchecked Sendable {
    private struct Value: Codable, Equatable {
        let server: String
        /// the sdk's own text, which nothing here reads
        let encoded: String
    }

    private let store: TeamLoginStore
    /// nil before the store was read
    private var held: Value??

    init(store: TeamLoginStore) {
        self.store = store
    }

    /// Nil for one of another server, whose codes this one is never sent.
    func value(of server: String) -> TeamSecret? {
        let value = read()
        return value?.server == server ? TeamSecret(value?.encoded ?? "") : nil
    }

    func set(_ encoded: TeamSecret?, of server: String) {
        let next = encoded.map { Value(server: server, encoded: $0.text) }
        guard read() != next else { return }
        held = .some(next)
        store.set(next.flatMap { value in
            (try? JSONEncoder().encode(value)).flatMap { String(data: $0, encoding: .utf8) }
        })
    }

    private func read() -> Value? {
        if let held { return held }
        let value = store.text().flatMap { try? JSONDecoder().decode(Value.self, from: Data($0.utf8)) }
        held = .some(value)
        return value
    }
}
