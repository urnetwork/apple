//
//  LocalStateKeychainSealerTests.swift
//  networkTests
//

#if os(macOS)

import Foundation
import Security
import Testing
import URnetworkSdk
@testable import URnetwork

/**
 * A Mac's sign-in in its folder: sealed under a key in the Keychain, over a
 * stand-in Keychain and the sdk's own space manager.
 */
struct LocalStateKeychainSealerTests {

    private static let group = "TEAM.network.ur"

    private let keychain = FakeSidecarKeychain()

    private func sealer() -> LocalStateKeychainSealer {
        LocalStateKeychainSealer(store: SidecarKeychainStore(
            keychain: keychain, accessGroup: Self.group, service: LocalStateKeychainSealer.service
        ))
    }

    @Test func aKeyIsKeptReadAndDeleted() throws {
        let sealer = sealer()
        #expect(sealer.getSealKey("a")?.status == SdkLocalStateSealKeyAbsent)
        #expect(sealer.putSealKey("a", keyBase64: "b25l") == SdkLocalStateSealerOk)
        #expect(sealer.getSealKey("a")?.status == SdkLocalStateSealKeyPresent)
        #expect(sealer.getSealKey("a")?.keyBase64 == "b25l")
        let item = try #require(keychain.items.values.first)
        #expect(item[kSecAttrAccessGroup as String] as? String == Self.group)
        #expect(item[kSecAttrService as String] as? String == "network.ur.local-state")
        #expect(item[kSecAttrSynchronizable as String] as? Bool == false)
        #expect(sealer.deleteSealKey("a") == SdkLocalStateSealerOk)
        #expect(sealer.getSealKey("a")?.status == SdkLocalStateSealKeyAbsent)
        #expect(keychain.items.isEmpty)
    }

    /// The sign-in is read on the main actor too, where a Keychain call would
    /// freeze the app while securityd answers.
    @Test func theKeychainIsAskedForAKeyOnce() {
        #expect(sealer().putSealKey("a", keyBase64: "b25l") == SdkLocalStateSealerOk)
        let started = sealer()
        for _ in 0..<3 {
            #expect(started.getSealKey("a")?.keyBase64 == "b25l")
        }
        #expect(keychain.readCount == 1)
    }

    @Test func aLockedKeychainIsLockedAndAskedAgain() {
        #expect(sealer().putSealKey("a", keyBase64: "b25l") == SdkLocalStateSealerOk)
        let started = sealer()
        keychain.refusal = errSecInteractionNotAllowed
        #expect(started.getSealKey("a")?.status == SdkLocalStateSealKeyLocked)
        #expect(started.putSealKey("b", keyBase64: "dHdv") == SdkLocalStateSealerLocked)
        #expect(started.deleteSealKey("a") == SdkLocalStateSealerLocked)
        keychain.refusal = errSecMissingEntitlement
        #expect(started.getSealKey("a")?.status == SdkLocalStateSealKeyFailed)
        keychain.refusal = nil
        #expect(started.getSealKey("a")?.keyBase64 == "b25l")
        // and what couldn't be kept isn't taken for kept
        #expect(started.getSealKey("b")?.status == SdkLocalStateSealKeyAbsent)
    }

    /// Absent means nobody signed in to the sdk, so only a Keychain that has no
    /// such item and takes one says it.
    @Test func aKeyIsAbsentOnlyInAKeychainThatWorks() {
        for (fault, want) in [
            (errSecInteractionNotAllowed, SdkLocalStateSealKeyLocked),
            (errSecMissingEntitlement, SdkLocalStateSealKeyFailed),
            (errSecUserCanceled, SdkLocalStateSealKeyFailed),
            (errSecAuthFailed, SdkLocalStateSealKeyFailed),
            (errSecNotAvailable, SdkLocalStateSealKeyFailed),
        ] {
            keychain.refusal = fault
            #expect(sealer().getSealKey("a")?.status == want)
            // the search finds nothing, and nothing can be kept
            keychain.refusal = nil
            keychain.addRefusal = fault
            #expect(sealer().getSealKey("a")?.status == want)
            keychain.addRefusal = nil
        }
        #expect(sealer().getSealKey("a")?.status == SdkLocalStateSealKeyAbsent)
        #expect(keychain.items.isEmpty)
    }

    /// The whole way: a file from before is sealed at its first read, it
    /// opens in a later start, and a locked Keychain signs nobody out.
    @Test func aFileFromBeforeIsSealedAndSignsNobodyOut() throws {
        _ = SdkSetExtenderNetworkClientEnabled(false)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("sealed-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("network_spaces/sealed.example/test/.by/.auth_state")
        let admin = "synthetic-sealed-admin"

        func opened(
            _ sealer: LocalStateKeychainSealer?, _ body: (SdkLocalState) throws -> Void
        ) throws {
            let manager = try #require(SdkNewNetworkSpaceManagerWithLocalStateSealer(directory.path, true, sealer))
            defer { manager.close() }
            let values = SdkNetworkSpaceValues()
            values.apiUrl = "https://api.sealed.example"
            values.platformUrl = "wss://connect.sealed.example"
            let space = try #require(manager.updateNetworkSpaceValues(
                SdkNewNetworkSpaceKey("sealed.example", "test"), values: values
            ))
            try body(try #require(space.getAsyncLocalState()?.getLocalState()))
        }

        try opened(nil) { try $0.setByJwt(admin) }
        #expect(try Data(contentsOf: file).range(of: Data(admin.utf8)) != nil)

        try opened(sealer()) { #expect($0.getByJwt() == admin) }
        let sealed = try Data(contentsOf: file)
        #expect(sealed.range(of: Data(admin.utf8)) == nil)

        keychain.refusal = errSecInteractionNotAllowed
        try opened(sealer()) { #expect(StoredAuthenticationRead.read($0) == .unavailable) }
        #expect(try Data(contentsOf: file) == sealed)

        keychain.refusal = nil
        try opened(sealer()) { #expect($0.getByJwt() == admin) }

        // a new Mac has the folder and not the key: the person signs in
        keychain.items = [:]
        try opened(sealer()) { #expect(StoredAuthenticationRead.read($0) == .signIn) }
    }

    /// Only a build that names no Keychain group keeps the file as it was.
    @Test func theAppSealsWhereItHasAGroup() {
        #expect((LocalStateKeychainSealer.app() != nil) == (SidecarKeychainStore.bundleAccessGroup() != nil))
    }
}

#endif
