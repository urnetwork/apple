//
//  MailRulesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What a rule in Burner is said to be and to have done (DESIGN-UI D-UI-162).
struct MailRulesTests {

    private func rule(
        isOn: Bool = false, notHereId: String = "", doneCount: Int = 0, todayCount: Int = 0, lastRunAt: Date? = nil
    ) -> RulesScreen.Rule {
        .init(
            id: "rule", ruleId: SdkSidecarMailRuleUnopenedLists, isOn: isOn, canTurnOn: true, canTurnOff: true,
            notHereId: notHereId, canGetModel: false, isWorking: false, doneCount: doneCount,
            todayCount: todayCount, lastRunAt: lastRunAt,
            messageMinCount: 4, windowDays: 60, dayMaxCount: 10
        )
    }

    @Test func aRuleThisAppDoesntKnowHasNoName() {
        #expect(RuleWords.name(SdkSidecarMailRuleUnopenedLists) == sidecarText("burner_rule_unopened_lists"))
        #expect(RuleWords.name("new_rule") == nil)
        // no rule did it: the person did
        #expect(RuleWords.by("") == nil)
    }

    @Test func whyItDoesntRunHereGoesByWhetherItIsOn() {
        #expect(RuleWords.notHere(rule()) == nil)
        #expect(RuleWords.notHere(rule(notHereId: SdkSidecarMailRuleNoModel)) == sidecarText("burner_rule_no_model"))
        #expect(RuleWords.notHere(rule(notHereId: SdkSidecarMailRuleModelUnread))
            == sidecarText("burner_rule_model_unread"))
        // the way to a model stands there, and says it
        #expect(RuleWords.notHere(rule(notHereId: SdkSidecarMailRuleModelNotReady)) == nil)
        // it runs on the person's other devices
        for id in [SdkSidecarMailRuleNoModel, SdkSidecarMailRuleModelNotReady, SdkSidecarMailRuleModelUnread] {
            #expect(RuleWords.notHere(rule(isOn: true, notHereId: id)) == sidecarText("burner_rule_no_model_on"))
        }
    }

    @Test func whatItDidTodayIsSaidWhileItIsOn() {
        #expect(RuleWords.today(rule(isOn: true)) == nil)
        #expect(RuleWords.today(rule(isOn: true, todayCount: 3)) == sidecarText("burner_rule_today", 3))
        #expect(RuleWords.today(rule(todayCount: 3, lastRunAt: Date())) == nil)
    }

    @Test func aSenderIsNeverPrinted() {
        let sender = RulesScreen.Sender(
            id: "s", version: 1, name: "Shop", address: "news@shop.example", messageCount: 4, lastAt: nil, isLeaving: true
        )
        #expect(!String(describing: sender).contains("shop"))
        #expect(!String(reflecting: sender).contains("shop"))
        #expect(RuleWords.sender(sender).contains("news@shop.example"))
    }
}
