//
//  StorageCapTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// The size that a person gives this device's part of the storage.
struct StorageCapTests {
    private func part(hasUsualCap: Bool) -> StorageScreen.Part {
        .init(
            id: SdkSidecarStoragePartCache, usedByteCount: 1, capByteCount: 1 << 30, capChoices: [0, 1 << 30],
            hasUsualCap: hasUsualCap, diskByteCount: 0, diskFreeByteCount: 0
        )
    }

    @Test func aCachesUsualSizeIsOfferedAboveTheOthers() {
        #expect(part(hasUsualCap: true).choices == [SdkSidecarStorageCapUsual, 0, 1 << 30])
        #expect(part(hasUsualCap: false).choices == [0, 1 << 30])
    }

    /// Its id is a number, and no size.
    @Test func theUsualSizeIsNeverDrawnAsANumber() {
        let usual = sidecarText("storage_cache_default")
        #expect(StorageWords.capChoice(SdkSidecarStorageCapUsual) == usual)
        #expect(StorageWords.cap(SdkSidecarStorageCapUsual) == usual)
        #expect(StorageWords.cap(0) == sidecarText("storage_cap_none"))
        #expect(StorageWords.capChoice(0) == sidecarText("storage_cap_none"))
        #expect(StorageWords.capChoice(1 << 30) == sidecarSize(1 << 30))
    }
}
