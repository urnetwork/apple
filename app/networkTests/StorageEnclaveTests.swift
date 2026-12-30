//
//  StorageEnclaveTests.swift
//  networkTests
//
//  The line about a storage that is closed in its enclave: what it says in each
//  state, the one button it has, and that it never names a cloud that this
//  device doesn't know.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct StorageEnclaveTests {
    private static let states = [
        SdkSidecarStorageEnclaveLocked, SdkSidecarStorageEnclaveOpening, SdkSidecarStorageEnclaveReady,
        SdkSidecarStorageEnclaveSilent, SdkSidecarStorageEnclaveEnding, SdkSidecarStorageEnclaveMoveOut,
        SdkSidecarStorageEnclaveEnded,
    ]

    private func line(_ stateId: String, cloudId: String = SdkSidecarCloudAmazon) -> StorageEnclaveLine {
        StorageEnclaveLine(
            stateId: stateId, cloudId: cloudId, machineKey: "a", endsAt: Date(timeIntervalSince1970: 1_766_600_000)
        )
    }

    @Test func everyStateNamesItsCloudAndNoOther() throws {
        for state in Self.states {
            let text = try #require(StorageEnclaveWords.line(line(state)))
            #expect(text.contains(sidecarText("cloud_aws")) && !text.contains("%"))
            #expect(StorageEnclaveWords.line(line(state, cloudId: "")) == nil)
        }
        #expect(StorageEnclaveWords.line(line(SdkSidecarStorageEnclaveNone)) == nil)
        #expect(StorageEnclaveWords.line(line("of a later version")) == nil)
        #expect(StorageEnclaveWords.line(line(SdkSidecarStorageEnclaveLockedElsewhere, cloudId: "")) != nil)
    }

    @Test func thereIsOneButtonAndASignInTakesItsPlace() {
        var locked = line(SdkSidecarStorageEnclaveLocked)
        #expect(locked.act == nil)
        locked.canUnlock = true
        #expect(locked.act == .unlock)
        locked.canUnlock = false
        locked.isUnlocking = true
        #expect(locked.act == .unlock)
        locked.isUnlocking = false
        locked.needsSignIn = true
        #expect(locked.act == .signIn)
        locked.signInPageId = SdkSidecarSignInPageOpened
        #expect(locked.act == .cancelSignIn)
    }

    @Test func oneThatEndsIsUpdatedOrMovedOut() {
        var ending = line(SdkSidecarStorageEnclaveEnding)
        ending.canUnlock = true
        #expect(ending.act == .update)
        #expect(line(SdkSidecarStorageEnclaveMoveOut).act == .move)
        #expect(line(SdkSidecarStorageEnclaveOpening).act == nil)
        #expect(line(SdkSidecarStorageEnclaveEnded).act == nil)
        #expect(StorageEnclaveLine().act == nil)
    }

    /// Whoever misses the last day loses the storage: it stands beside every
    /// state, and once.
    @Test func theLastDayStandsBesideEveryState() {
        for state in Self.states {
            var line = line(state)
            #expect(StorageEnclaveWords.lastDay(line) == nil)
            line.alsoMovesOut = true
            #expect(
                StorageEnclaveWords.lastDay(line)
                    == (state == SdkSidecarStorageEnclaveMoveOut
                        ? nil : StorageEnclaveWords.line(self.line(SdkSidecarStorageEnclaveMoveOut)))
            )
        }
        #expect(line(SdkSidecarStorageEnclaveEnded).act == nil)
        // one that is locked and has to go is opened first
        var locked = line(SdkSidecarStorageEnclaveLocked)
        locked.canUnlock = true
        locked.alsoMovesOut = true
        #expect(locked.act == .unlock)
    }

    @Test func aRefusalHasTheAppsOwnWords() {
        let own = [
            SdkSidecarStorageEnclaveErrorOlder, SdkSidecarStorageEnclaveErrorOther, SdkSidecarStorageEnclaveErrorSigner,
            SdkSidecarStorageEnclaveErrorMoved, SdkSidecarStorageEnclaveErrorDone, SdkSidecarStorageEnclaveErrorLate,
            SdkSidecarCloudErrorEvidence,
        ].map { StorageEnclaveWords.error($0, cloudId: SdkSidecarCloudGoogle) }
        // the two that ask for another try say the same
        #expect(Set(own).count == own.count - 1)
        #expect(!own.contains(sidecarText("storage_act_refused")))
        #expect(StorageEnclaveWords.error("of a later version", cloudId: "") == sidecarText("storage_act_refused"))
    }
}
