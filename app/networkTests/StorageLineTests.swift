//
//  StorageLineTests.swift
//  networkTests
//
//  The sentences and the buttons that the sdk chooses for a page of the storage:
//  each has its text here, with its places filled from the right fields, and a
//  button that this build doesn't know is none.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct StorageLineTests {
    private let phone = "Pocket"

    private func line(_ wordId: String, _ toneId: String = "") -> StorageLine {
        StorageLine(
            wordId: wordId, toneId: toneId, byteCount: 3_000_000, totalByteCount: 8_000_000, count: 2, name: phone,
            names: ["Notes", "Photos"], millis: 20 * 60_000, at: Date(timeIntervalSince1970: 1_766_600_000),
            nanoUsd: 2_510_000_000, buttonWordId: "storage_move_title"
        )
    }

    private func text(_ wordId: String) -> String { StorageLineWords.text(line(wordId)) ?? "" }

    // MARK: sentences

    @Test func aWordStandsInOneTable() {
        let tables = [
            StorageLineWords.plain, StorageLineWords.ofDevice, StorageLineWords.ofNames, StorageLineWords.ofSize,
            StorageLineWords.ofTime,
        ]
        #expect(Set(tables.flatMap { $0 }).count == tables.map(\.count).reduce(0, +))
    }

    /// No place is left open, and none shows a key.
    @Test func everySentenceIsWhole() {
        let ids = StorageLineWords.plain.union(StorageLineWords.ofDevice).union(StorageLineWords.ofNames)
            .union(StorageLineWords.ofSize).union(StorageLineWords.ofTime)
        for id in ids {
            #expect(!text(id).isEmpty && text(id) != id && !text(id).contains("%"))
        }
    }

    /// The day by which the storage has to be out of an enclave is in the
    /// question and in what it means (1633).
    @Test func theLastDayInAnEnclaveIsAskedWithItsDate() {
        let day = StorageWords.day(Date(timeIntervalSince1970: 1_766_600_000))
        #expect(text("storage_device_offer_enclave_ends_title").contains(day))
        #expect(text("storage_device_offer_enclave_ends").contains(day))
        #expect(text("storage_device_offer_enclave_ends").contains(phone))
    }

    /// Our servers go by our name among the places to choose from.
    @Test func aPlaceToChooseHasItsOwnName() {
        let hosted = StorageMoveScreen.Place(id: "h", storeId: SdkSidecarStorageStoreHosted, name: "")
        #expect(StorageMoveWords.choice(of: hosted) == "URnetwork")
        let enclave = StorageMoveScreen.Place(
            id: "e", storeId: SdkSidecarStorageStoreNetwork, name: "Vault", isEnclave: true
        )
        #expect(StorageMoveWords.choice(of: enclave).contains("Vault"))
    }

    /// What the removal of a lost device does to its app is in the question.
    @Test func theQuestionOfALostDeviceSaysWhatItsAppLoses() {
        for id in ["other_device_signs_out", "other_device_signs_out_unless"] {
            #expect(StorageLineWords.text(line(id)) != nil)
        }
    }

    @Test func aPlaceIsFilledFromItsField() {
        #expect(StorageLineWords.ofDevice.allSatisfy { text($0).contains(phone) })
        #expect(StorageLineWords.ofNames.allSatisfy { text($0).contains("Notes") && text($0).contains("Photos") })
        #expect(StorageLineWords.ofSize.allSatisfy { text($0).contains(sidecarSize(3_000_000)) })
        #expect(StorageLineWords.ofTime.allSatisfy { text($0).contains("20") })
        for id in ["storage_device_offer_size", "storage_ready"] {
            #expect(text(id).contains(phone) && text(id).contains(sidecarSize(3_000_000)))
        }
        for id in ["storage_move_device_progress", "storage_move_offer_here_pro"] {
            #expect(text(id).contains(sidecarSize(3_000_000)) && text(id).contains(sidecarSize(8_000_000)))
        }
        #expect(text("storage_move_offer_there_pro").contains(phone))
        #expect(text("storage_move_offer_there_pro").contains(sidecarSize(8_000_000)))
        #expect(text("storage_move_offer_included").contains(sidecarSize(8_000_000)))
        for id in ["storage_move_offer_cost", "storage_move_wait_credit"] {
            #expect(text(id).contains("2.51"))
        }
        for id in ["storage_move_offer_no_charge", "storage_move_offer_nothing_yet", "storage_move_blocked_device_pro"] {
            #expect(text(id).contains(sidecarText("storage_move_title")))
        }
        #expect(text("storage_move_wait_session_more").contains("2"))
        #expect(text("storage_end_days").contains("2"))
        for id in ["storage_stays_devices_device", "storage_stays_lost_device", "storage_stays_people_device"] {
            #expect(text(id).contains(phone) && text(id).contains("Notes") && text(id).contains("Photos"))
        }
        for id in ["storage_device_offer_enclave_ends", "storage_device_offer_enclave_ends_title", "storage_end_kept", "storage_move_offer_paired", "storage_move_lost_changes", "storage_stays_until"] {
            #expect(text(id).contains("2025"))
        }
    }

    /// One without a name is still a device.
    @Test func aDeviceWithoutANameIsNamed() {
        var unnamed = line("storage_move_lost_title")
        unnamed.name = ""
        #expect(StorageLineWords.text(unnamed)?.contains(sidecarText("remote_harnesses_unnamed")) == true)
    }

    @Test func theEndSaysWhereItWent() {
        let there = StorageMoveScreen.Place(id: "a", storeId: SdkSidecarStorageStoreNetwork, name: phone)
        let here = StorageMoveScreen.Place(id: "b", storeId: SdkSidecarStorageStoreNetwork, name: "Desk", isThisDevice: true)
        let done = line("storage_move_done")
        #expect(StorageLineWords.text(done, to: there)?.contains(phone) == true)
        #expect(StorageLineWords.text(done, to: here) == sidecarText("storage_move_done_here", sidecarSize(3_000_000)))
        #expect(StorageLineWords.text(done)?.contains(sidecarText("storage_hosted")) == true)
    }

    /// The folder that is checked at its destination, and where its old copy goes from.
    @Test func whatIsFreedIsNamedWithItsPlace() {
        let there = StorageMoveScreen.Place(id: "a", storeId: SdkSidecarStorageStoreIsland, name: "Desk")
        let hosted = StorageMoveScreen.Place(id: "b", storeId: SdkSidecarStorageStoreHosted, name: "")
        let freeing = line("storage_move_freeing")
        let named = StorageLineWords.text(freeing, from: there) ?? ""
        #expect(named.contains(phone) && named.contains("Desk") && !named.contains("%"))
        #expect(StorageLineWords.text(freeing, from: hosted)?.contains(sidecarText("storage_hosted")) == true)
        #expect(StorageLineWords.text(freeing) == sidecarText("storage_move_clearing"))
        #expect(text("storage_move_freeing_here").contains(phone))
        #expect(StorageLinesView.parts([freeing], from: there).map(\.text) == [named])
    }

    /// A sentence of a newer sdk leaves no hole and no key.
    @Test func aNewSentenceIsLeftOut() {
        let parts = StorageLinesView.parts([
            line("storage_move_new_word"), line("storage_move_paused", SdkSidecarStorageLineToneTitle),
        ])
        #expect(parts.map(\.line.wordId) == ["storage_move_paused"])
        #expect(parts.first?.isFirst == true)
    }

    /// Text that follows text stands together, a title or a card alone, and what
    /// the page's bar says isn't said again.
    @Test func whatBelongsTogetherStandsTogether() {
        let parts = StorageLinesView.parts([
            line("storage_move_title", SdkSidecarStorageLineToneTitle), line("storage_move_listed_first"),
            line("storage_move_no_room", SdkSidecarStorageLineToneCaution),
            line("storage_move_kept_until", SdkSidecarStorageLineToneQuiet),
            line("storage_move_trash", SdkSidecarStorageLineToneCard), line("storage_move_offer_second"),
        ], barWordId: "storage_move_title")
        #expect(parts.map(\.goesOn) == [false, true, true, false, false])
        #expect(parts.map(\.isFirst) == [true, false, false, false, false])
    }

    // MARK: buttons

    @Test func everyButtonHasWordsAndAnAct() {
        let words = [
            "done", "not_now", "retry", "try_again", "account_compute_balance", "enclave_reopen_unlock", "storage_copy_title",
            "storage_device_offer_enclave_add_device", "storage_end_renew", "storage_home_row",
            "storage_home_second_export", "storage_move_ask_action", "storage_move_cancel", "storage_move_lost_go_on",
            "storage_move_lost_wait", "storage_move_offer_action", "storage_move_pause", "storage_move_pause_session",
            "storage_move_removed_keep", "storage_move_removed_remove", "storage_move_support", "storage_move_title",
            "storage_move_to_urnetwork", "storage_move_unpaid_action", "storage_move_use_mobile_data", "takeout_title",
            "templates_resume",
        ]
        #expect(words.allSatisfy { StorageLineWords.button($0).map { !$0.isEmpty } == true })
        #expect(StorageLineWords.button("new_word") == nil)

        let pressed = [
            SdkSidecarStorageActionStart, SdkSidecarStorageActionPause, SdkSidecarStorageActionResume,
            SdkSidecarStorageActionCancel, SdkSidecarStorageActionRefresh, SdkSidecarStorageActionMobileData,
            SdkSidecarStorageActionPauseSession, SdkSidecarStorageActionRemoveDevice,
            SdkSidecarStorageActionKeepDevice, SdkSidecarStorageActionGoOnWithout,
        ]
        #expect(pressed.allSatisfy { StorageAct($0) == .press })
        let opened = [
            SdkSidecarStorageActionOpenPlan, SdkSidecarStorageActionOpenPayment, SdkSidecarStorageActionOpenCredit,
            SdkSidecarStorageActionOpenHome, SdkSidecarStorageActionOpenTakeout, SdkSidecarStorageActionOpenExport,
            SdkSidecarStorageActionOpenSupport, SdkSidecarStorageActionLeave, SdkSidecarStorageActionUnlockEnclave,
            SdkSidecarStorageActionOpenDevices, SdkSidecarStorageActionOpenCopies,
        ].compactMap { StorageAct($0) }
        #expect(opened == [.plan, .payment, .credit, .home, .takeout, .export, .support, .leave, .unlockEnclave, .devices, .copies])
        #expect(StorageButton(actionId: "new", wordId: "done").act == nil)
    }
}
