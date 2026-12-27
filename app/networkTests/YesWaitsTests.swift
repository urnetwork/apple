//
//  YesWaitsTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/**
 * What a yes on these pages waits for: the end of all that it decides has to
 * have been on the screen (decision 1156). Another request, or the same one
 * changed, starts again, and what is still being read asks for nothing.
 */
struct YesWaitsTests {

    private func waits(_ asked: [String]?, after seen: [String]?) -> Bool {
        guard let asked, let seen else { return false }
        var state = KitRequestSeen<[String]>()
        state.see(.whole, of: seen)
        state.stood(seen)
        return !state.allows(asked)
    }

    // MARK: a device that waits

    private func waiting(
        id: Int64 = 1, email: String = "kim@example.test", number: [String] = ["00001", "00002"], reads: String = "",
        reason: String = "", browserNote: String = "", browserText: String = "",
        state: String = SdkSidecarTeamStepConfirm, invited: TeamInvited? = nil,
        errorId: String = "", canRefuse: Bool = false, isRefusing: Bool = false, wasMismatch: Bool = false
    ) -> TeamWaitingScreen.Request {
        .init(
            id: id,
            device: .init(
                id: "d1", version: 1, memberId: "m1", memberEmail: email, isMine: true, raisedAt: nil, signatureCount: 0,
                signaturesNeeded: 1, reasonId: reason, isBrowser: !browserNote.isEmpty,
                invited: invited
            ),
            safetyNumber: number, browserNoteId: browserNote, browserNoteText: browserText, canApprove: true, readsId: reads, stateId: state,
            refusal: TeamRefusal(id: errorId, message: ""), canRefuse: canRefuse, isRefusing: isRefusing,
            wasMismatch: wasMismatch
        )
    }

    @Test func aDeviceIsApprovedByItsWholeNumberAndWhatItCouldRead() {
        let seen = waiting().asked
        #expect(!waits(waiting().asked, after: seen))
        #expect(waits(waiting(number: ["00001", "00003"]).asked, after: seen))
        #expect(waits(waiting(reads: SdkSidecarTeamDeviceReadsAll).asked, after: seen))
        #expect(waits(waiting(email: "lee@example.test").asked, after: seen))
        #expect(waits(waiting(id: 2).asked, after: seen))
        #expect(waits(waiting(browserNote: "does_admit_browser").asked, after: seen))
        // while it is sent it is the same request
        #expect(waiting(state: SdkSidecarTeamStepSending).asked == seen)
    }

    @Test func aDeviceThatCantBeApprovedAsksForNothing() {
        #expect(waiting(state: SdkSidecarTeamStepMismatch).asked == nil)
        #expect(waiting(reason: SdkSidecarTeamWaitingOther).asked == nil)
    }

    /// The sentence stands there for a browser alone, and is never left out.
    @Test func whatABrowserCanDoIsSaidBeforeItIsLetIn() {
        #expect(TeamWaitingWords.browser(waiting()) == nil)
        let browser = waiting(browserNote: "does_admit_browser", browserText: "In English.")
        #expect(TeamWaitingWords.browser(browser) == sidecarText("approval_note_does_admit_browser"))
        #expect(TeamWaitingWords.facts(of: browser.device, reason: nil)?.contains(sidecarText("waiting_device_browser")) == true)
        // a newer core's, which this app has no words for
        let newer = waiting(browserNote: "does_something_new", browserText: "In English.")
        #expect(TeamWaitingWords.browser(newer) == "In English.")
    }

