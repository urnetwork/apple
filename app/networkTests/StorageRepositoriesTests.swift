//
//  StorageRepositoriesTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// The git repositories on Account > Storage (owner decision 1176).
struct StorageRepositoriesTests {

    private func repository(
        name: String = "notes", isForTeam: Bool = false, accessId: String = SdkSidecarStorageRepositoryWrites,
        isUnfinished: Bool = false, deviceName: String = ""
    ) -> StorageRepositories.Repository {
        .init(
            id: "0190a1", name: name, address: "ur://git/0190a1", isForTeam: isForTeam, accessId: accessId,
            isUnfinished: isUnfinished, deviceName: deviceName
        )
    }

    @Test func aRowSaysWhatThisDeviceMayDo() {
        #expect(StorageRepositoryWords.row(repository()) == nil)
        #expect(
            StorageRepositoryWords.row(repository(accessId: SdkSidecarStorageRepositoryReads))
                == sidecarText("storage_repository_reads")
        )
        #expect(
            StorageRepositoryWords.row(repository(accessId: SdkSidecarStorageRepositoryClosed))
                == sidecarText("storage_repository_closed")
        )
        #expect(StorageRepositoryWords.row(repository(isForTeam: true)) == sidecarText("storage_repository_shown"))
        // one that the person gave no name is called by its id
        #expect(StorageRepositoryWords.title(repository(name: "")).contains("0190a1"))
    }

    /// Only this device finishes what it began, and another one's is never
    /// said to have failed.
    @Test func whatWasCutShortIsFinishedWhereItBegan() {
        let own = repository(isUnfinished: true)
        #expect(own.canFinish)
        #expect(StorageRepositoryWords.row(own) == sidecarText("storage_repository_unfinished"))
        let other = repository(isUnfinished: true, deviceName: "Studio")
        #expect(!other.canFinish)
        #expect(StorageRepositoryWords.row(other)?.contains("Studio") == true)
        #expect(!repository().canFinish)
    }

    /// An older sdk says nothing of it, and nothing is offered then.
    @Test func keepingOneOfflineIsOfferedOnlyWhereItCanBe() {
        #expect(!repository().canKeepOffline)
        #expect(!repository().keepsOffline)
    }

    @Test func aStorageOfItsOwnAndOneThatIsNotOpenSayWhy() {
        #expect(StorageWords.apart("") == nil)
        #expect(StorageWords.apart("a newer reason") == nil)
        #expect(StorageWords.apart(SdkSidecarStorageApartKeeps) == sidecarText("storage_apart_keeps_own"))
        #expect(StorageWords.apart(SdkSidecarStorageApartOutside) == sidecarText("storage_apart_outside"))
        #expect(StorageWords.notOpen(SdkSidecarStorageNotOpenNone) == nil)
        #expect(StorageWords.notOpen(SdkSidecarStorageNotOpenHeld) == sidecarText("storage_not_open_held"))
        #expect(StorageWords.notOpen("a newer reason") == sidecarText("storage_not_open_failed"))
    }

    @Test func everyRefusalHasItsOwnWords() {
        let ids = [
            SdkSidecarRepositoryRefusedTaken, SdkSidecarRepositoryRefusedElsewhere,
            SdkSidecarRepositoryRefusedUnfinished, SdkSidecarRepositoryRefusedName,
            SdkSidecarRepositoryRefusedNoTeam, SdkSidecarRepositoryRefusedDirectory,
            SdkSidecarRepositoryRefusedFull, SdkSidecarRepositoryRefusedHolderOffline,
            SdkSidecarRepositoryRefusedUnreachable, SdkSidecarRepositoryRefusedMaxCount,
            SdkSidecarRepositoryRefusedDevice, SdkSidecarRepositoryRefusedCantRead,
            SdkSidecarRepositoryRefusedNotEnrolled, SdkSidecarRepositoryRefusedUnavailable,
            SdkSidecarRepositoryRefusedFailed,
        ]
        func words(_ id: String) -> String {
            StorageRepositoryWords.answer(.init(name: "notes", refusalId: id, repository: nil))
        }
        #expect(Set(ids.map(words)).count == ids.count)
        #expect(words("a newer one") == words(SdkSidecarRepositoryRefusedFailed))
        #expect(words("").contains("notes"))
    }
}
