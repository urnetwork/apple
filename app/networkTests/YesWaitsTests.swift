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
        state: String = SdkSidecarTeamStepConfirm
    ) -> TeamWaitingScreen.Request {
        .init(
            id: id,
            device: .init(
                id: "d1", version: 1, memberId: "m1", memberEmail: email, isMine: true, raisedAt: nil, signatureCount: 0,
                signaturesNeeded: 1, reasonId: reason, isBrowser: !browserNote.isEmpty
            ),
            safetyNumber: number, browserNoteId: browserNote, browserNoteText: browserText, canApprove: true, readsId: reads, stateId: state, refusal: nil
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
