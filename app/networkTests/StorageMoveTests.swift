//
//  StorageMoveTests.swift
//  networkTests
//
//  The lists of a move's page, the question that comes before a button acts, and
//  the device's own lock (decisions 1292, 1322 and 1341). What the page says is
//  the sdk's (StorageLineTests).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct StorageMoveTests {
    private func move(
        _ stepId: String = SdkSidecarStorageMoveStepMoving, keepsOpen: Bool = false, waitsForId: String = "",
        doneByName: String = "", supportId: String = "", canStart: Bool = false, lines: [StorageLine] = []
    ) -> StorageMoveScreen.Move {
        .init(
            key: "m", stepId: stepId, from: .init(id: "d", storeId: SdkSidecarStorageStoreIsland, name: ""),
            to: .init(id: SdkSidecarStorageMoveToHosted, storeId: SdkSidecarStorageStoreHosted, name: ""), places: [],
            planVersion: 3, byteCount: 4_000_000, roomByteCount: nil, hasNoRoom: false, remainingMillis: 0, lines: lines,
            doneByName: doneByName, waitsForId: waitsForId, keepsOpen: keepsOpen, supportId: supportId,
            canStart: canStart, canPause: false, canResume: false, notHereId: ""
        )
    }

    private func device(_ name: String, _ stateId: String, waitsForId: String = "") -> StorageMoveScreen.Move.Device {
        .init(
            id: name, name: name, isThisDevice: name.isEmpty, stateId: stateId, waitsForId: waitsForId,
            byteCount: 8_000_000, movedByteCount: 2_000_000
        )
    }

    // MARK: a yes

    /// The offer and the second device's own yes are read whole before the press.
    @Test func whatMeansALotIsReadWhole() {
        #expect(move(SdkSidecarStorageMoveStepOffer).isAsked)
        #expect(move(SdkSidecarStorageMoveStepAsk).isAsked)
        #expect(!move(SdkSidecarStorageMoveStepReview).isAsked)
        #expect(!move(SdkSidecarStorageMoveStepMoving).isAsked)
    }

    private func question(_ button: StorageButton, _ move: StorageMoveScreen.Move) -> StorageMoveQuestion {
        StorageMoveQuestion(button: button, move: move, isBusy: false, isEnabled: true, onStay: {}, onAct: {})
    }

    /// What is gone stays gone: the press waits until all of it was read, and
    /// leaving it as it is has the sdk's words, or Cancel.
    @Test @MainActor func aQuestionWaitsForItsEnd() {
        let lost = StorageButton(
            actionId: SdkSidecarStorageActionGoOnWithout, wordId: "storage_move_lost_go_on", isDanger: true,
            question: [
                .init(wordId: "storage_move_lost_title", toneId: SdkSidecarStorageLineToneTitle, name: "Pocket"),
                .init(wordId: "storage_move_lost_gone", toneId: SdkSidecarStorageLineToneCaution, name: "Pocket"),
            ],
            stayWordId: "storage_move_lost_wait", asksPresence: true
        )
        let asked = question(lost, move(SdkSidecarStorageMoveStepLost))
        #expect(asked.act.needsAll && asked.act.isDanger && asked.act.isEnabled)
        #expect(asked.stay.label == sidecarText("storage_move_lost_wait"))
        // the lock asks the same
        #expect(StorageMoveWords.prompt(lost, of: move()) == sidecarText("storage_move_lost_title", sidecarName("Pocket")))
        let cancel = StorageButton(actionId: SdkSidecarStorageActionCancel, wordId: "storage_move_cancel")
        #expect(question(cancel, move()).stay.label == String(localized: "Cancel"))
        // without a question, what the page is about
        let title = StorageLine(wordId: "storage_home_row", toneId: SdkSidecarStorageLineToneTitle)
        #expect(StorageMoveWords.prompt(cancel, of: move(lines: [title])) == sidecarText("storage_home_row"))
        #expect(StorageMoveWords.prompt(cancel, of: move()) == sidecarText("storage_move_title"))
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

    /// What it waits for and its end are said without being asked, and what it
    /// does right now isn't.
    @Test func aChangeIsSaid() {
        let waits = StorageLine(wordId: "storage_move_wait_server", toneId: SdkSidecarStorageLineToneWaiting)
        let copies = StorageLine(wordId: "storage_move_copying", toneId: SdkSidecarStorageLineToneTitle)
        #expect(StorageMoveWords.news(move(lines: [waits])) == sidecarText("storage_move_wait_server"))
        #expect(StorageMoveWords.news(move(lines: [copies])) == nil)
    }

    /// Why a device can't be chosen is said in place of when it was heard from.
    @Test func aPlaceSaysWhyItCantBeChosen() {
        func about(_ blockedId: String) -> String? {
            StorageMoveWords.about(.init(
                id: "a", storeId: SdkSidecarStorageStoreNetwork, name: "Pocket", isPhone: true, blockedId: blockedId,
                heardAt: Date(timeIntervalSinceNow: -7200)
            ))
        }
        #expect(about(SdkSidecarStorageMoveBlockedAway) == sidecarText("storage_device_blocked_away", sidecarName("Pocket")))
        #expect(about("") != about(SdkSidecarStorageMoveBlockedAway))
        #expect(about("") != nil && about("new") == about(""))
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

    /// The screen stays on only while this app moves something, and may go off
    /// as soon as it waits.
    @Test func theScreenStaysOnOnlyWhileThisAppMoves() {
        for stepId in [SdkSidecarStorageMoveStepAccount, SdkSidecarStorageMoveStepMoving] {
            #expect(move(stepId, keepsOpen: true).needsScreen)
            #expect(!move(stepId).needsScreen)
            #expect(!move(stepId, keepsOpen: true, waitsForId: SdkSidecarStorageMoveWaitsForUnmetered).needsScreen)
        }
        let others = [
            SdkSidecarStorageMoveStepOffer, SdkSidecarStorageMoveStepUnpaid, SdkSidecarStorageMoveStepPaused,
            SdkSidecarStorageMoveStepFailed, SdkSidecarStorageMoveStepLost, SdkSidecarStorageMoveStepDone,
        ]
        #expect(others.allSatisfy { !move($0, keepsOpen: true).needsScreen })
    }

    /// The person reads it before it goes out: which device, and a reason that
    /// holds no name of a file.
    @Test @MainActor func aMessageToSupportNamesTheDeviceAndTheReason() {
        let here = StorageMoveWords.toSupport(move(supportId: SdkSidecarStorageMoveStepFailed))
        #expect(here.contains(String(localized: "This device")))
        #expect(here.contains(SdkSidecarStorageMoveStepFailed))
        let there = StorageMoveWords.toSupport(move(doneByName: "Pocket", supportId: SdkSidecarStorageMoveStepFailed))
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

    /// What can only be read meanwhile is named before the yes: each repo whose
    /// changes wait until it is there.
    @Test func whatIsClosedMeanwhileIsNamed() {
        func repo(_ name: String, isWhole: Bool) -> StorageMoveScreen.Repo {
            .init(
                id: name, version: 1, name: name, kindId: "general", stateId: "", byteCount: 1, isWholeArrival: isWhole,
                text: ""
            )
        }
        let asked = move(SdkSidecarStorageMoveStepReview, canStart: true)
        let words = StorageMoveWords.wholeArrivals([repo("notes", isWhole: true), repo("photos", isWhole: false)], in: asked)
        #expect(words?.contains("notes") == true && words?.contains("photos") == false)
        #expect(StorageMoveWords.wholeArrivals([repo("photos", isWhole: false)], in: asked) == nil)
        #expect(StorageMoveWords.wholeArrivals([repo("notes", isWhole: true)], in: move()) == nil)
    }

    // MARK: a device that is lost

    /// What can't be kept is named, with why.
    @Test func whatCantBeKeptIsNamed() {
        var second = move(SdkSidecarStorageMoveStepLost, doneByName: "Pocket")
        second.left = [.init(id: "7", name: "notes", isKeyless: true), .init(id: "8", name: "", isKeyless: false)]
        #expect(StorageMoveWords.reason(second.left[0], in: second).contains("Pocket"))
        #expect(StorageMoveWords.reason(second.left[1], in: second) == sidecarText("storage_move_left_broken"))
        #expect(StorageMoveWords.name(second.left[1]).contains("8"))
        #expect(StorageMoveWords.lostStop(second) == StorageMoveWords.leftTitle(second))
    }

    /// Which devices may still have the keys is said by name.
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
        let first = move(SdkSidecarStorageMoveStepLost, doneByName: "Pocket")
        var asked = first
        asked.turnOn = turnOn
        #expect(StorageMoveWords.lostStop(first) == nil)
        #expect(StorageMoveWords.lostStop(asked) == sidecarText("storage_move_turn_on_first"))
    }
}
