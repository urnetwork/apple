//
//  MailAllowedTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// A domain whose mail server can't be authenticated: where the person may allow
/// it, for how long, and what the settings say of those that are allowed.
struct MailAllowedTests {

    private func task(_ state: String, _ errorId: String = "") -> BurnerTask {
        var task = BurnerTask()
        task.state = state
        task.errorId = errorId
        return task
    }

    private func screen(_ domains: MailAllowedScreen.Domain...) -> MailAllowedScreen {
        var screen = MailAllowedScreen()
        screen.shown = KitShown(body: .content)
        screen.domains = domains
        return screen
    }

    @Test func thereIsNoChoiceWithoutAnEnd() {
        #expect(MailAllowedController.days == [1, 7, 30])
        #expect(MailAllowedController.markedDays == 7)
    }

    @Test func onlyADomainThatIsAllowedNowIsWrittenToAgain() {
        let allowed = screen(.init(domain: "example.com", isAllowed: true))
        #expect(allowed.allows("Example.com"))
        // a choice is for one domain, and no other
        #expect(!allowed.allows("mail.example.com"))
        #expect(!screen(.init(domain: "example.com")).allows("example.com"))
        #expect(!MailAllowedScreen().allows("example.com"))
    }

    @Test func anApprovalThatIsStillToComeIsSaid() {
        #expect(MailAllowedWords.task(task(SdkSidecarMailTaskWaiting)) == String(localized: "Waiting for approval"))
        #expect(
            MailAllowedWords.task(task(SdkSidecarMailTaskRefused, SdkSidecarMailErrorAllowedFull))
                == sidecarText("burner_allowed_full")
        )
        #expect(MailAllowedWords.task(task(SdkSidecarMailTaskRefused, "MAIL_REFUSED")) == burnerRefusal("MAIL_REFUSED"))
        // an answer that never came isn't a failure
        #expect(MailAllowedWords.task(task(SdkSidecarMailTaskUnknown)) == sidecarText("burner_group_write_unknown"))
        #expect(MailAllowedWords.task(task(SdkSidecarMailTaskNone)) == nil)
    }

    @Test func eachDomainSaysUntilWhen() {
        let endsAt = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(MailAllowedWords.row(.init(domain: "example.com", endsAt: endsAt)) == MailAllowedWords.until(endsAt))
        #expect(MailAllowedWords.row(.init(domain: "example.com")) == sidecarText("burner_allowed_no_end"))
        var failed = MailAllowedScreen.Domain(domain: "example.com")
        failed.task = task(SdkSidecarMailTaskUnknown)
        #expect(MailAllowedWords.row(failed).hasSuffix(sidecarText("burner_group_write_unknown")))
    }

    @Test func aListThatCouldntBeReadIsntNone() {
        let page = KitShown(body: .content)
        #expect(!MailAllowedSection.isDrawn(KitShown(body: .empty), on: page))
        #expect(!MailAllowedSection.isDrawn(.loading, on: page))
        for body in [KitBody.content, .failed, .unavailable, .locked, .notAllowed] {
            #expect(MailAllowedSection.isDrawn(KitShown(body: body), on: page))
        }
        // the page says it of all its parts
        #expect(!MailAllowedSection.isDrawn(KitShown(body: .locked), on: KitShown(body: .locked)))
    }

    @Test func aSnapshotIsReadAsItIs() {
        let domain = SdkSidecarMailAllowedDomain()
        domain.domain = "example.com"
        domain.allowed = true
        domain.endMillis = 1_800_000_000_000
        domain.canEnd = true
        let snapshot = SdkSidecarMailAllowedSnapshot()
        snapshot.version = 3
        snapshot.domains = SdkNewSidecarMailAllowedDomainList()
        snapshot.domains?.add(domain)
        snapshot.shown = domain
        let screen = MailAllowedScreen(snapshot)
        #expect(screen.version == 3)
        #expect(screen.domains.map(\.domain) == ["example.com"])
        #expect(screen.domains.first?.endsAt == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(screen.domains.first?.canEnd == true)
        #expect(screen.asked?.canAllow == false)
        #expect(screen.asked?.isAllowed == true)
    }
}
