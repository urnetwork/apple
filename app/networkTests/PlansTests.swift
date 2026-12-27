//
//  PlansTests.swift
//  networkTests
//
//  What is asked and said of the person's own AI plans (DESIGN-UI A6).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct PlansTests {
    private func plan(
        _ stateId: String, id: String = SdkSidecarPersonalPlanChatGpt, knownAccount: String = "",
        resetMillis: Int64 = 0, retryMillis: Int64 = 0, usageUrl: String = "", canConnect: Bool = false,
        canSignInAgain: Bool = false, canUseAnother: Bool = false, canDisconnect: Bool = false, canTryAgain: Bool = false
    ) -> PlansScreen.Plan {
        .init(
            id: id, name: "ChatGPT", company: "OpenAI", stateId: stateId, account: "", knownAccount: knownAccount,
            resetMillis: resetMillis, retryMillis: retryMillis, isWaitingAtLimit: false, isInBackground: false,
            usageUrl: usageUrl, canConnect: canConnect, canSignInAgain: canSignInAgain, canUseAnother: canUseAnother,
            canDisconnect: canDisconnect, canTryAgain: canTryAgain, canSetLimitWait: false, canSetBackground: false,
            connectErrorId: "", apps: [], isWarnedOfApps: false, tierId: ""
        )
    }

    private func step(
        _ kindId: String, actId: String = SdkSidecarPersonalPlanConnect, text: String = "", account: String = "",
        newAccount: String = ""
    ) -> PlansScreen.Step {
        .init(
            revision: "1", kindId: kindId, actId: actId, planId: SdkSidecarPersonalPlanGrok, planName: "Grok",
            company: "xAI", isChanged: false, text: text, exposed: [], privateLines: [], code: "", address: "",
            expireMillis: 0, account: account, newAccount: newAccount, signInPageId: ""
        )
    }

    /// The buttons are those the sdk lets, the main one first.
    @Test func theButtonsAreThoseItTakes() {
        #expect(PlansWords.acts(plan(SdkSidecarPersonalPlanNotConnected, canConnect: true)) == [.connect])
        #expect(PlansWords.acts(plan(
            SdkSidecarPersonalPlanLimited, usageUrl: "https://example.com/usage", canDisconnect: true, canTryAgain: true
        )) == [.usage, .tryAgain, .disconnect])
        #expect(PlansWords.acts(plan(SdkSidecarPersonalPlanOff, canDisconnect: true)) == [.disconnect])
        #expect(PlansWords.acts(plan("a later one")).isEmpty)
    }

    /// The account that was here last is named before it is signed in again.
    @Test func connectNamesTheAccountItKnows() {
        let known = plan(SdkSidecarPersonalPlanNotConnected, knownAccount: "ada@example.com", canConnect: true)
        #expect(PlansWords.act(.connect, of: known).contains("ada@example.com"))
        #expect(PlansWords.act(.connect, of: plan(SdkSidecarPersonalPlanNotConnected)) == sidecarText("plans_connect"))
    }

    @Test func eachStateSaysWhereItStands() throws {
        let ids = [
            SdkSidecarPersonalPlanLimited, SdkSidecarPersonalPlanRejected, SdkSidecarPersonalPlanNotEligible,
            SdkSidecarPersonalPlanRefused, SdkSidecarPersonalPlanOff,
        ]
        #expect(Set(ids.compactMap { PlansWords.state(plan($0)) }).count == ids.count)
        #expect(PlansWords.state(plan(SdkSidecarPersonalPlanActive)) == nil)
        // without a time of its own the company's silence is said, and when
        // Sidecar asks again
        let unknown = try #require(PlansWords.state(plan(SdkSidecarPersonalPlanLimited)))
        let asksAgain = try #require(PlansWords.state(plan(SdkSidecarPersonalPlanLimited, retryMillis: 1_900_000_000_000)))
        #expect(asksAgain.hasPrefix(unknown) && asksAgain != unknown)
        #expect(PlansWords.state(plan(SdkSidecarPersonalPlanNotConnected)) == nil)
        #expect(PlansWords.state(plan(SdkSidecarPersonalPlanNotConnected, id: SdkSidecarPersonalPlanGrok))
            == sidecarText("plans_grok_notice"))
    }

    @Test func theCompanysOwnWordsAreShownWhole() throws {
        let notice = try #require(PlansWords.question(step(SdkSidecarPersonalPlanStepNotice, text: "xAI's words")))
        #expect(notice.message == "xAI's words")
        let allow = try #require(PlansWords.question(
            step(SdkSidecarPersonalPlanStepNotice, actId: SdkSidecarPersonalPlanAllow, text: "a warning")
        ))
        #expect(allow.message == "a warning" && allow.button != notice.button)
    }

    /// Another account in its place is agreed to by both their names.
    @Test func anotherAccountIsNamed() throws {
        let asked = try #require(PlansWords.question(
            step(SdkSidecarPersonalPlanStepAccount, account: "ada@example.com", newAccount: "grace@example.com")
        ))
        #expect(asked.message.contains("ada@example.com") && asked.message.contains("grace@example.com"))
    }

    @Test func whatOnlyWaitsAsksNothing() {
        #expect(PlansWords.question(step(SdkSidecarPersonalPlanStepDisclosure)) == nil)
        #expect(PlansWords.question(step(SdkSidecarPersonalPlanStepCode)) == nil)
        #expect(PlansWords.question(step(SdkSidecarPersonalPlanStepBrowser)) == nil)
        #expect(PlansWords.question(step(SdkSidecarPersonalPlanStepConfirm, actId: SdkSidecarPersonalPlanDisconnect))?
            .isDanger == true)
        #expect(PlansWords.question(step(SdkSidecarPersonalPlanStepConfirm, actId: SdkSidecarPersonalPlanBackground))?
            .isDanger == false)
    }

    @Test func onlyAPageOfTheWebIsOpened() {
        #expect(PlansWords.page("https://example.com/usage") != nil)
        #expect(PlansWords.page("http://example.com/usage") == nil)
        #expect(PlansWords.page("tel:123") == nil)
        #expect(PlansWords.page("") == nil)
    }

    /// The question at a limit whose end nobody knows doesn't promise one.
    @Test func aLimitWithoutAnEndIsWaitedForInOtherWords() {
        let wait = BotRequestsScreen.Option(
            option: "w", label: "w", choiceId: SdkSidecarRunChoiceWaitForReset, price: nil
        )
        #expect(BotRequestCard.words(wait) == sidecarText("plan_limit_wait"))
        #expect(BotRequestCard.words(wait, hasReset: false) == sidecarText("plan_limit_wait_unknown"))
    }
}
