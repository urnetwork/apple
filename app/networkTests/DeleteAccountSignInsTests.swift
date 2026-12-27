//
//  DeleteAccountSignInsTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What the question before a deletion says of the sign-ins at other companies.
struct DeleteAccountSignInsTests {
    private let mail = DeleteAccountSignIns.SignIn(
        id: "1", name: "Mail", account: "a@example.com", page: URL(string: "https://revoke.example/apps")
    )
    private let plan = DeleteAccountSignIns.SignIn(id: "2", name: "ChatGPT", account: "", page: nil)

    @Test func eachSignInIsNamedOnALineOfItsOwn() {
        let asked = DeleteAccountSignIns(stateId: SdkSidecarAccountSignInsListed, signIns: [mail, plan])
        #expect(asked.lines.count == 1)
        #expect(asked.lines[0].components(separatedBy: "\n") == [
            sidecarText("delete_account_connections"),
            sidecarText("delete_account_connections_row", sidecarName("Mail"), sidecarAddress("a@example.com")),
            sidecarName("ChatGPT"),
        ])
    }

    @Test func whatStillStandsIsNeverSaidToEnd() {
        let left = DeleteAccountSignIns(stateId: SdkSidecarAccountSignInsNotEnded, signIns: [mail])
        #expect(left.lines[0].hasPrefix(sidecarText("delete_account_connections_not_ended")))
        let unread = DeleteAccountSignIns(stateId: SdkSidecarAccountSignInsUnread)
        #expect(unread.lines == [sidecarText("delete_account_connections_check_failed")])
        for quiet in [SdkSidecarAccountSignInsNone, SdkSidecarAccountSignInsReading, "newer"] {
            #expect(DeleteAccountSignIns(stateId: quiet).lines.isEmpty)
        }
    }

    @Test func aPageThatSeveralShareIsOfferedOnce() {
        let other = DeleteAccountSignIns.SignIn(id: "3", name: "Calendar", account: "", page: mail.page)
        #expect(DeleteAccountSignIns(signIns: [mail, plan, other]).pages == [mail])
    }

    /// Without an open sidecar nothing is held, and nothing holds the deletion.
    @MainActor
    @Test func aDeviceWithoutASidecarHasNone() async {
        let model = DeleteAccountSignInsModel()
        await model.read(nil)
        #expect(model.shown == DeleteAccountSignIns())
        #expect(model.shown.canDelete)
        #expect(await model.end(anyway: false))
    }
}

struct SupportAutomaticTests {
    @Test func theSwitchSaysWhenItEndsOrWhoKeepsItOff() {
        #expect(SupportAutomaticWords.line(SupportAutomaticScreen()) == nil)
        #expect(SupportAutomaticWords.line(SupportAutomaticScreen(isNetworkOff: true)) == sidecarText("support_agents_policy"))
        let on = SupportAutomaticWords.line(SupportAutomaticScreen(isOn: true, untilMillis: 1_800_000_000_000, isNetworkOff: true))
        #expect(on != nil && on != sidecarText("support_agents_policy"))
    }
}

struct CleanupContactsTests {
    @Test func eachAddressGoesOnceAsItWasWritten() {
        #expect(CleanupContacts.unique([" Ana@Example.com", "ana@example.com", "", "bo@example.com\n"]) == ["Ana@Example.com", "bo@example.com"])
    }
}
