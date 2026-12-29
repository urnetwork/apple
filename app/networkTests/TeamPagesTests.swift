//
//  TeamPagesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What the Team's pages say that the sdk leaves to the app.
struct TeamPagesTests {

    @Test func aPersonWithoutAnAddressIsToldApartByTheStartOfTheirId() {
        #expect(TeamWords.personId("", id: "0123456789abcdef")?.contains("01234567") == true)
        #expect(TeamWords.personId("", id: "0123456789abcdef")?.contains("012345678") == false)
        #expect(TeamWords.personId("ada@example.com", id: "0123456789abcdef") == nil)
        #expect(TeamWords.personId("", id: "") == nil)
    }

    @Test func everyEventOfTheAuditLogHasASentence() {
        for (event, key) in TeamAuditWords.wordsIds {
            #expect(sidecarText(key) != key, "\(event)")
        }
    }

    /// One that a newer server sends still says what it was.
    @Test func anUnknownEventShowsTheServersWord() {
        let nobody = TeamAuditScreen.Party(kindId: "", id: "", email: "")
        let event = TeamAuditScreen.Event(
            id: "1", version: 1, at: Date(timeIntervalSince1970: 0), wordId: "", actor: nobody,
            actionId: "moon.landing", target: nobody, isTargetShown: false, resultId: "", isResultTold: false
        )
        #expect(TeamAuditWords.title(of: event).contains("moon.landing"))
        #expect(TeamAuditWords.actor(nobody) == nil)
    }

    /// The sdk names every row of the person's role, also one of a newer sdk.
    @Test func aRowWithoutAPageIsNotDrawn() {
        func row(_ id: String) -> TeamScreen.Row {
            .init(id: id, count: nil, isMore: false, isEnabled: true, reasonId: "")
        }
        #expect(TeamRowPage("of a newer sdk") == nil)
        #expect(TeamRowPage("") == nil)
        var screen = TeamScreen()
        screen.sections = [
            .init(id: SdkSidecarTeamSectionAccess, rows: [row("of a newer sdk")]),
            .init(id: SdkSidecarTeamSectionSettings, rows: [
                row("another"), row(SdkSidecarTeamRowBilling), row(SdkSidecarTeamRowCharges),
            ]),
        ]
        #expect(screen.shownSections.map(\.id) == [SdkSidecarTeamSectionSettings])
        #expect(screen.shownSections.first?.rows.map(\.id) == [SdkSidecarTeamRowBilling])
        // billing opens the plan's page (A4), and no page of its own
        #expect(TeamRowPage(SdkSidecarTeamRowBilling)?.opens == .team(.plan))
        screen.charges = .init(isAllowed: true, reasonId: "", change: nil)
        #expect(screen.shownSections.first?.rows.count == 2)
    }

    /// A Team that isn't paid for yet leads whoever has the row of who bills it
    /// to the plan, and nobody while the rows aren't known.
    @Test func whoeverSeesTheBillingMayBuyThePlan() {
        func screen(_ rowId: String) -> TeamScreen {
            var screen = TeamScreen()
            screen.sections = [.init(id: SdkSidecarTeamSectionSettings, rows: [
                .init(id: rowId, count: nil, isMore: false, isEnabled: true, reasonId: ""),
            ])]
            return screen
        }
        #expect(screen(SdkSidecarTeamRowBilling).buysPlan)
        #expect(!screen(SdkSidecarTeamRowAuditLog).buysPlan)
        #expect(!TeamScreen().buysPlan)
    }

    /// The Team's switches stand among the rows only where there is one.
    @Test func aSwitchIsARowOnlyWhereTheTeamHasIt() {
        var screen = TeamScreen()
        screen.sections = [
            .init(id: SdkSidecarTeamSectionSettings, rows: [
                .init(id: SdkSidecarTeamRowOwnKeys, count: nil, isMore: false, isEnabled: true, reasonId: ""),
            ]),
        ]
        #expect(screen.shownSections.isEmpty)
        screen.ownKeys = .init(isAllowed: false, reasonId: "", change: nil)
        #expect(screen.shownSections.first?.rows.count == 1)
    }