    /// A yes names the browsers that it signs out: they stand there first, also
    /// for a browser that can only read, and another list asks again.
    @Test func whomAYesSignsOutIsSaidBeforeIt() {
        func signingOut(_ names: [String]) -> TeamWaitingScreen.Request {
            var request = waiting()
            request.signsOut = .init(
                noteId: names.count == 1 ? SdkSidecarApprovalNoteSignsOutBrowser : SdkSidecarApprovalNoteSignsOutBrowsers,
                noteText: "In English.", days: 90,
                browsers: names.map { .init(name: $0, lastUseMillis: 1_766_000_000_000) }
            )
            return request
        }
        #expect(!TeamWaitingWords.saysBefore(waiting()))
        let one = signingOut(["Safari on Desk"])
        #expect(TeamWaitingWords.browser(one) == nil && TeamWaitingWords.saysBefore(one))
        #expect(TeamWaitingWords.signsOut(one)?.contains("Safari on Desk") == true)
        #expect(TeamWaitingWords.signedOut(one).isEmpty)
        let two = signingOut(["Safari on Desk", "Firefox"])
        #expect(TeamWaitingWords.signsOut(two)?.contains(2.formatted()) == true)
        #expect(TeamWaitingWords.signedOut(two).count == 2)
        #expect(waits(one.asked, after: waiting().asked))
        #expect(waits(two.asked, after: one.asked))
        #expect(waits(signingOut(["Safari on Desk", "Opera"]).asked, after: two.asked))
        #expect(!waits(signingOut(["Safari on Desk", "Firefox"]).asked, after: two.asked))
    }

