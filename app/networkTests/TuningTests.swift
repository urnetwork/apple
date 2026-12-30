//
//  TuningTests.swift
//  networkTests
//
//  What the pages of a tuning say (Settings › Models › Tuning): how it stands,
//  what it found on both sides, and all that is sent.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct TuningTests {
    private func row(_ change: (inout RowFacts) -> Void = { _ in }) -> TuningScreen.Row {
        var facts = RowFacts()
        change(&facts)
        return .init(
            id: "m", version: 1, groupId: "g", name: "Example 1", providerName: "", stateId: facts.stateId, pays: "",
            pauseId: facts.pauseId, until: nil, runs: 84, likelyRuns: 300, whyNot: facts.whyNot,
            inUseDay: facts.inUseDay, staleId: facts.staleId
        )
    }

    private struct RowFacts {
        var stateId = SdkSidecarTuningReady
        var pauseId = ""
        var whyNot: ModelTuningScreen.WhyNot?
        var inUseDay = ""
        var staleId = ""
    }

    // MARK: words

    @Test func eachPauseHasItsOwnWords() {
        let ids = [
            SdkSidecarTuningPauseStopped, SdkSidecarTuningPauseAway, SdkSidecarTuningPauseRestarted,
            SdkSidecarTuningPauseLimit, SdkSidecarTuningPausePlanLimit, SdkSidecarTuningPauseBalance,
            SdkSidecarTuningPauseRefused, SdkSidecarTuningPauseOutage, SdkSidecarTuningPauseComputer,
            SdkSidecarTuningPauseKeyLimit, SdkSidecarTuningPauseLost, SdkSidecarTuningPauseTurn,
        ]
        let words = ids.map { TuningWords.pause($0, until: nil, on: nil) }
        #expect(Set(words).count == ids.count)
        #expect(!words.contains(TuningWords.pause("of a newer sdk", until: nil, on: nil)))
        #expect(
            TuningWords.pause(SdkSidecarTuningPausePlanLimit, until: Date(timeIntervalSince1970: 0), on: nil)
                != TuningWords.pause(SdkSidecarTuningPausePlanLimit, until: nil, on: nil)
        )
    }

    /// The price is the provider's where the person's own key pays.
    @Test func aReasonThatIsNotKnownHasTheSdksWords() {
        func words(_ id: String, _ text: String = "", pays: String = "") -> String? {
            ModelTuningScreen.WhyNot(id: id, text: text, pays: pays).map(TuningWords.whyNot)
        }
        #expect(words("") == nil)
        #expect(words("new", "It has no name.") == "It has no name.")
        #expect(words("new")?.isEmpty == false)
        #expect(
            words(SdkSidecarTuningWhyNotPrice, pays: SdkSidecarTuningPaysKey)
                != words(SdkSidecarTuningWhyNotPrice, pays: SdkSidecarTuningPaysBalance)
        )
    }

    @Test func aRowSaysHowItsTuningStandsThenWhoseSettingsItUses() {
        #expect(TuningWords.row(row(), on: nil) == nil)
        let running = TuningWords.row(row { $0.stateId = SdkSidecarTuningRunning }, on: nil) ?? ""
        #expect(running.contains("84"))
        #expect(running.contains("300"))
        let both = TuningWords.row(row {
            $0.stateId = SdkSidecarTuningBetter
            $0.inUseDay = "2026-12-24"
        }, on: nil) ?? ""
        #expect(both.contains(TuningWords.verdict(SdkSidecarTuningBetter) ?? "none"))
        #expect(both.contains(TuningWords.day("2026-12-24")))
        // settings that don't count aren't said to be in use
        let stale = TuningWords.row(row {
            $0.inUseDay = "2026-12-24"
            $0.staleId = SdkSidecarTuningStaleDevice
        }, on: nil) ?? ""
        #expect(!stale.contains(TuningWords.day("2026-12-24")))
        #expect(!stale.isEmpty)
        // each reason that has its own words says them
        let reasons = [SdkSidecarTuningStaleDevice, SdkSidecarTuningStaleOther, SdkSidecarTuningStaleRelease]
        #expect(Set(reasons.map { TuningWords.stale($0, name: "Example 1") }).count == reasons.count)
    }

    /// One that this app doesn't know is never hidden.
    @Test func aNewSettingKeepsItsId() {
        #expect(TuningWords.setting("new_setting") == "new_setting")
        #expect(TuningWords.setting("guards") != "guards")
    }

    @Test func aChangeAlwaysHasItsSign() {
        let english = Locale(identifier: "en_US")
        #expect(TuningWords.change(percent: -25, locale: english) == "-25%")
        #expect(TuningWords.change(percent: 13, locale: english) == "+13%")
        #expect(TuningWords.change(percent: 0, locale: english) == "0%")
    }

    /// Money or runs, as the limit is typed.
    @Test func aLimitThatIsNoneSaysWhatItHasToBe() {
        #expect(TuningWords.limit(isCharged: true) != TuningWords.limit(isCharged: false))
        let failed = ModelTuningScreen.Failed(
            actId: SdkSidecarTuningActBegin, reasonId: SdkSidecarTuningLimitInvalid, detail: ""
        )
        #expect(TuningWords.failed(failed, isCharged: true, in: ModelTuningScreen()) == TuningWords.limit(isCharged: true))
    }

    // MARK: figures

    @Test func aResultSaysBothSides() {
        var result = ModelTuningScreen.Result(
            tuningId: "t", runs: 40, solved: 31, solvedBefore: 28, costPercent: -25, timePercent: 13,
            careful: .init(runs: 9, solved: 7, solvedBefore: 8, isRough: true)
        )
        let facts = TuningResultFacts.facts(of: result)
        #expect(facts.count == 5)
        #expect(facts[0].value.contains("31"))
        #expect(facts[1].value.contains("28"))
        // 7 of the 9 careful tasks, and 8 of them before
        #expect(facts[4].value == sidecarText("tuning_careful", "7", "9", "8"))
        #expect(facts[4].tone == nil)
        result.isCarefulLost = true
        #expect(TuningResultFacts.facts(of: result)[4].tone == .caution)
        // what isn't known isn't said
        result.costPercent = nil
        result.timePercent = nil
        result.careful = nil
        #expect(TuningResultFacts.facts(of: result).count == 2)
    }

    /// Where nothing is charged there is no amount to show.
    @Test func theFormSaysTheLikelyAndTheMost() {
        var start = ModelTuningScreen.Start()
        start.likelyRuns = 300
        start.mostRuns = 900
        start.likelySeconds = 5400
        #expect(TuningStartSheet.facts(of: start, on: nil).count == 2)
        #expect(TuningStartSheet.facts(of: start, on: nil).last?.value.contains("900") == true)
        start.isCharged = true
        start.likelyNanoUsd = 4_000_000_000
        start.mostNanoUsd = 25_000_000_000
        let cost = TuningStartSheet.facts(of: start, on: nil).first?.value ?? ""
        #expect(cost.contains("4"))
        #expect(cost.contains("25"))
    }

    /// What going on costs stands over Continue, where it costs something.
    @Test func whatIsLeftOfAPausedTuningIsSaidWhereItIsCharged() {
        func left(isCharged: Bool, most: Int64) -> String? {
            TuningResultFacts.costLeft(.init(
                runs: 84, likelyRuns: 216, likelySeconds: 0, isCharged: isCharged, used: 0, limit: 0,
                likelyNanoUsd: 3_300_000_000, mostNanoUsd: most
            ))?.value
        }
        #expect(left(isCharged: true, most: 9_000_000_000)?.contains("9") == true)
        #expect(left(isCharged: true, most: 9_000_000_000)?.contains("3.3") == true)
        #expect(left(isCharged: false, most: 9_000_000_000) == nil)
        #expect(left(isCharged: true, most: 0) == nil)
    }

    // MARK: another computer of the person

    private let desk = TuningDevice(id: "k", name: "Desk")

    /// The computer that plays the runs is the one that is named.
    @Test func whatRunsOnAnotherComputerNamesIt() {
        var screen = ModelTuningScreen()
        screen.pays = SdkSidecarTuningPaysComputer
        let here = TuningWords.pays(screen)
        screen.device = desk
        #expect(TuningWords.pays(screen) != here)
        #expect(TuningWords.pays(screen)?.contains("Desk") == true)
        #expect(TuningWords.pause(SdkSidecarTuningPauseComputer, until: nil, on: desk).contains("Desk"))
        #expect(!TuningWords.pause(SdkSidecarTuningPauseComputer, until: nil, on: nil).contains("Desk"))
        let group = TuningScreen.Group(id: "g", kindId: SdkSidecarTuningGroupComputer, planName: "", count: 1)
        #expect(TuningWords.group(group, on: desk) == "Desk")
        #expect(TuningWords.group(group, on: nil) != "Desk")
        // before anything starts
        let start = ModelTuningScreen.Start()
        #expect(TuningStartSheet.facts(of: start, on: desk).first?.value == "Desk")
        #expect(TuningStartSheet.facts(of: start, on: desk).count == TuningStartSheet.facts(of: start, on: nil).count + 1)
        // one without a name has words for that
        #expect(!TuningWords.name(TuningDevice(id: "k", name: "")).isEmpty)
    }

    /// A read that failed for a reason of the other computer's says that one,
    /// and this device's never does.
    @Test func aComputerThatCannotBeReadSaysWhy() {
        let ids = [SdkSidecarTuningOldDevice, SdkSidecarThreadLinkNotAnswering, SdkSidecarThreadLinkStopped]
        let words = ids.compactMap { TuningWords.away($0, desk) }
        #expect(Set(words).count == ids.count)
        #expect(words.allSatisfy { $0.contains("Desk") })
        #expect(TuningWords.away(SdkSidecarThreadLinkDenied, desk) != nil)
        #expect(TuningWords.away("", desk) == nil)
        #expect(ids.allSatisfy { TuningWords.away($0, nil) == nil })
        // this computer's own ur may be older than the app
        #expect(TuningWords.away(SdkSidecarTuningOldUr, nil) != nil)
    }

    /// What was asked may have arrived there: it isn't said to have failed.
    @Test func anActThatMayHaveArrivedIsNotSaidToHaveFailed() {
        var screen = ModelTuningScreen()
        screen.device = desk
        func words(_ reasonId: String) -> String {
            TuningWords.failed(
                .init(actId: SdkSidecarTuningActBegin, reasonId: reasonId, detail: ""), isCharged: false, in: screen
            )
        }
        let failed = words(SdkSidecarTuningFailed)
        #expect(words(SdkSidecarTuningUnreachable).contains("Desk"))
        #expect(!words(SdkSidecarTuningUnreachable).contains(failed))
        // which model runs there may come a moment later
        #expect(words(SdkSidecarTuningBusy) == failed)
        screen.busyName = "Example 2"
        #expect(words(SdkSidecarTuningBusy) == TuningWords.busy("Example 2"))
    }

    /// The open page keeps the computer that it was opened for.
    @Test func aPageIsOpenForAModelOnOneComputer() {
        let there = TuningPlace(deviceId: "k", model: "example/1")
        let here = TuningPlace(deviceId: "", model: "example/1")
        #expect(there.key != here.key)
        #expect(TuningPlace(key: there.key) == there)
        #expect(TuningPlace(key: here.key) == here)
        #expect(TuningPlace(key: "example/1") == nil)
    }

    /// One that this device may not open can't be chosen, and one that was
    /// chosen can be again.
    @Test func aDeniedComputerCannotBeChosen() {
        var screen = TuningScreen()
        let denied = TuningDevice(id: "k", name: "Desk", statusId: SdkSidecarHarnessDenied)
        screen.devices = [denied]
        #expect(!TuningDeviceSheet.canPick(denied, in: screen))
        #expect(TuningDeviceSheet.canPick(.init(id: "k", name: "", statusId: SdkSidecarHarnessNotAnswering), in: screen))
        screen.device = desk
        #expect(TuningDeviceSheet.canPick(denied, in: screen))
        #expect(TuningDevice.chosen(id: "", name: "", isAway: false) == nil)
        #expect(TuningDevice.chosen(id: "k", name: "Desk", isAway: true)?.isAway == true)
        #expect(TuningDevice.chosen(id: "k", name: "Desk", isAway: false) == desk)
    }

    // MARK: what is sent

    @Test @MainActor func sendingWaitsForTheEndOfAllThatIsSent() {
        var send = ModelTuningScreen.Send(shown: KitShown(body: .content), tuningId: "t", digest: "d")
        send.canSend = true
        var screen = ModelTuningScreen()
        func agree() -> KitAction {
            TuningSendSheet(send: send, screen: screen, controller: nil, openSupport: {}).agree
        }
        #expect(agree().needsAll)
        #expect(agree().isEnabled)
        screen.actId = SdkSidecarTuningActSend
        #expect(!agree().isEnabled)
        screen.actId = ""
        send.canSend = false
        #expect(!agree().isEnabled)
        send.canSend = true
        send.shown = .loading
        #expect(!agree().isEnabled)
    }

    /// Folded, never cut: the parts are the file again.
    @Test func theFileIsShownToItsLastCharacter() {
        let text = (0..<100).map { "line \($0)" }.joined(separator: "\n") + "\n"
        let parts = TuningSendSheet.parts(of: text)
        #expect(1 < parts.count)
        #expect(parts.joined(separator: "\n") == text)
        #expect(TuningSendSheet.parts(of: "one") == ["one"])
        #expect(TuningSendSheet.parts(of: "").isEmpty)
    }

    /// What goes while the field is empty is the message that was offered.
    @Test func theMessageIsShownAsItGoes() {
        var send = ModelTuningScreen.Send(tuningId: "t", message: "offered")
        #expect(send.sentMessage == "offered")
        send.text = " \n"
        #expect(send.sentMessage == "offered")
        send.text = "mine"
        #expect(send.sentMessage == "mine")
    }

    @Test func aRefusalIsSupportsOrTheSdksOwn() {
        var send = ModelTuningScreen.Send(tuningId: "t")
        #expect(TuningSendSheet.refusal(send) == nil)
        send.refusalId = "new"
        send.refusalDetail = "Not today."
        #expect(TuningSendSheet.refusal(send) == "Not today.")
        send.retryAt = Date(timeIntervalSince1970: 0)
        #expect(TuningSendSheet.refusal(send) != "Not today.")
    }

    // MARK: a tuning without a result

    @Test func whatAStoppedTuningMeasuredCanStillBeSent() {
        let measured = SdkSidecarTuningUnfinished()
        measured.runs = 12
        measured.canSend = true
        #expect(ModelTuningScreen.Unfinished(measured) == .init(runs: 12, canSend: true, sentDay: ""))
    }

    // MARK: a phone that the person leaves

    /// The list says whether one runs only where it shows all of them.
    @Test func aListThatIsSearchedDoesNotSayThatNoneRuns() {
        var screen = TuningScreen()
        #expect(screen.isAnyRunning == nil)
        screen.shown = KitShown(body: .content)
        #expect(screen.isAnyRunning == false)
        screen.query = "example"
        #expect(screen.isAnyRunning == nil)
        // nor does another computer's say anything of this one
        screen.query = ""
        screen.device = desk
        #expect(screen.isAnyRunning == nil)
    }
}