    /// Who may change it, on which device, and that the rules name some
    /// providers alone: nothing of the last for one that is off or wasn't read.
    @Test func theSwitchForOwnKeysSaysHowItStands() {
        let some = sidecarText("team_own_keys_some")
        func lines(_ reasonId: String, isAllowed: Bool = true) -> [String] {
            TeamSwitchWords.ownKeys(.init(isAllowed: isAllowed, isPartly: true, reasonId: reasonId, change: nil))
        }
        #expect(lines("") == [sidecarText("team_own_keys_about"), some])
        #expect(!lines("", isAllowed: false).contains(some))
        #expect(!lines(SdkSidecarTeamNotUnread).contains(some))
        #expect(lines(SdkSidecarTeamNotUnread).count == 2)
        #expect(lines(SdkSidecarTeamNotRole).last == sidecarText("team_own_keys_who"))
        #expect(lines(SdkSidecarTeamNotHere).last == sidecarText("team_own_keys_elsewhere"))
        #expect(lines(SdkSidecarTeamNotBusy).last == some)
    }

    /// Turning it off is asked, and one that failed says so in the row.
    @Test func aSwitchIsAskedAboutBeforeItIsOff() {
        func own(_ stateId: String, errorId: String = "") -> TeamScreen.Switch {
            .init(
                isAllowed: true, reasonId: "",
                change: .init(id: 1, stateId: stateId, refusal: TeamRefusal(id: errorId, message: ""))
            )
        }
        #expect(own(SdkSidecarTeamStepConfirm).asked != nil)
        #expect(own(SdkSidecarTeamStepSending).asked == nil)
        let failed = own(SdkSidecarTeamStepFailed, errorId: SdkSidecarTeamErrorUnknown)
        #expect(failed.asked == nil)
        #expect(TeamSwitchWords.ownKeys(failed).last == failed.change?.refusal?.words)
        #expect(TeamSwitchWords.charges(failed).last == failed.change?.refusal?.words)
    }

    /// Letting a device in asks for this Mac's own unlock.
    @Test func aDeviceThatWasNotLetInForWantOfTheUnlockSaysWhy() {
        #expect(TeamRefusal(id: SdkSidecarUnlockTooMany, message: "")?.words == sidecarText("unlock_too_many"))
        #expect(TeamRefusal(id: SdkSidecarUnlockNoDisplay, message: "")?.words == sidecarText("unlock_no_display"))
        #expect(TeamRefusal(id: "a newer one", message: "")?.words == sidecarText("storage_act_refused"))
        // a key that lets devices in asks for the approval key first
        let unlocked = TeamRefusal(
            id: SdkSidecarTeamErrorPresence, message: "the core's", presenceId: SdkSidecarPresenceKeyRefused
        )
        #expect(unlocked?.words == sidecarText("approval_key_refused"))
    }

    // MARK: what a shortened log decided

    @Test func aDecidedChangeSaysWhatItWasAndWhetherItTookEffect() {
        var row = TeamAuditScreen.Decided(id: "a", kindId: SdkSidecarTeamDecidedRemoveDevice)
        row.deviceName = "Old laptop"
        #expect(TeamAuditDecidedWords.title(row).contains("Old laptop"))
        #expect(TeamAuditDecidedWords.lines(row).hasPrefix(sidecarText("team_audit_decided_not")))
        #expect(TeamAuditDecidedWords.lines(row).contains(sidecarText("team_audit_decided_recovery")))
        row.isTaken = true
        row.signerPersonId = "p1"
        row.signerPersonName = "ana@example.com"
        #expect(TeamAuditDecidedWords.lines(row).hasPrefix(sidecarText("team_audit_decided_took")))
        #expect(TeamAuditDecidedWords.lines(row).contains("ana@example.com"))
        row.kindId = "of a newer sdk"
        #expect(TeamAuditDecidedWords.title(row) == sidecarText("team_audit_decided_other"))
    }
}
