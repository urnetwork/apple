//
//  ApprovalNotesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What a request's page says by the sdk's ids. Whatever this build has no
/// words for still shows, in the core's English.
struct ApprovalNotesTests {

    /// Each way that the sdk names has its line, and an app from the App Store
    /// leads to no page that sells.
    @Test func whatHelpsWhereAComputerCannotAskHasWords() {
        let words = [
            SdkSidecarUnlockWayDevice, SdkSidecarUnlockWayPackage, SdkSidecarUnlockWayPassword,
            SdkSidecarUnlockWayTerminal, SdkSidecarUnlockWayHere, SdkSidecarUnlockWayKey, SdkSidecarUnlockWayBrowser,
        ].map(UnlockWay.words)
        #expect(!words.contains(nil))
        #expect(Set(words).count == words.count)
        #expect(UnlockWay.words("newer") == nil)
        #expect(UnlockWay.site(for: .appStore) == nil)
        #expect(UnlockWay.site(for: .direct) != nil)
    }

    private func note(_ id: String, field: String = "", values: [ApprovalValue] = []) -> ApprovalNote {
        ApprovalNote(id: id, fieldId: field, values: values, text: "The core's English.")
    }

    private func line(
        _ id: String, name: String = "", values: [ApprovalValue] = [], text: String = "", isOutside: Bool = false,
        entryNumber: Int64 = 0
    ) -> ApprovalLine {
        ApprovalLine(
            id: id, name: name, values: values, text: text, isOutside: isOutside, entryNumber: entryNumber,
            before: "", isChange: false
        )
    }

    private func value(_ kindId: String, id: String = "", text: String = "", number: Int64 = 0) -> ApprovalValue {
        ApprovalValue(id: id, kindId: kindId, text: text, number: number)
    }

    // MARK: sentences

    @Test func aSentenceIsInThePersonsWords() {
        #expect(ApprovalNoteWords.sentence(note("does_send_mail")) != "The core's English.")
        let hidden = ApprovalNoteWords.sentence(note("event_hidden", field: "title"))
        #expect(hidden.contains(PendingApprovalWords.label("title")))
        #expect(!hidden.contains("%"))
    }

    @Test func aSentenceWithoutWordsIsTheCores() {
        #expect(ApprovalNoteWords.sentence(note("")) == "The core's English.")
        #expect(ApprovalNoteWords.sentence(note("a_newer_note")) == "The core's English.")
        // its words want the name of a line, which it doesn't bring
        #expect(ApprovalNoteWords.sentence(note("event_hidden")) == "The core's English.")
    }

    /// Our own values stand in the sentence, by the numbers of its words.
    @Test func aSentenceTakesItsDeviceAndItsTime() {
        let time = value("time", id: "time", number: 1_766_000_000_000)
        let from = ApprovalNoteWords.sentence(note("does_recover_from", values: [time]))
        #expect(from != "The core's English.")
        #expect(from.contains(ApprovalNoteWords.value(time) ?? "none"))
        let done = ApprovalNoteWords.sentence(note("act_done", values: [value("device", id: "device", text: "Desk"), time]))
        #expect(done.contains("Desk") && done.contains(ApprovalNoteWords.value(time) ?? "none"))
        #expect(!from.contains("%") && !done.contains("%"))
        // one value short, or without its words: the core's sentence has them all
        #expect(ApprovalNoteWords.sentence(note("act_done", values: [time])) == "The core's English.")
        #expect(ApprovalNoteWords.sentence(note("act_offline", values: [value("device")])) == "The core's English.")
        // what came from outside never stands in it
        let outside = note("does_recover_from", values: [value("content", text: "now")])
        #expect(ApprovalNoteWords.sentence(outside) == "The core's English.")
    }

    /// Which browsers a yes signs out: the only one by its name and the day of
    /// its last use, or how many there are.
    @Test func whomAYesSignsOutIsSaid() {
        let day = value("day", id: "day", text: "the core's day", number: 1_766_000_000_000)
        let device = value("device", id: "device", text: "Safari on Desk")
        for id in ["signs_out_browser", "signs_out_their_browser"] {
            let sentence = ApprovalNoteWords.sentence(note(id, values: [device, day]))
            #expect(sentence.contains("Safari on Desk") && sentence.contains(ApprovalNoteWords.value(day) ?? "none"))
            #expect(!sentence.contains("%") && sentence != "The core's English.")
            #expect(ApprovalNoteWords.sentence(note(id, values: [device])) == "The core's English.")
        }
        for id in ["signs_out_browsers", "signs_out_their_browsers"] {
            let sentence = ApprovalNoteWords.sentence(
                note(id, values: [value("count", id: "count", number: 3), value("count", id: "days", number: 90)])
            )
            #expect(sentence.contains(3.formatted()) && sentence.contains(90.formatted()))
            #expect(!sentence.contains("%"))
            #expect(ApprovalNoteWords.sentence(note(id, values: [value("count", number: 3)])) == "The core's English.")
        }
    }

