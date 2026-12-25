//
//  StorageJoinedTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// A device that lost its keys and started over learns that the network's
/// storage was on another of the person's devices all along.
struct StorageJoinedTests {

    private func screen(isJoined: Bool) -> StorageScreen {
        StorageScreen(
            place: .init(
                id: SdkSidecarStorageWhereIsland, holderName: "nas", providerName: "", cloudId: "", accountName: "", endsAt: nil
            ),
            isJoinedAfterStartOver: isJoined
        )
    }

    @Test func aDeviceThatStartedOverSaysWhoseStorageItUses() {
        let joined = sidecarText("storage_start_joined", sidecarName("nas"))
        #expect(StorageWords.about(screen(isJoined: true)).first == joined)
        #expect(!StorageWords.about(screen(isJoined: false)).contains(joined))
    }

    /// One that changes over to the network's store says so, and what it waits for.
    @Test func aStorageThatMovesSaysWhatItWaitsFor() {
        func words(_ id: String) -> String { StorageWords.moving(.init(stateId: id, holderName: "nas")) }
        #expect(words(SdkSidecarStorageMovingNow) == sidecarText("storage_moving"))
        #expect(words(SdkSidecarStorageMovingFinishes) == sidecarText("storage_moving"))
        #expect(words(SdkSidecarStorageMovingWaits) == sidecarText("storage_moving_waits", sidecarName("nas")))
        #expect(words(SdkSidecarStorageMovingWaitsUnnamed) == sidecarText("storage_moving_waits_unnamed"))
    }
}
