//
//  OtherDevicesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Taking a device away: what the person is asked and told before and after,
/// by the sdk's ids.
struct OtherDevicesTests {

    /// A plan's page, as the sdk gives it.
    private func revocation(_ set: (SdkSidecarDeviceRevocation) -> Void = { _ in }) throws -> OtherDevicesScreen.Revocation {
        let given = SdkSidecarDeviceRevocation()
        given.stepId = SdkSidecarRevokeStepPlan
        given.deviceName = "Old laptop"
        let list = SdkSidecarListWindow()
        list.reset = true
        given.list = list
        set(given)
        return try #require(OtherDevicesController.next(nil, given))
    }

    // MARK: its notes and settings

    @Test func theQuestionStandsWithNoAnswerChosen() throws {
        let asked = try revocation {
            $0.reasonId = SdkSidecarRevokeLost
            $0.asksKeep = true
            $0.keepAtMillis = 1_700_000_000_000
        }
        #expect(asked.asksKeep)
        // the sdk lets nobody remove it before there is an answer
        #expect(!asked.canRevoke)
        #expect(asked.keepAt == Date(timeIntervalSince1970: 1_700_000_000))
        let options = OtherDevicesWords.keepOptions(isUnread: asked.isKeepUnread)
        #expect(options.map(\.id) == [SdkSidecarRevokeKeepAll, SdkSidecarRevokeKeepLeave])
        #expect(options.map(\.label) == [sidecarText("other_device_keep_yes"), sidecarText("other_device_keep_no")])
        #expect(!options.contains { $0.id == asked.keepId })
        #expect(options.last?.detail == sidecarText("other_device_keep_no_line"))

        let answered = try revocation {
            $0.asksKeep = true
            $0.keepId = SdkSidecarRevokeKeepLeave
            $0.canRevoke = true
        }
        #expect(answered.keepId == SdkSidecarRevokeKeepLeave)
        #expect(answered.canRevoke)
    }

    /// Of one that is lost or stolen nothing is kept, and nobody is asked.
    @Test func aLostDeviceIsNotAskedAbout() throws {
        let lost = try revocation {
            $0.reasonId = SdkSidecarRevokeCompromise
            $0.canRevoke = true
        }
        #expect(!lost.asksKeep)
        #expect(lost.canRevoke)
    }

    @Test func whatCouldNotBeReadCannotBeKept() {
        #expect(OtherDevicesWords.keepOptions(isUnread: true).map(\.id) == [SdkSidecarRevokeKeepLeave])
        #expect(OtherDevicesWords.keepOptions(isUnread: false, isEnabled: false).allSatisfy { !$0.isEnabled })
    }