    /// A line for each of several, the day without a time.
    @Test func eachBrowserThatIsSignedOutHasALine() {
        let day = value("day", id: "day", text: "the core's day", number: 1_766_000_000_000)
        let fact = PendingApprovalWords.fact(
            line("signs_out", name: "Also signs out", values: [value("device", text: "Safari on Desk"), day])
        )
        #expect(fact.label == sidecarText("approval_field_signs_out"))
        #expect(fact.value == "Safari on Desk\n" + Date(timeIntervalSince1970: 1_766_000_000)
            .formatted(date: .abbreviated, time: .omitted))
    }

    @Test func whatTheRequestHoldsStandsBesideTheSentence() {
        let link = note("event_link", values: [value("content", id: "url", text: "https://example.com/")])
        #expect(!ApprovalNoteWords.sentence(link).contains("example.com"))
        #expect(ApprovalNoteWords.quoted(link).map(\.value) == ["https://example.com/"])
    }

    // MARK: lines

    @Test func aLineWithoutALabelGoesByItsName() {
        #expect(PendingApprovalWords.fact(line("a_newer_line", name: "newer line", text: "x")).label == "newer line")
        #expect(PendingApprovalWords.fact(line("record_name", name: "name", text: "x")).label != "name")
        #expect(PendingApprovalWords.fact(line("path", text: "x", entryNumber: 2)).label.hasSuffix(2.formatted()))
    }

    @Test func aValueIsWrittenAsItsKindIs() {
        #expect(ApprovalNoteWords.value(value("count", number: 12)) == 12.formatted())
        #expect(ApprovalNoteWords.value(value("amount", text: "USD", number: 1_500_000_000))?.contains("1") == true)
        #expect(ApprovalNoteWords.value(value("word", id: "per_day", text: "the core's")) != "the core's")
        #expect(ApprovalNoteWords.value(value("word", id: "a_newer_word", text: "the core's")) == "the core's")
        #expect(ApprovalNoteWords.value(value("a newer kind", text: "whole")) == "whole")
    }

    /// A count or a time of a newer kind is no text.
    @Test func aLineWithAValueNobodyKnowsShowsWhole() {
        let newer = line("budget", values: [value("content", text: "5"), value("a newer kind", number: 7)], text: "5 of 7")
        #expect(PendingApprovalWords.fact(newer).value == "5 of 7")
    }

    @Test func everyValueOfALineShows() {
        let to = line("to", values: ["ada@example.com", "bob@example.com"].map { value("content", text: $0) })
        #expect(PendingApprovalWords.fact(to).value == "ada@example.com\nbob@example.com")
    }

    /// Or it could pass for the page's own words.
    @Test func whatSomebodyElseWroteStandsInABoxOfItsOwn() {
        #expect(PendingApprovalWords.isBoxed(line("agent_reason", values: [value("content", text: "Go on")], isOutside: true)))
        #expect(PendingApprovalWords.isBoxed(line("content", values: [value("content", text: "one\ntwo")])))
        #expect(!PendingApprovalWords.isBoxed(line("record_type", values: [value("content", text: "TXT")])))
    }

    // MARK: the core's text

    @Test func theCoresTextShowsUnlessThePartsSayAllOfIt() {
        for isWorded in [false, true] {
            let shown = isWorded ? "" : "send mail"
            let detail = SdkSidecarApprovalDetail()
            detail.text = "send mail"
            detail.worded = isWorded
            #expect(PendingApproval(detail).text == shown)

            let asked = SdkSidecarThreadApprovalView()
            asked.approvalKind = "mail_send"
            asked.text = "send mail"
            asked.worded = isWorded
            #expect(PendingApproval(asked).text == shown)
            #expect(PendingApproval(asked).actionId == "mail_send")
        }
    }

    // MARK: another device decides

    /// Without a key of its own this device offers nothing, and says why.
    @Test func whatThisDeviceCannotSignForSaysWhy() {
        let detail = SdkSidecarApprovalDetail()
        #expect(PresenceWords.elsewhere(PendingApproval(detail).elsewhereId) == nil)
        for id in [SdkSidecarPresenceKeyNone, SdkSidecarPresenceKeyUnsupported, "a newer reason"] {
            detail.elsewhereId = id
            #expect(PresenceWords.elsewhere(PendingApproval(detail).elsewhereId) == sidecarText("other_device_no_key_here"))
        }
        // one that was here has a way back
        detail.elsewhereId = SdkSidecarPresenceKeyLost
        #expect(PresenceWords.elsewhere(PendingApproval(detail).elsewhereId) == sidecarText("approval_key_lost"))
    }

    /// It is shown, and no yes is about it: the number is what is compared.
    @Test func whatADeviceSaysOfItselfIsNoPartOfWhatIsAsked() {
        let detail = SdkSidecarApprovalDetail()
        #expect(PendingApprovalWords.claimed(PendingApproval(detail).claimed).isEmpty)
        let asked = PendingApproval(detail).asked
        detail.claimedDeviceName = "Ada's laptop"
        detail.claimedMemberMine = true
        let facts = PendingApprovalWords.claimed(PendingApproval(detail).claimed)
        #expect(facts.count == 2)
        #expect(facts.first?.value.contains("Ada's laptop") == true)
        #expect(PendingApproval(detail).asked == asked)
    }

    /// The address of the invitation is shown over Approve, and is part of the
    /// yes; one that the request only claims is neither.
    @Test func approvingAnInvitedPersonsDeviceSaysWhomItLetsIn() {
        let detail = SdkSidecarApprovalDetail()
        detail.claimedMemberEmail = "lee@example.test"
        let claimed = PendingApproval(detail)
        #expect(claimed.invited == nil)
        #expect(TeamWaitingWords.invited(claimed.invited) == nil)

        detail.invited = true
        detail.invitedEmail = "kim@example.test"
        detail.givesRoleId = SdkSidecarTeamRoleMember
        let invited = PendingApproval(detail)
        #expect(TeamWaitingWords.invited(invited.invited) == sidecarText(
            "team_waiting_invited_note", TeamWords.person("kim@example.test"), TeamWords.role(SdkSidecarTeamRoleMember)
        ))
        #expect(invited.asked != claimed.asked)

        detail.invitedEmail = "lee@example.test"
        #expect(PendingApproval(detail).asked != invited.asked)
        detail.invitedEmail = "kim@example.test"
        detail.givesRoleId = SdkSidecarTeamRoleItAdmin
        #expect(PendingApproval(detail).asked != invited.asked)
        detail.givesRoleId = SdkSidecarTeamRoleMember
        detail.inTeam = true
        #expect(PendingApproval(detail).asked != invited.asked)
        // who is in the Team already gets nothing new with another device
        #expect(TeamWaitingWords.invited(PendingApproval(detail).invited) == nil)
    }

    /// A run's card names the devices too, where they are known.
    @Test func aRunsApprovalSaysWhyAndWhere() {
        func words(_ devices: [String], _ whyId: String) -> String {
            BotApprovalWords.elsewhere(devices, hasMore: false, whyId: whyId)
        }
        let why = sidecarText("other_device_no_key_here")
        #expect(words([], SdkSidecarPresenceKeyNone) == why)
        #expect(words(["Studio"], SdkSidecarPresenceKeyNone).hasPrefix(why))
        #expect(words(["Studio"], SdkSidecarPresenceKeyNone).contains("Studio"))
        #expect(words(["Studio"], "") == BotApprovalWords.elsewhere(["Studio"], hasMore: false))
    }

    // MARK: a request that nobody waits for any more

    /// It is marked, and stays the same request with the same decisions.
    @Test func aRetiredRequestIsMarkedAndKeepsItsDecisions() {
        let detail = SdkSidecarApprovalDetail()
        detail.offersApprove = true
        detail.canApprove = true
        detail.canDeny = true
        let waiting = PendingApproval(detail)
        detail.retired = true
        let retired = PendingApproval(detail)
        #expect(!waiting.isRetired)
        #expect(retired.isRetired)
        #expect(retired.canApprove && retired.canDeny)
        #expect(retired.asked == waiting.asked)
        #expect(sidecarText("approval_retired") != "approval_retired")
    }

    /// Nothing was done, so neither page may say that it was recorded.
    @Test func anApprovalOfItSaysThatNothingWasDone() {
        let ended = sidecarText("approval_outcome_ended")
        #expect(PendingApprovalWords.outcome(id: SdkSidecarApprovalsOutcomeEnded, text: "") == ended)
        #expect(BotApprovalWords.outcome(SdkSidecarApprovalsOutcomeEnded) == ended)
        #expect(BotApprovalWords.outcome(SdkSidecarApprovalsOutcomeDone) == sidecarText("settings_approvals_recorded"))
        for id in [SdkSidecarApprovalsOutcomeCosign, SdkSidecarApprovalsOutcomeLosesFiles, "a newer outcome"] {
            #expect(BotApprovalWords.outcome(id) != sidecarText("settings_approvals_recorded"))
        }
    }

    @Test func aCheckThatDidNotPassSaysWhy() {
        func words(_ presenceId: String) -> String? {
            PendingApprovalWords.outcome(id: SdkSidecarApprovalsOutcomePresence, text: "", presenceId: presenceId)
        }
        #expect(words(SdkSidecarPresenceKeyRefused) == sidecarText("approval_key_refused"))
        #expect(words("") == sidecarText("settings_approvals_presence"))
    }

    /// Each reason that no unlock came has words, but the ones the person knows.
    @Test func anUnlockThatDidNotComeSaysWhy() {
        func words(_ unlockId: String) -> String? {
            PendingApprovalWords.outcome(id: SdkSidecarApprovalsOutcomeUnlock, text: "", unlockId: unlockId)
        }
        for quiet in [SdkSidecarUnlockDeclined, SdkSidecarUnlockEnded, SdkSidecarUnlockTimedOut] {
            #expect(words(quiet) == nil)
        }
        #expect(words(SdkSidecarUnlockTooMany) == sidecarText("unlock_too_many"))
        #expect(words(SdkSidecarUnlockNotSetUp) == sidecarText("unlock_not_set_up"))
        #expect(words(SdkSidecarUnlockNeverAsks) == sidecarText("approval_unlock_never_asks"))
        #expect(words(SdkSidecarUnlockFailed) == sidecarText("approval_unlock_failed"))
        #expect(words("UNLOCK_A_LATER_ONE") == sidecarText("approval_unlock_failed"))
    }

    /// What the approval key approves is offered, and the page says that the
    /// key does it: among what approving does, never as a reason against it.
    @Test func theKeyApprovesWhatTheUnlockDoesNot() {
        for id in [SdkSidecarApprovalNoteKeyLasting, SdkSidecarApprovalNoteKeyPolicy, SdkSidecarApprovalNoteKeyApproves] {
            let note = SdkSidecarApprovalNote()
            note.id_ = id
            note.text = "English"
            let detail = SdkSidecarApprovalDetail()
            detail.asksUnlock = true
            detail.asksKey = true
            detail.offersApprove = true
            detail.canApprove = true
            detail.meanings = SdkNewSidecarApprovalNoteList()
            detail.meanings?.add(note)
            let shown = PendingApproval(detail)
            #expect(shown.canApprove && shown.offersApprove)
            let words = shown.meanings.map { ApprovalNoteWords.sentence($0) }
            #expect(words == [sidecarText("approval_note_\(id)")])
            #expect(words != ["English"])
        }
    }

    /// The code stands where this Mac's unlock approves the request, and only
    /// there.
    @Test func theCodeOfThePromptIsShown() {
        let detail = SdkSidecarApprovalDetail()
        detail.unlockCode = "4F7K"
        #expect(PendingApproval(detail).unlockCode == "")
        detail.asksUnlock = true
        #expect(PendingApproval(detail).unlockCode == "4F7K")
        #expect(UnlockWords.code("4F7K").contains("4F7K"))
    }
}

extension PendingApproval {
    /// An agent's request that this device may decide.
    static func asked(text: String, lines: [ApprovalLine] = []) -> PendingApproval {
        .init(
            version: 1, key: "one", kindId: "request", actionId: "mail_send", approvalId: "", deviceName: "",
            deviceId: "", memberId: "", at: nil, safetyNumber: "", text: text, useCount: 1, isTemplate: false,
            reasons: [], meanings: [], warnings: [], lines: lines, supportLines: [], events: [], oldDevices: [],
            asksPresence: false, asksCompare: false, isCompared: false, offersApprove: true, canApprove: true,
            canDeny: true, canRevoke: false
        )
    }
}