    /// Letting an invited person's first device in lets the person in too, so who
    /// and as what is part of what is approved.
    @Test func anInvitedPersonIsLetInByWhoTheyAreAndAsWhat() {
        let kim = TeamInvited(
            email: "kim@example.test", roleId: SdkSidecarTeamRoleMember, isInTeam: false
        )
        let seen = waiting(email: "", invited: kim).asked
        #expect(!waits(waiting(email: "", invited: kim).asked, after: seen))
        #expect(waits(waiting(email: "").asked, after: seen))
        #expect(waits(waiting(email: "", invited: .init(
            email: "kim@example.test", roleId: SdkSidecarTeamRoleItAdmin, isInTeam: false
        )).asked, after: seen))

        #expect(TeamWaitingWords.invited(waiting(email: "", invited: kim).device.invited) == sidecarText(
            "team_waiting_invited_note", TeamWords.person("kim@example.test"), TeamWords.role(SdkSidecarTeamRoleMember)
        ))
        // one who is in the Team already gets nothing new with another device
        let standing = TeamInvited(
            email: "kim@example.test", roleId: SdkSidecarTeamRoleMember, isInTeam: true
        )
        #expect(TeamWaitingWords.invited(waiting(invited: standing).device.invited) == nil)
        #expect(TeamWaitingWords.invited(waiting().device.invited) == nil)
        #expect(waits(waiting(email: "", invited: standing).asked, after: seen))

        let device = waiting(email: "lee@example.test", invited: kim).device
        #expect(TeamWaitingWords.name(of: device) == TeamWords.person("kim@example.test"))
        let facts = TeamWaitingWords.facts(of: device, reason: nil) ?? ""
        #expect(facts.contains(TeamWords.role(SdkSidecarTeamRoleMember)))
        // it is signed in as somebody else than the invitation names
        #expect(facts.contains(sidecarAddress("lee@example.test")))
        #expect(TeamWaitingWords.approved(SdkSidecarTeamApprovedInvited) != nil)
    }

    // MARK: refusing a device that waits

    @Test func aDeviceIsRefusedOnlyAfterAQuestion() {
        #expect(!waiting(canRefuse: true).asksRefusal)
        #expect(waiting(state: SdkSidecarTeamStepRefuse, canRefuse: true).asksRefusal)
        #expect(waiting(state: SdkSidecarTeamStepSending, isRefusing: true).asksRefusal)
        // an approval that is on its way is no refusal
        #expect(!waiting(state: SdkSidecarTeamStepSending).asksRefusal)
        #expect(!waiting(state: SdkSidecarTeamStepFailed, isRefusing: true).asksRefusal)
    }

    /// One whose number was another one is never offered for approval again, also
    /// where refusing it failed.
    @Test func aRefusalThatFailedDoesntBringTheApprovalBack() {
        let mismatch = waiting(state: SdkSidecarTeamStepMismatch)
        for state in [SdkSidecarTeamStepRefuse, SdkSidecarTeamStepSending, SdkSidecarTeamStepFailed] {
            #expect(TeamWaitingWords.wasMismatch(mismatch, id: 1, stateId: state))
        }
        #expect(TeamWaitingWords.wasMismatch(waiting(wasMismatch: true), id: 1, stateId: SdkSidecarTeamStepFailed))
        #expect(!TeamWaitingWords.wasMismatch(mismatch, id: 2, stateId: SdkSidecarTeamStepFailed))
        #expect(!TeamWaitingWords.wasMismatch(waiting(), id: 1, stateId: SdkSidecarTeamStepFailed))
        #expect(waiting(state: SdkSidecarTeamStepFailed, wasMismatch: true).asked == nil)
    }

    @Test func aRefusalThatFailedSaysWhy() {
        let why = [
            SdkSidecarTeamErrorWaitingSettled: "team_wait_admitted",
            SdkSidecarTeamErrorWaitingGone: "team_wait_gone",
            SdkSidecarTeamErrorWaitingForbidden: "team_wait_refuse_other",
        ]
        for (errorId, key) in why {
            #expect(TeamWaitingWords.refusal(waiting(errorId: errorId)) == sidecarText(key))
        }
        #expect(TeamWaitingWords.refusal(waiting()) == nil)
        #expect(TeamWaitingWords.refusesElsewhere(SdkSidecarTeamWaitingOther) == sidecarText("team_wait_refuse_other"))
        #expect(TeamWaitingWords.refusesElsewhere("") == nil)
    }

    // MARK: a person who is removed

    private func removal(_ state: String, devices: Int64 = 3) -> TeamPeopleScreen.Removal {
        .init(
            id: 1, memberId: "m1", email: "kim@example.test", stateId: state, signaturesNeeded: 2, needsOwner: false,
            deviceCount: devices, agentCount: 4, projectCount: 5, signatureId: "", doesKeyStillAdmit: false, refusal: nil
        )
    }

    @Test func aPersonIsRemovedByAllThatGoesWithThem() {
        #expect(removal(SdkSidecarTeamStepChecking).asked == nil)
        let seen = removal(SdkSidecarTeamStepConfirm).asked
        #expect(!waits(removal(SdkSidecarTeamStepConfirm).asked, after: seen))
        #expect(waits(removal(SdkSidecarTeamStepConfirm, devices: 4).asked, after: seen))
        #expect(removal(SdkSidecarTeamStepSending).asked == seen)
        #expect(removal(SdkSidecarTeamStepDone).asked == nil)
        #expect(removal(SdkSidecarTeamStepFailed).asked == nil)
    }

    // MARK: a domain's records

    private func record(_ key: String, want: String = "v=DKIM1; p=q7Zt") -> RecordsScreen.Record {
        let record = SdkSidecarMailDnsRecord()
        record.key = key
        record.owner = key + "._domainkey.mail.example"
        record.type = "TXT"
        record.want = want
        return RecordsScreen.Record(record)
    }

    private func fix(
        key: RecordsScreen.Record? = nil, changes: [RecordsScreen.Record] = [], canApply: Bool = false,
        shown: KitShown = KitShown(body: .content)
    ) -> RecordsScreen.Fix {
        .init(
            shown: shown, id: "f1", key: key.map { .init(record: $0, number: 1, count: 1) }, canReplace: true,
            changes: changes, canApply: canApply
        )
    }

    /// First a key that differs, then every change, each by its own records.
    @Test func aDomainIsFixedByEachStepsOwnRecords() {
        let key = fix(key: record("a1")).asked
        #expect(!waits(fix(key: record("a1")).asked, after: key))
        #expect(waits(fix(key: record("a2")).asked, after: key))
        #expect(waits(fix(key: record("a1", want: "v=DKIM1; p=A9bc")).asked, after: key))

        let changes = fix(changes: [record("a1")], canApply: true).asked
        #expect(waits(changes, after: key))
        #expect(waits(fix(changes: [record("a1"), record("b2")], canApply: true).asked, after: changes))
    }

    @Test func aFixThatIsStillReadAsksForNothing() {
        #expect(fix(shown: .loading).asked == nil)
        #expect(fix(canApply: true, shown: .loading).asked == nil)
        #expect(fix(changes: [record("a1")]).asked == nil)
    }
}