    @Test func whatCameOfThemStandsUnderTheOutcome() {
        func words(_ keptId: String) -> [String]? {
            OtherDevicesWords.outcome(SdkSidecarRevokeOutcomeDone, name: "Old laptop", keptId: keptId)?
                .split(separator: "\n").map(String.init)
        }
        #expect(words(SdkSidecarRevokeKeptNone)?.count == 1)
        #expect(words(SdkSidecarRevokeKeptAll)?.last == sidecarText("other_device_keep_done"))
        #expect(words(SdkSidecarRevokeKeptSaving)?.last == sidecarText("other_device_keep_saving"))
        #expect(words(SdkSidecarRevokeKeptNot)?.last == sidecarText("other_device_keep_not_now"))
        #expect(words(SdkSidecarRevokeKeptNot)?.count == 2)
        #expect(OtherDevicesWords.outcome(
            SdkSidecarRevokeOutcomeNone, name: "", keptId: SdkSidecarRevokeKeptAll
        ) == nil)
    }

    @Test func theDevicesRowSaysItUntilTheyAreSaved() {
        func about(isKeepSaving: Bool = false, isNotKept: Bool = false) -> String? {
            OtherDevicesWords.about(.init(
                id: "a", version: 1, name: "Old laptop", stateId: SdkSidecarDeviceRevoked, addedAt: nil,
                canRevoke: false, isKeepSaving: isKeepSaving, isNotKept: isNotKept
            ))
        }
        #expect(about() == nil)
        #expect(about(isKeepSaving: true) == sidecarText("other_device_keep_saving"))
        #expect(about(isNotKept: true)?.contains("Old laptop") == true)
    }

    /// Each setting that wasn't kept is named as the page of settings to
    /// confirm names it.
    @Test func theSettingsToSetAgainHaveNames() {
        for key in [SdkSidecarSettingApprovals, SdkSidecarSettingModelsEgress] {
            #expect(!SettingsToConfirmWords.label(key).isEmpty)
            #expect(SettingsToConfirmWords.label(key) != key)
        }
    }

    // MARK: the files that it brought in

    private let moved = Date(timeIntervalSince1970: 1_700_000_012.345)

    @Test func theLostFilesAreNamedBeforeAndInTheLastQuestion() throws {
        let losing = try revocation {
            $0.reasonId = SdkSidecarRevokeCompromise
            $0.lossId = "loss"
            $0.lostProjectCount = 3
            $0.lostOtherCount = 2
            $0.lossHintId = SdkSidecarRevokeLossHintLater
            $0.keepsFromMillis = 1_700_000_012_345
            $0.canRevoke = true
        }
        let lost = try #require(losing.lost)
        #expect(lost.id == "loss")
        // no line for what there is none of
        #expect(OtherDevicesWords.lostFiles(lost).map(\.label) == [
            sidecarText("other_device_files_projects"), sidecarText("other_device_files_other"),
        ])
        #expect(OtherDevicesWords.lossHint(lost, keepsFrom: losing.keepsFrom) == sidecarText(
            "other_device_files_keep", OtherDevicesWords.time(OtherDevicesWords.wholeMinute(moved))
        ))
        let question = OtherDevicesWords.confirmation(losing)
        #expect(question.contains(sidecarText("other_device_files_title")))
        #expect(question.contains(sidecarText("other_device_files_projects")))
        #expect(!question.contains(sidecarText("other_device_files_vaults")))

        let harmless = try revocation { $0.reasonId = SdkSidecarRevokeCompromise }
        #expect(harmless.lost == nil)
        #expect(!OtherDevicesWords.confirmation(harmless).contains(sidecarText("other_device_files_title")))
    }

    /// An alarm's answer names no later time: it would spare a device that
    /// somebody else let in.
    @Test func anAlarmsPlanNamesNoTime() {
        let lost = OtherDevicesScreen.LostFiles(id: "loss", vaultCount: 1, hintId: SdkSidecarRevokeLossHintForeign)
        #expect(OtherDevicesWords.lossHint(lost, keepsFrom: moved) == sidecarText("other_device_files_foreign"))
        #expect(OtherDevicesWords.lossHint(.init(id: "loss"), keepsFrom: moved) == nil)
    }

    /// The day's first minute could lose files by a time that nobody chose.
    @Test func theTimeStartsNoEarlierThanTheFilesNeed() {
        let now = moved.addingTimeInterval(3600)
        let first = OtherDevicesWords.firstHeldTime(now: now, keepsFrom: moved)
        #expect(moved <= first)
        #expect(first.timeIntervalSince(moved) < 60)
        // the words leave the seconds out, so it is a whole minute
        #expect(first.timeIntervalSince1970.truncatingRemainder(dividingBy: 60) == 0)
        let day = Calendar.current.startOfDay(for: now)
        #expect(OtherDevicesWords.firstHeldTime(now: now) == day)
        #expect(OtherDevicesWords.firstHeldTime(now: now, keepsFrom: day.addingTimeInterval(-86_400)) == day)
    }

    // MARK: an alarm

    @Test func onlyAnAnswerThatWouldLoseFilesOpensTheRemoval() {
        func removal(_ outcomeId: String, _ alarmId: String = "a", _ deviceKey: String = "d") -> OtherDevicesView.Alarm? {
            PendingApprovalWords.removal(outcomeId: outcomeId, alarmId: alarmId, deviceKey: deviceKey)
        }
        #expect(removal(SdkSidecarApprovalsOutcomeLosesFiles) == .init(id: "a", deviceKey: "d"))
        #expect(removal(SdkSidecarApprovalsOutcomeLosesFiles, "") == nil)
        #expect(removal(SdkSidecarApprovalsOutcomeLosesFiles, "a", "") == nil)
        #expect(removal(SdkSidecarApprovalsOutcomeDone) == nil)
        // the page that opens says it
        #expect(PendingApprovalWords.outcome(id: SdkSidecarApprovalsOutcomeLosesFiles, text: "") == nil)
    }
}
