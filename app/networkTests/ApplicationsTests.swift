//
//  ApplicationsTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What stands of an application that may use the person's account, and what is
/// said before and after its end.
struct ApplicationsTests {
    private func application(
        name: String = "Example Assistant", address: String = "assistant.example.com",
        type: String = SdkSidecarApplicationAddressWeb, isOwn: Bool = true, email: String = ""
    ) -> ApplicationsScreen.Application {
        .init(
            id: "1", version: 1, name: name, isRegistered: false, address: address, addressTypeId: type,
            scopeIds: ["openid", "new:scope"], allowedAt: nil, renewedAt: nil, isOwn: isOwn, email: email
        )
    }

    private func end(
        _ stateId: String, isOwn: Bool = true, email: String = "", remaining: [ApplicationsScreen.End.Remaining] = [],
        leavesEnclave: Bool = false
    ) -> ApplicationsScreen.End {
        .init(
            id: 1, key: "1", name: "Example Assistant", address: "assistant.example.com", isOwn: isOwn, email: email,
            stateId: stateId, remaining: remaining, leavesEnclave: leavesEnclave
        )
    }

    /// Its name is its own word, so where it leads stands with it.
    @Test func whereItLeadsStandsWithItsName() {
        #expect(ApplicationsWords.goes(application())?.contains("assistant.example.com") == true)
        #expect(
            ApplicationsWords.goes(application(address: "", type: SdkSidecarApplicationAddressLoopback))
                == sidecarText("applications_from_computer")
        )
        #expect(ApplicationsWords.goes(application(address: "", type: SdkSidecarApplicationAddressNone)) == nil)
        #expect(ApplicationsWords.name("") == sidecarText("applications_unnamed"))
    }

    @Test func somebodyElsesNamesWhoAllowedIt() {
        let own = ApplicationsWords.page(application(email: "me@example.com")).map(\.label)
        let other = ApplicationsWords.page(application(isOwn: false, email: "alex@example.com")).map(\.label)
        #expect(!own.contains(sidecarText("applications_allowed_by")))
        #expect(other.contains(sidecarText("applications_allowed_by")))
    }

    /// Something that this app has no words for is never left out.
    @Test func whatItMayDoIsNeverLeftOut() {
        #expect(ApplicationsWords.may("openid") == sidecarText("site_consent_scope_openid"))
        #expect(ApplicationsWords.may("new:scope").contains("new:scope"))
    }

    @Test func theQuestionNamesWhoseItIs() {
        let own = ApplicationsWords.question(end(SdkSidecarApplicationEndConfirm))
        #expect(own.contains("assistant.example.com") && own.contains(sidecarText("applications_end_body")))
        let other = ApplicationsWords.question(
            end(SdkSidecarApplicationEndConfirm, isOwn: false, email: "alex@example.com")
        )
        #expect(other.contains("alex@example.com") && !other.contains(sidecarText("applications_end_body")))
    }

    /// Whether it still has access isn't known then, so nothing says that it ended.
    @Test func anEndWithoutAnAnswerAsksAgain() {
        let end = end(SdkSidecarApplicationEndUnconfirmed)
        #expect(ApplicationsWords.question(end).hasPrefix(sidecarText("applications_end_unconfirmed")))
        #expect(!end.isDone && !end.isOver)
        #expect(ApplicationsWords.phase(end) != ApplicationsWords.phase(self.end(SdkSidecarApplicationEndConfirm)))
        #expect(
            ApplicationsWords.phase(self.end(SdkSidecarApplicationEndWorking))
                == ApplicationsWords.phase(self.end(SdkSidecarApplicationEndConfirm))
        )
    }

    @Test func whatAnEndDoesntReachIsSaid() {
        #expect(end(SdkSidecarApplicationEndDone).isOver)
        let left = end(
            SdkSidecarApplicationEndDone, remaining: [.init(address: "mcp.example.com", until: Date())],
            leavesEnclave: true
        )
        #expect(!left.isOver)
        #expect(ApplicationsWords.outcome(left).count == 2)
        #expect(ApplicationsWords.outcome(left)[0].contains("mcp.example.com"))
        #expect(
            ApplicationsWords.outcome(end(SdkSidecarApplicationEndNotAllowed))
                == [sidecarText("applications_end_not_allowed")]
        )
    }

    /// The row goes with the access, and what is left to say stands on its page.
    @Test func thePageStaysUntilAllIsSaid() {
        var screen = ApplicationsScreen()
        screen.shown = KitShown(body: .content)
        screen.key = "1"
        screen.end = end(SdkSidecarApplicationEndDone, leavesEnclave: true)
        #expect(screen.pageId == "1" && !screen.isGone)
        screen.end = nil
        #expect(screen.pageId == nil && screen.isGone)
    }
}
