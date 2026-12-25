//
//  StorageMoveTests.swift
//  networkTests
//
//  What the page of a move says, above all of one to our servers: the offer,
//  what it waits for, whose move it is, and the device that is lost
//  (decisions 1292 and 1322).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct StorageMoveTests {
    private func move(_ change: (inout Facts) -> Void = { _ in }) -> StorageMoveScreen.Move {
        var facts = Facts()
        change(&facts)
        return .init(
            key: "m", stepId: facts.stepId, from: .init(id: "d", storeId: SdkSidecarStorageStoreIsland, name: ""),
            to: .init(id: SdkSidecarStorageMoveToHosted, storeId: SdkSidecarStorageStoreHosted, name: ""), places: [],
            planVersion: 3, byteCount: 4_000_000, roomByteCount: nil, hasNoRoom: facts.hasNoRoom,
            remainingMillis: facts.remainingMillis, movedByteCount: 1_000_000, nowRepoName: "", isNowFreeing: false,
            readmitCount: 0, doneByName: facts.doneByName, isWaiting: false, isDoneByPhone: facts.isDoneByPhone,
            heardAt: facts.heardAt, waitsForId: facts.waitsForId, canUseMobileData: false, keepsOpen: facts.keepsOpen,
            blockedId: facts.blockedId, blockedName: "Desk", monthNanoUsd: facts.monthNanoUsd,
            needNanoUsd: 2_500_000_000, hasLostChanges: facts.hasLostChanges, graceEndsAt: nil,
            canStart: facts.canStart, canPause: false, canResume: false, notHereId: facts.notHereId,
            reasonId: facts.reasonId, errorId: facts.errorId, errorText: facts.errorText
        )
    }

    private struct Facts {
        var stepId = SdkSidecarStorageMoveStepMoving
        var hasNoRoom = false
        var remainingMillis: Int64 = 0
        var doneByName = ""
        var isDoneByPhone = false
        var heardAt: Date?
        var waitsForId = ""
        var keepsOpen = false
        var blockedId = ""
        var monthNanoUsd: Int64 = 0
        var hasLostChanges = false
        var canStart = false
        var notHereId = ""
        var reasonId = "upgrade"
        var errorId = ""
        var errorText = ""

        /// Another device does it.
        mutating func elsewhere(_ name: String = "Pocket", isPhone: Bool = false) {
            notHereId = SdkSidecarStorageMoveNotHereDevice
            doneByName = name
            isDoneByPhone = isPhone
        }
    }

    // MARK: the offer

    /// What isn't known isn't said, and that there is no way back always is.
    @Test func theOfferSaysAllThatTheYesMeans() {
        let least = StorageMoveWords.offer(move())
        #expect(least.count == 4)
        #expect(least.contains(sidecarText("storage_move_offer_no_way_back")))
        #expect(least.contains(sidecarText("storage_move_offer_files")))
        let whole = StorageMoveWords.offer(move {
            $0.remainingMillis = 20 * 60_000
            $0.monthNanoUsd = 1_250_000_000
        })
        #expect(whole.count == 5)
        #expect(whole.contains { $0.contains("20") })
        #expect(whole.contains { $0.contains("1.25") })
        #expect(!whole.contains(sidecarText("storage_move_offer_files")))
    }

    /// Where the app does the moving, it has to stay open: on a Mac too.
    @Test func theOfferSaysToKeepTheAppOpenWhereItDoesTheMoving() {
        let app = StorageMoveWords.offer(move { $0.keepsOpen = true })
        #expect(app.contains(sidecarText("storage_move_offer_keep_open")))
        #expect(!app.contains(sidecarText("storage_move_offer_keep_on")))
        #expect(StorageMoveWords.offer(move()).contains(sidecarText("storage_move_offer_keep_on")))
    }

    @Test func eachBlockSaysWhy() {
        let ids = [
            SdkSidecarStorageMoveBlockedDevice, SdkSidecarStorageMoveBlockedOwner, SdkSidecarStorageMoveBlockedUpdate,
            SdkSidecarStorageMoveBlockedBusy, SdkSidecarStorageMoveBlockedConnection,
            SdkSidecarStorageMoveBlockedServer, SdkSidecarStorageMoveBlockedRefused,
        ]
        let words = ids.compactMap { id in StorageMoveWords.blocked(move { $0.blockedId = id }) }
        #expect(Set(words).count == ids.count)
        #expect(StorageMoveWords.blocked(move()) == nil)
        // one of a newer sdk still says that nothing is lost
        #expect(
            StorageMoveWords.blocked(move { $0.blockedId = "new" }) == sidecarText("storage_move_blocked_refused")
        )
        // the storage is on the device that can move it, and not on this one
        #expect(
            StorageMoveWords.whereItIs(move { $0.blockedId = SdkSidecarStorageMoveBlockedDevice }).contains("Desk")
        )
        #expect(!StorageMoveWords.whereItIs(move()).contains("Desk"))
    }

    /// The yes names what was shown, and waits until all of it was on the
    /// screen: there is no way back.
    @Test @MainActor func theOffersYesWaitsForItsEnd() {
        func agree(_ move: StorageMoveScreen.Move, actId: String = "") -> KitAction {
            var screen = StorageMoveScreen()
            screen.actId = actId
            return StorageMoveOffer(move: move, screen: screen, controller: nil, onLeave: {}).agree
        }
        #expect(agree(move { $0.canStart = true }).needsAll)
        // no controller to tell
        #expect(!agree(move { $0.canStart = true }).isEnabled)
    }

    // MARK: while it moves

    @Test func whatItWaitsForIsSaid() {
        let ids = [
            SdkSidecarStorageMoveWaitsForConnection, SdkSidecarStorageMoveWaitsForUnmetered,
            SdkSidecarStorageMoveWaitsForRoom, SdkSidecarStorageMoveWaitsForServer, SdkSidecarStorageMoveWaitsForCredit,
        ]
        let words = ids.compactMap { id in StorageMoveWords.activity(move { $0.waitsForId = id }) }
        #expect(Set(words).count == ids.count)
        #expect(StorageMoveWords.activity(move()) == nil)
        // what is left to send, and what is missing
        #expect(words[1].contains(sidecarSize(3_000_000)))
        #expect(words[4].contains("2.5"))
    }

    /// "This device is almost full" is of the device that does the moving, and
    /// the person may read it on another.
    @Test func anotherDevicesNeedIsNotSaidOfThisOne() {
        for id in [SdkSidecarStorageMoveWaitsForConnection, SdkSidecarStorageMoveWaitsForRoom] {
            let here = StorageMoveWords.activity(move { $0.waitsForId = id })
            let there = StorageMoveWords.activity(move {
                $0.waitsForId = id
                $0.elsewhere()
            })
            #expect(there != here)
            #expect(there?.contains("Pocket") == true)
            // what a screen reader is told as it changes says the same
            #expect(StorageMoveWords.waits(move {
                $0.waitsForId = id
                $0.elsewhere()
            }) == there)
        }
    }

    /// The screen stays on only while this app moves something, and may go off
    /// as soon as it waits.
    @Test func theScreenStaysOnOnlyWhileThisAppMoves() {
        for stepId in [SdkSidecarStorageMoveStepAccount, SdkSidecarStorageMoveStepMoving] {
            #expect(move { $0.stepId = stepId; $0.keepsOpen = true }.needsScreen)
            #expect(!move { $0.stepId = stepId }.needsScreen)
            #expect(!move {
                $0.stepId = stepId
                $0.keepsOpen = true
                $0.waitsForId = SdkSidecarStorageMoveWaitsForUnmetered
            }.needsScreen)
        }
        let others = [
            SdkSidecarStorageMoveStepOffer, SdkSidecarStorageMoveStepUnpaid, SdkSidecarStorageMoveStepPaused,
            SdkSidecarStorageMoveStepFailed, SdkSidecarStorageMoveStepLost, SdkSidecarStorageMoveStepDone,
        ]
        #expect(others.allSatisfy { stepId in !move { $0.stepId = stepId; $0.keepsOpen = true }.needsScreen })
    }

    @Test func whoDoesTheMovingAndWhetherItAnswers() {
        func notes(_ change: @escaping (inout Facts) -> Void) -> [String] {
            StorageMoveWords.notes(move(change))
        }
        let name = sidecarName("Pocket")
        #expect(notes { $0.elsewhere() } == [sidecarText("storage_move_done_by", name)])
        #expect(notes { $0.elsewhere(isPhone: true) } == [sidecarText("storage_move_done_by_phone", name)])
        // before it begins no device does it, and one without a name is a device
        #expect(notes { $0.elsewhere("") } == [sidecarText("storage_move_not_here")])
        #expect(
            notes { $0.elsewhere(""); $0.heardAt = Date() }.first
                == sidecarText("storage_move_done_by", sidecarName(sidecarText("remote_harnesses_unnamed")))
        )
        let away = SdkSidecarStorageMoveWaitsForDevice
        #expect(notes { $0.elsewhere(); $0.waitsForId = away } == [sidecarText("storage_moving_waits", name)])
        #expect(
            notes { $0.elsewhere(isPhone: true); $0.waitsForId = away } == [sidecarText("storage_move_open_there", name)]
        )
        let heard = notes { $0.elsewhere(); $0.waitsForId = away; $0.heardAt = Date(timeIntervalSinceNow: -7200) }
        #expect(heard.count == 2)
        // on the device itself: that the app has to stay open
        #expect(notes { $0.keepsOpen = true } == [sidecarText("storage_export_open_app")])
        #expect(notes { _ in }.isEmpty)
        #expect(notes { $0.keepsOpen = true; $0.stepId = SdkSidecarStorageMoveStepUnpaid }.isEmpty)
    }

    /// The settings have arrived, and the rest is on the device that has it.
    @Test func beforeThePaymentTheFilesAreWhereTheyWere() {
        let here = StorageMoveWords.unpaid(move { $0.stepId = SdkSidecarStorageMoveStepUnpaid })
        let there = StorageMoveWords.unpaid(move {
            $0.stepId = SdkSidecarStorageMoveStepUnpaid
            $0.elsewhere()
        })
        #expect(here != there)
        #expect(there.contains("Pocket"))
    }

    // MARK: when it failed

    /// The core's own words are English.
    @Test func aFailedMoveToOurServersSaysNothingInEnglishOfTheCores() {
        func words(_ errorId: String, reasonId: String = "upgrade") -> String {
            StorageMoveWords.failed(move {
                $0.stepId = SdkSidecarStorageMoveStepFailed
                $0.errorId = errorId
                $0.errorText = "the core's own"
                $0.reasonId = reasonId
            })
        }
        #expect(words("STORAGE_NO_ROOM") == sidecarText("storage_move_no_room"))
        #expect(words("STORAGE_REFUSED") == sidecarText("storage_move_blocked_refused"))
        #expect(words("new") == sidecarText("storage_move_stopped"))
        #expect(words("new", reasonId: "designated") == "the core's own")
    }

    @Test func noRoomIsSaidOnce() {
        func notes(_ errorId: String) -> [String] {
            StorageMoveWords.notes(move {
                $0.stepId = SdkSidecarStorageMoveStepFailed
                $0.hasNoRoom = true
                $0.errorId = errorId
            })
        }
        #expect(notes("STORAGE_NO_ROOM").isEmpty)
        #expect(notes("") == [sidecarText("storage_move_no_room")])
    }

    // MARK: a device that is lost

    @Test func goingOnWithoutADeviceSaysWhatIsGone() {
        func lost(_ change: (inout Facts) -> Void) -> StorageMoveWords.Lost {
            StorageMoveWords.lost(move {
                $0.stepId = SdkSidecarStorageMoveStepLost
                $0.heardAt = Date(timeIntervalSince1970: 1_766_600_000)
                $0.elsewhere()
                change(&$0)
            })
        }
        let files = lost { _ in }
        #expect(files.title.contains("Pocket"))
        #expect(files.gone.contains("Pocket"))
        #expect(files.body.contains("Pocket"))
        #expect(files.changes == nil)
        #expect(lost { $0.hasLostChanges = true }.changes != nil)
        // one without a name is still a device
        #expect(!lost { $0.doneByName = "" }.title.contains("\u{2068}\u{2069}"))
    }

    /// What is gone stays gone: the press waits until all of it was read.
    @Test @MainActor func goingOnWithoutItWaitsForItsEnd() {
        let sheet = StorageMoveLostSheet(move: move(), isBusy: false, isEnabled: true, onWait: {}, onGoOn: {})
        #expect(sheet.goOn.needsAll)
        #expect(sheet.goOn.isDanger)
        #expect(sheet.goOn.isEnabled)
    }

    /// A step of a newer sdk has no act here.
    @Test func aNewStepHasNoAct() {
        #expect(StorageMoveWords.knownStepIds.contains(SdkSidecarStorageMoveStepPaused))
        #expect(!StorageMoveWords.knownStepIds.contains("new step"))
    }
}
