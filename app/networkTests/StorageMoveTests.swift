//
//  StorageMoveTests.swift
//  networkTests
//
//  What the page of a move says, above all of one to our servers: the offer,
//  what it waits for, whose move it is, each device's part, and the device that
//  is lost (decisions 1292, 1322 and 1341).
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
            blockedId: facts.blockedId, blockedName: "Desk", needByteCount: facts.needByteCount, planId: facts.planId,
            needsSecond: facts.needsSecond, devices: facts.devices, waitsForName: "Fix the login",
            waitsForCount: facts.waitsForCount, phaseId: facts.phaseId, trashNames: facts.trashNames,
            reconnectNames: facts.reconnectNames, keptByteCount: facts.keptByteCount,
            includedByteCount: facts.includedByteCount, monthNanoUsd: facts.monthNanoUsd,
            needNanoUsd: 2_500_000_001, supportId: facts.supportId, hasLostChanges: facts.hasLostChanges,
            graceEndsAt: nil,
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
        var needByteCount: Int64 = 0
        var planId = SdkSidecarStorageMovePlanTeam
        var needsSecond = false
        var devices: [StorageMoveScreen.Move.Device] = []
        var waitsForCount: Int64 = 1
        var phaseId = ""
        var trashNames: [String] = []
        var reconnectNames: [String] = []
        var keptByteCount: Int64 = 0
        var includedByteCount: Int64 = 0
        var monthNanoUsd: Int64 = 0
        var supportId = ""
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

    private func device(
        _ name: String, _ stateId: String, waitsForId: String = "", isLetIn: Bool = false, pairedAt: Date? = nil
    ) -> StorageMoveScreen.Move.Device {
        .init(
            id: name, name: name, isThisDevice: name.isEmpty, stateId: stateId, waitsForId: waitsForId,
            byteCount: 8_000_000, movedByteCount: 2_000_000, isLetIn: isLetIn, pairedAt: pairedAt
        )
    }

    // MARK: the offer

    private func offer(_ change: (inout Facts) -> Void = { _ in }) -> [String] {
        StorageMoveWords.offer(move(change)).map(\.text)
    }

    /// What isn't known isn't said, and that there is no way back always is.
    @Test func theOfferSaysAllThatTheYesMeans() {
        let least = offer()
        #expect(least.count == 6)
        #expect(least.last == sidecarText("storage_move_offer_no_way_back"))
        #expect(least.contains(sidecarText("storage_move_offer_files")))
        #expect(least.contains(sidecarText("storage_move_offer_plan_end")))
        let whole = offer {
            $0.remainingMillis = 20 * 60_000
            $0.includedByteCount = 10_000_000_000
            $0.monthNanoUsd = 1_250_000_000
            $0.needsSecond = true
        }
        #expect(whole.count == 9)
        #expect(whole.contains { $0.contains("20") })
        #expect(whole.contains { $0.contains("1.25") })
        #expect(whole.contains(sidecarText("storage_move_offer_included", sidecarSize(10_000_000_000))))
        #expect(!whole.contains(sidecarText("storage_move_offer_files")))
    }

    /// On Pro nothing is paid for: the files follow at once, and no line and no
    /// button speaks of a payment.
    @Test func proIsOfferedWithoutAPayment() {
        let pro = move { $0.planId = SdkSidecarStorageMovePlanPro }
        let team = move()
        #expect(StorageMoveWords.offerTitle(pro) != StorageMoveWords.offerTitle(team))
        #expect(StorageMoveWords.offerAction(pro) != StorageMoveWords.offerAction(team))
        #expect(StorageMoveWords.offerEnd(pro).contains(StorageMoveWords.offerAction(pro)))
        #expect(StorageMoveWords.offerEnd(team).contains(StorageMoveWords.offerAction(team)))
        #expect(offer { $0.planId = SdkSidecarStorageMovePlanPro }.contains(sidecarText("storage_move_offer_files_pro")))
        // what the plan includes stands in the first line, or no such line does
        let first = offer {
            $0.planId = SdkSidecarStorageMovePlanPro
            $0.includedByteCount = 10_000_000_000
        }.first
        #expect(first?.contains(sidecarSize(10_000_000_000)) == true)
        #expect(first?.contains(sidecarSize(4_000_000)) == true)
        #expect(offer { $0.planId = SdkSidecarStorageMovePlanPro }.first == sidecarText("storage_move_offer_settings"))
    }

    /// Where the app does the moving, it has to stay open: on a Mac too.
    @Test func theOfferSaysToKeepTheAppOpenWhereItDoesTheMoving() {
        let app = offer { $0.keepsOpen = true }
        #expect(app.contains(sidecarText("storage_move_offer_keep_open")))
        #expect(!app.contains(sidecarText("storage_move_offer_keep_on")))
        #expect(offer().contains(sidecarText("storage_move_offer_keep_on")))
    }

    /// The yes gives just the devices that stand there full access.
    @Test func theOfferNamesEachDeviceThatItLetsIn() {
        let paired = Date(timeIntervalSince1970: 1_766_600_000)
        let lines = StorageMoveWords.offer(move {
            $0.devices = [
                device("", SdkSidecarStorageMoveDeviceWaiting),
                device("Laptop", SdkSidecarStorageMoveDeviceWaiting, isLetIn: true, pairedAt: paired),
                device("Tablet", SdkSidecarStorageMoveDeviceNone, isLetIn: true),
            ]
        })
        let letIn = ["Laptop", "Tablet"].map { sidecarText("storage_move_offer_let_in", sidecarName($0)) }
        #expect(lines.filter { letIn.contains($0.text) }.count == 2)
        #expect(lines.first { $0.text == letIn[0] }?.note != nil)
        #expect(lines.first { $0.text == letIn[1] }?.note == nil)
        // only one with a storage of its own follows, and this device doesn't
        let follows = lines.filter { $0.text == sidecarText("storage_move_offer_follows", sidecarName("Laptop")) }
        #expect(follows.count == 1)
        #expect(lines.count == offer().count + 3)
    }

    @Test func eachBlockSaysWhy() {
        let ids = [
            SdkSidecarStorageMoveBlockedDevice, SdkSidecarStorageMoveBlockedOwner, SdkSidecarStorageMoveBlockedUpdate,
            SdkSidecarStorageMoveBlockedLetIn, SdkSidecarStorageMoveBlockedRepoAdmin, SdkSidecarStorageMoveBlockedRoom,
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
        let room = StorageMoveWords.blocked(move {
            $0.blockedId = SdkSidecarStorageMoveBlockedRoom
            $0.needByteCount = 3_000_000
        })
        #expect(room?.contains(sidecarSize(3_000_000)) == true)
        // the storage is on the device that can move it, and not on this one
        let there = StorageMoveWords.offerThere(move { $0.blockedId = SdkSidecarStorageMoveBlockedDevice })
        #expect(there?.contains("Desk") == true)
        #expect(StorageMoveWords.offerThere(move { $0.blockedId = SdkSidecarStorageMoveBlockedBusy }) == nil)
    }

    /// The yes names what was shown, and waits until all of it was on the
    /// screen: there is no way back.
    @Test @MainActor func theOffersYesWaitsForItsEnd() {
        let offered = StorageMoveOffer(
            move: move { $0.canStart = true }, screen: StorageMoveScreen(), controller: nil, lock: StorageMoveLock(),
            onLeave: {}, onSupport: {}
        )
        #expect(offered.agree.needsAll)
        // no controller to tell
        #expect(!offered.agree.isEnabled)
    }

    // MARK: the second device's own yes

    /// What the person loses with the yes is said before it, whatever isn't known
    /// is left out, and nothing here speaks of a move that has begun.
    @Test func theSecondDeviceSaysWhatItsYesCosts() {
        func asked(_ change: @escaping (inout Facts) -> Void = { _ in }) -> StorageMoveWords.Ask {
            StorageMoveWords.ask(move {
                $0.stepId = SdkSidecarStorageMoveStepAsk
                change(&$0)
            })
        }
        #expect(asked().title == sidecarText("storage_move_ask_title"))
        #expect(asked().joins == sidecarText("storage_move_ask_body", sidecarSize(4_000_000)))
        #expect(asked().costs.isEmpty)
        #expect(asked().stays == sidecarText("storage_move_offer_keep_on"))
        #expect(asked { $0.keepsOpen = true }.stays == sidecarText("storage_move_offer_keep_open"))
        let both = asked {
            $0.trashNames = ["Old notes"]
            $0.reconnectNames = ["Calendar"]
        }
        #expect(both.costs.count == 2)
        #expect(both.costs.first?.contains("Old notes") == true)
        #expect(both.costs.last?.contains("Calendar") == true)
        // another name is another question
        #expect(both != asked { $0.trashNames = ["Old notes"] })
    }

    /// The question can come once more after a yes, with who can read it there.
    @Test func whoReadsAndWhoCantDeliverIsAskedToo() {
        var known = move { $0.reconnectNames = ["Calendar"] }
        known.depositingNames = ["Backup"]
        var read = known
        read.readerNames = ["Mia"]
        #expect(StorageMoveWords.ask(known).costs.count == 2)
        #expect(StorageMoveWords.ask(known).costs.last?.contains("Backup") == true)
        #expect(StorageMoveWords.ask(read).costs.last?.contains("Mia") == true)
        #expect(StorageMoveWords.ask(read) != StorageMoveWords.ask(known))
    }

    @Test @MainActor func theSecondDevicesYesWaitsForItsEnd() {
        let asked = StorageMoveAsk(
            move: move { $0.canStart = true }, screen: StorageMoveScreen(), controller: nil, lock: StorageMoveLock(),
            onLeave: {}
        )
        #expect(asked.agree.needsAll)
        // no controller to tell
        #expect(!asked.agree.isEnabled)
    }

    /// The act follows the lock's yes. A lock that was closed leaves everything as
    /// it was, and a second press while it asks is none.
    @Test @MainActor func onlyAnOpenedLockActs() async {
        for isThere in [true, false] {
            var steps: [String] = []
            let lock = StorageMoveLock { reason, _ in
                steps.append(reason)
                return isThere
            }
            let host = SidecarHost()
            lock.ask("first", on: host) { steps.append("act") }
            #expect(lock.isAsking)
            lock.ask("second", on: host) { steps.append("again") }
            while lock.isAsking {
                await Task.yield()
            }
            #expect(steps == ["first"] + (isThere ? ["act"] : []))
        }
    }

    // MARK: while it moves

    @Test func whatItWaitsForIsSaid() {
        let ids = [
            SdkSidecarStorageMoveWaitsForConnection, SdkSidecarStorageMoveWaitsForUnmetered,
            SdkSidecarStorageMoveWaitsForRoom, SdkSidecarStorageMoveWaitsForServer, SdkSidecarStorageMoveWaitsForCredit,
            SdkSidecarStorageMoveWaitsForPayment, SdkSidecarStorageMoveWaitsForApproval,
            SdkSidecarStorageMoveWaitsForSession,
        ]
        let words = ids.compactMap { id in StorageMoveWords.activity(move { $0.waitsForId = id }) }
        #expect(Set(words).count == ids.count)
        #expect(StorageMoveWords.activity(move()) == nil)
        // what is left to send
        #expect(words[1].contains(sidecarSize(3_000_000)))
        // up to the cent: with less it would go on waiting
        #expect(words[4].contains("2.51"))
        #expect(StorageMoveWords.missing(nanoUsd: 2_500_000_000) == StorageMoveWords.missing(nanoUsd: 2_490_000_001))
        // the sessions beside the first are counted
        let sessions = StorageMoveWords.activity(move {
            $0.waitsForId = SdkSidecarStorageMoveWaitsForSession
            $0.waitsForCount = 3
        })
        #expect(sessions?.contains("Fix the login") == true)
        #expect(sessions?.contains("2") == true)
    }

    /// The person's second device says what happens on it, once nothing is
    /// waited for.
    @Test func theSecondDeviceSaysWhatHappensOnIt() {
        let ids = [
            SdkSidecarStorageMovePhaseWait, SdkSidecarStorageMovePhaseSwitch, SdkSidecarStorageMovePhaseTogether,
        ]
        let words = ids.compactMap { id in StorageMoveWords.activity(move { $0.phaseId = id }) }
        #expect(Set(words).count == ids.count)
        #expect(StorageMoveWords.activity(move { $0.phaseId = SdkSidecarStorageMovePhaseFiles }) == nil)
        #expect(
            StorageMoveWords.activity(move {
                $0.phaseId = SdkSidecarStorageMovePhaseSwitch
                $0.waitsForId = SdkSidecarStorageMoveWaitsForServer
            }) == sidecarText("storage_move_wait_server")
        )
    }

    /// What is in the trash is said while it can still be restored.
    @Test func theTrashIsSaidWhileItCanBeRestored() {
        func trash(_ phaseId: String) -> String? {
            StorageMoveWords.trash(move {
                $0.phaseId = phaseId
                $0.trashNames = ["Notes", "Photos"]
            })
        }
        for phaseId in [SdkSidecarStorageMovePhaseWait, SdkSidecarStorageMovePhaseFiles] {
            #expect(trash(phaseId)?.contains("Notes") == true)
            #expect(trash(phaseId)?.contains("Photos") == true)
        }
        #expect(trash(SdkSidecarStorageMovePhaseSwitch) == nil)
        #expect(StorageMoveWords.trash(move { $0.phaseId = SdkSidecarStorageMovePhaseWait }) == nil)
    }

    @Test func eachDevicesPartIsSaid() {
        let states = [
            device("a", SdkSidecarStorageMoveDeviceMoving),
            device("a", SdkSidecarStorageMoveDeviceWaiting, waitsForId: SdkSidecarStorageMoveWaitsForDevice),
            device("a", SdkSidecarStorageMoveDeviceWaiting), device("a", SdkSidecarStorageMoveDevicePaused),
            device("a", SdkSidecarStorageMoveDeviceFailed), device("a", SdkSidecarStorageMoveDeviceMoved),
        ]
        let words = states.compactMap(StorageMoveWords.deviceState)
        #expect(Set(words).count == states.count)
        #expect(words[0].contains(sidecarSize(2_000_000)))
        #expect(words[0].contains(sidecarSize(8_000_000)))
        #expect(StorageMoveWords.deviceState(device("a", SdkSidecarStorageMoveDeviceNone)) == nil)
        #expect(StorageMoveWords.deviceName(device("", SdkSidecarStorageMoveDeviceMoving)) == String(localized: "This device"))
    }

    /// "This device is almost full" is of the device that does the moving, and
    /// the person may read it on another.
    @Test func anotherDevicesNeedIsNotSaidOfThisOne() {
        let id = SdkSidecarStorageMoveWaitsForRoom
        let here = StorageMoveWords.activity(move { $0.waitsForId = id })
        let there = StorageMoveWords.activity(move {
            $0.waitsForId = id
            $0.elsewhere()
        })
        #expect(there != here)
        #expect(there?.contains("Pocket") == true)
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
        // one that is paused goes on only there
        #expect(
            notes { $0.elsewhere(); $0.stepId = SdkSidecarStorageMoveStepPaused }
                == [sidecarText("storage_move_open_there", name)]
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
        let there = StorageMoveWords.failed(move {
            $0.stepId = SdkSidecarStorageMoveStepFailed
            $0.errorId = "STORAGE_NO_ROOM"
            $0.elsewhere()
        })
        #expect(there == sidecarText("storage_move_stopped_there", sidecarName("Pocket")))
    }

    /// The person reads it before it goes out: which device, and a reason that
    /// holds no name of a file.
    @Test @MainActor func aMessageToSupportNamesTheDeviceAndTheReason() {
        let here = StorageMoveWords.toSupport(move { $0.supportId = SdkSidecarStorageMoveStepFailed })
        #expect(here.contains(String(localized: "This device")))
        #expect(here.contains(SdkSidecarStorageMoveStepFailed))
        let there = StorageMoveWords.toSupport(move {
            $0.supportId = SdkSidecarStorageMoveStepFailed
            $0.elsewhere()
        })
        #expect(there.contains("Pocket"))

        let offer = SupportOffer()
        #expect(offer.take(after: "") == nil)
        offer.write(here)
        #expect(offer.take(after: "Hello") == "Hello\n\n\(here)")
        // once, and never twice in the field
        #expect(offer.take(after: "") == nil)
        offer.write(here)
        #expect(offer.take(after: here) == nil)
    }

    @Test func noRoomIsSaidOnce() {
        func notes(_ errorId: String) -> [String] {
            StorageMoveWords.notes(move {
                $0.stepId = SdkSidecarStorageMoveStepFailed
                $0.hasNoRoom = true
                $0.errorId = errorId
            })
        }
        let works = sidecarText("storage_move_still_works")
        #expect(notes("STORAGE_NO_ROOM") == [works])
        #expect(notes("") == [sidecarText("storage_move_no_room"), works])
    }

    /// What stayed on the device, and what the person connects again.
    @Test func aFinishedMoveSaysWhatIsLeftToDo() {
        let notes = StorageMoveWords.notes(move {
            $0.stepId = SdkSidecarStorageMoveStepDone
            $0.keptByteCount = 3_000_000
            $0.reconnectNames = ["GitHub"]
        })
        #expect(notes.count == 2)
        #expect(notes[0].contains(sidecarSize(3_000_000)))
        #expect(notes[1].contains("GitHub"))
        #expect(StorageMoveWords.notes(move { $0.stepId = SdkSidecarStorageMoveStepDone }).isEmpty)
    }

    /// What can only be read meanwhile: one repo while the move waits, and
    /// before the yes each whose changes wait until it is there.
    @Test func whatIsClosedMeanwhileIsNamed() {
        var waiting = move { $0.stepId = SdkSidecarStorageMoveStepMoving }
        waiting.closedName = "notes"
        #expect(StorageMoveWords.notes(waiting).first == sidecarText("storage_move_closed", sidecarName("notes")))

        func repo(_ name: String, isWhole: Bool) -> StorageMoveScreen.Repo {
            .init(
                id: name, version: 1, name: name, kindId: "general", stateId: "", byteCount: 1, isWholeArrival: isWhole,
                text: ""
            )
        }
        let asked = move {
            $0.stepId = SdkSidecarStorageMoveStepReview
            $0.canStart = true
        }
        let words = StorageMoveWords.wholeArrivals([repo("notes", isWhole: true), repo("photos", isWhole: false)], in: asked)
        #expect(words?.contains("notes") == true && words?.contains("photos") == false)
        #expect(StorageMoveWords.wholeArrivals([repo("photos", isWhole: false)], in: asked) == nil)
        #expect(StorageMoveWords.wholeArrivals([repo("notes", isWhole: true)], in: waiting) == nil)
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
        #expect(files.gone?.contains("Pocket") == true)
        #expect(files.body.contains("Pocket"))
        #expect(files.changes == nil)
        #expect(lost { $0.hasLostChanges = true }.changes != nil)
        // one without a name is still a device
        #expect(!lost { $0.doneByName = "" }.title.contains("\u{2068}\u{2069}"))
    }

    /// What can't be kept is named, and giving it up is a question of its own.
    @Test func whatCantBeKeptIsAskedOnceMore() {
        let first = move {
            $0.stepId = SdkSidecarStorageMoveStepLost
            $0.elsewhere()
        }
        var second = first
        second.left = [.init(id: "7", name: "notes", isKeyless: true), .init(id: "8", name: "", isKeyless: false)]
        let asked = StorageMoveWords.lost(second)
        #expect(asked != StorageMoveWords.lost(first))
        #expect(asked.title == sidecarText("storage_move_left_ask"))
        #expect(asked.left.count == 2 && asked.gone == nil)
        #expect(StorageMoveWords.reason(second.left[0], in: second).contains("Pocket"))
        #expect(StorageMoveWords.reason(second.left[1], in: second) == sidecarText("storage_move_left_broken"))
        #expect(StorageMoveWords.name(second.left[1]).contains("8"))
        // the lock says how many are given up
        #expect(StorageMoveWords.lostPrompt(first) == StorageMoveWords.lost(first).title)
        #expect(StorageMoveWords.lostPrompt(second).contains("2"))
    }

    /// Which devices may still have the keys is said by name, and the question
    /// stays the first one: giving nothing up is no second yes.
    @Test func theDevicesToTurnOnAreNamed() {
        let turnOn: [StorageMoveScreen.Move.TurnOn] = [
            .init(id: "1", name: "Den", isPhone: false, heardAt: Date(timeIntervalSinceNow: -3600)),
            .init(id: "2", name: "", isPhone: true, heardAt: nil),
        ]
        #expect(StorageMoveWords.name(turnOn[0]).contains("Den"))
        #expect(StorageMoveWords.facts(turnOn[0]) != nil)
        #expect(!StorageMoveWords.name(turnOn[1]).contains("\u{2068}\u{2069}"))
        // a phone that is on isn't enough
        #expect(StorageMoveWords.facts(turnOn[1]) == sidecarText("storage_move_turn_on_phone"))
        let first = move {
            $0.stepId = SdkSidecarStorageMoveStepLost
            $0.elsewhere()
        }
        var asked = first
        asked.turnOn = turnOn
        #expect(StorageMoveWords.lost(asked) == StorageMoveWords.lost(first))
        #expect(StorageMoveWords.lostStop(first) == nil)
        #expect(StorageMoveWords.lostStop(asked) == sidecarText("storage_move_turn_on_first"))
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
