//
//  OwnDomainsTests.swift
//  networkTests
//
//  A network's own domains, which every plan has: a Team's in Team, a person's
//  own behind Account.
//

import Testing
import URnetworkSdk
@testable import URnetwork

struct OwnDomainsTests {
    @Test func thePersonsRowOpensTheSamePage() throws {
        let row = try #require(SidecarAccountRow(rawValue: "domains"))
        #expect(row.title == sidecarText("team_custom_domain"))
        #expect(row.page == .sidecar(.team(.domains)))
        // a guest's domains open as they are
        #expect(!row.needsAccount)
    }

    @Test func whoMayChangeThemTheControllerSays() {
        var screen = TeamDomainsScreen()
        screen.isWhole = false
        #expect(screen.canChange)
        screen.changeReasonId = SdkSidecarTeamNotRole
        #expect(!screen.canChange)
        // before the plan was read nobody is told that they may not
        screen.changeReasonId = SdkSidecarTeamNotUnread
        #expect(!screen.canChange)
        #expect(TeamWords.reason(screen.changeReasonId) == nil)
    }
}
