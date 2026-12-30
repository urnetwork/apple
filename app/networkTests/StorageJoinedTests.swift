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
        #expect(words(SdkSidecarStorageMovingFinishes) == sidecarText("storage_finishing_writes"))
        #expect(words(SdkSidecarStorageMovingWaits) == sidecarText("storage_moving_waits", sidecarName("nas")))
        #expect(words(SdkSidecarStorageMovingWaitsUnnamed) == sidecarText("storage_moving_waits_unnamed"))
    }

    /// A page whose read waits for the storage says that, and any other refusal
    /// keeps the page's own words.
    @Test func aReadThatWaitsForTheStorageSaysWhy() {
        let waits = [
            SdkSidecarVaultNotReady, SdkSidecarVaultOtherDevice, SdkSidecarVaultKeyWaiting, SdkSidecarVaultKeyNoDevice,
            SdkSidecarStorageSwitching, SdkSidecarStorageSwitchingWaits,
        ]
        #expect(Set(waits.compactMap { StorageWords.notReady($0, deviceName: "") }).count == waits.count)
        #expect(StorageWords.notReady(SdkSidecarStorageSwitchingWaits, deviceName: "nas")
            == sidecarText("storage_moving_waits", sidecarName("nas")))
        #expect(StorageWords.notReady("", deviceName: "nas") == nil)
        #expect(StorageWords.notReady("of a newer sdk", deviceName: "") == nil)
    }

    /// The device that the storage comes from can still go as lost or stolen.
    @Test func aRemovalThatTheMoveRefusesIsToldApart() {
        var revocation = OtherDevicesScreen.Revocation()
        #expect(!revocation.isStorageMoving)
        revocation.deviceName = "nas"
        revocation.refusalId = SdkSidecarCodeRevokeMoving
        #expect(revocation.isStorageMoving)
        #expect(OtherDevicesWords.refusal(revocation) == sidecarText("other_device_moving", sidecarName("nas")))
    }
}
