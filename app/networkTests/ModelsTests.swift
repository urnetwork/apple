//
//  ModelsTests.swift
//  networkTests
//
//  What the models' pages say (DESIGN-UI T4, T47 to T49, T62 and T24).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct ModelsTests {
    private func row(
        fullNames: [String] = [], price: String = "", privacy: String = "", holder: String = "",
        isLabelSigned: Bool = true, inputNanoUsd: Int64 = -1, outputNanoUsd: Int64 = -1, isLocal: Bool = false,
        isFree: Bool = false, whyId: String = "", reason: String = "", isAnySeller: Bool = false, tierId: String = ""
    ) -> ModelPickerScreen.Row {
        .init(
            id: "worker", version: 1, revision: "1", groupId: SdkSidecarModelGroupEnterprise, tierId: tierId, name: "Qwen3.8 27B",
            fullNames: fullNames, price: price, privacy: privacy, holder: holder, isLabelSigned: isLabelSigned,
            inputNanoUsd: inputNanoUsd, outputNanoUsd: outputNanoUsd, isLocal: isLocal, isFree: isFree, whyId: whyId,
            isPicked: false, efforts: [], tag: .init(), isTagOpen: false, canPick: true, reason: reason, fixId: "",
            file: nil, session: nil, canUseAnySeller: false, isAnySeller: isAnySeller, sellers: nil
        )
    }

    // MARK: a row

    @Test func eachFullNameStandsOnALineOfItsOwn() throws {
        let words = try #require(ModelWords.supporting(
            row(fullNames: ["qwen/qwen3.8-27b", "anthropic/opus-5.5"], price: "$1", reason: "Your team doesn't allow it"),
            saysWhy: false
        ))
        let lines = words.components(separatedBy: "\n")
        #expect(lines.prefix(2) == ["qwen/qwen3.8-27b", "anthropic/opus-5.5"])
        // and why it can't be picked too
        #expect(lines.last == "Your team doesn't allow it")
        #expect(lines.count == 4)
    }

    @Test func whyARowIsRecommendedIsSaidOnlyWhereItIs() throws {
        let row = row(price: "$1", whyId: SdkSidecarModelWhyBest)
        let why = sidecarText("picker_why_best")
        let recommended = try #require(ModelWords.supporting(row, saysWhy: true))
        let listed = try #require(ModelWords.supporting(row, saysWhy: false))
        #expect(recommended.contains(why))
        #expect(!listed.contains(why))
    }

    @Test func theLabelIsLeftOutWhereAPillSaysIt() throws {
        let label = "TEE, attested"
        // a daemon that is older than the tiers has only its label
        let older = try #require(ModelWords.supporting(row(price: "$1", privacy: label), saysWhy: false))
        #expect(older.contains(label))
        let newer = row(price: "$1", privacy: label, tierId: SdkSidecarModelTierEnterprise)
        #expect(ModelWords.supporting(newer, saysWhy: false)?.contains(label) != true)
    }

    @Test func aModelNobodyVouchesForSaysSo() throws {
        let words = try #require(ModelWords.supporting(row(price: "$1", isLabelSigned: false), saysWhy: false))
        #expect(words.contains(sidecarText("models_unsigned")))
    }

    @Test func aModelsPrice() {
        #expect(ModelWords.price(row(isLocal: true, isFree: true)) == sidecarText("picker_free"))
        // 0 is a price, and only below it there is none
        let free = KitMoney.text(nanoUsd: 0, form: .price)
        #expect(ModelWords.price(row(inputNanoUsd: 0, outputNanoUsd: 0)) == sidecarText("models_price", free, free))
        #expect(ModelWords.price(row(price: "On your plan", inputNanoUsd: -1, outputNanoUsd: 5)) == "On your plan")
    }

    @Test func aTagSaysWhatItIs() {
        typealias Tag = ModelPickerScreen.Tag
        #expect(ModelWords.tag(Tag(stateId: SdkSidecarModelTagMeasured, text: "20×")) == "20×")
        #expect(ModelWords.tag(Tag(stateId: SdkSidecarModelTagProjected, text: "20×"))
            == KitRules.facts(["20×", sidecarText("picker_projected")]))
        #expect(ModelWords.tag(Tag(stateId: SdkSidecarModelTagNone, text: "")) == sidecarText("picker_no_tag"))
        #expect(ModelWords.tag(Tag(stateId: SdkSidecarModelTagStatus, text: "Not for hard bugs")) == "Not for hard bugs")
    }

    @Test func aSearchCostsWhatItsProviderAsks() {
        #expect(ModelWords.searchPrice(usd: "0.012") == KitMoney.text(nanoUsd: 12_000_000, form: .exact))
        #expect(ModelWords.searchPrice(usd: "0.000000001") == KitMoney.text(nanoUsd: 1, form: .exact))
        #expect(ModelWords.searchPrice(usd: "") == nil)
    }

    @Test func aDayIsTheSameInEveryTimeZone() {
        #expect(ModelWords.day("") == nil)
        #expect(ModelWords.day("next week") == "next week")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let noon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12))
        var format = Date.FormatStyle(date: .abbreviated, time: .omitted)
        format.timeZone = .gmt
        #expect(ModelWords.day("2026-12-14") == noon?.formatted(format))
    }

    // MARK: a person without a model

    @Test func whyAPersonHasNoModel() {
        #expect(ModelNoneWords.why(SdkSidecarNoModelNoneYet) == sidecarText("model_none_yet"))
        #expect(ModelNoneWords.why(SdkSidecarNoModelNetworkRules) == sidecarText("model_none_network_rules"))
        #expect(ModelNoneWords.why(SdkSidecarNoModelOwnSettings) == sidecarText("model_none_own_settings"))
        // a cause that this build doesn't know is one that couldn't be read
        for whyId in [SdkSidecarNoModelUnread, "a new one"] {
            #expect(ModelNoneWords.why(whyId) == sidecarText("model_none_unread"))
        }
    }

    @Test func aWayThisAppDoesntKnowHasNoRow() {
        for wayId in [SdkSidecarNoModelWayDownload, SdkSidecarNoModelWayPlans, SdkSidecarNoModelWayComputer] {
            #expect(ModelNoneWords.way(wayId) != nil)
        }
        #expect(ModelNoneWords.way("a new one") == nil)
    }

    // MARK: the settings

    private func way(_ kindId: String, target: String = "") -> ModelSettingsScreen.Way {
        .init(
            id: kindId + target, kindId: kindId, target: target, isChosen: false, isAway: false, canChoose: true,
            refusedId: "", refusal: ""
        )
    }

    @Test func whatTheCompanySeesIsSaidOnceOverItsWays() {
        let ways = [
            way(SdkSidecarModelExitDevice), way(SdkSidecarModelExitAuto), way(SdkSidecarModelExitNamed, target: "office"),
            way(SdkSidecarModelExitEnclave, target: "indexer"), way("a new one"),
        ]
        let groups = ModelExitsPage.groups(ways)
        #expect(groups.map(\.title) == [
            sidecarText("models_exits_sees_device"), sidecarText("models_exits_sees_exit"),
            sidecarText("models_exits_sees_enclave"), "",
        ])
        #expect(groups.map { $0.rows.count } == [1, 2, 1, 1])
        #expect(groups.flatMap(\.rows).map(\.id) == ways.map(\.id))
    }

    @Test func theBlocStandsBeforeTheCountries() {
        let places = ModelPlace.list(["US", "DE", SdkSidecarModelPlaceEurope])
        #expect(places.first?.id == SdkSidecarModelPlaceEurope)
        #expect(places.count == 3)
    }

    @Test func aPlaceIsFoundByItsNameAndItsCode() {
        let place = ModelPlace(id: "DE", name: "Germany")
        #expect(place.matches("ger"))
        #expect(place.matches("de"))
        #expect(place.matches(" many  "))
        #expect(!place.matches("ger france"))
    }

    @Test func aRuleWithoutPlacesIsSaidAlone() {
        let rule = ModelSettingsScreen.Residency(ruleId: SdkSidecarModelResidencyCustodian, places: [])
        #expect(ModelSettingsWords.residency(rule) == sidecarText("models_residency_custodian"))
        #expect(!rule.hasPlaces)
        #expect(ModelSettingsScreen.Residency(ruleId: SdkSidecarModelResidencyDeny, places: ["US"]).hasPlaces)
    }

    @Test func aTypeWithoutAnyModelSaysSo() {
        let pick = ModelSettingsScreen.Pick(
            taskId: SdkSidecarModelTaskChat, usesId: SdkSidecarModelUsesNone, worker: "", mentor: "", isLocal: false,
            isUnavailable: false, tierId: ""
        )
        #expect(ModelSettingsWords.pick(pick) == sidecarText("models_allow_none"))
    }

    // MARK: a provider that charged past a budget (T60)

    private func notice(
        isPaused: Bool = false, isAgain: Bool = false, canStop: Bool = false, canAnswer: Bool = true
    ) -> ModelProviderNoticesScreen.Notice {
        .init(
            id: "key", providerId: "example", name: "Example", isPaused: isPaused, isAgain: isAgain, canStop: canStop,
            canAnswer: canAnswer, overrun: nil
        )
    }

    @Test func aNotificationAsksOnlyWhoMayAnswer() {
        #expect(ModelProviderNotice.title(notice(isPaused: true)) == sidecarText("overrun_pause_title", "Example"))
        #expect(ModelProviderNotice.body(notice(isPaused: true)) == sidecarText("overrun_question", "Example"))
        let member = notice(canAnswer: false)
        #expect(ModelProviderNotice.title(member) == sidecarText("overrun_title_member", "Example"))
        #expect(ModelProviderNotice.body(member) == sidecarText("overrun_asked", "Example"))
    }

    @Test func aProviderThatWasKeptIsToldOfAgain() {
        let again = notice(isAgain: true, canStop: true)
        #expect(ModelProviderNotice.title(again) == sidecarText("overrun_again", "Example"))
        #expect(ModelProviderNotice.body(again) == sidecarText("overrun_stop_ask", "Example"))
        #expect(!ModelProviderNotice.content(again, ownerId: "owner").categoryIdentifier.isEmpty)
        #expect(ModelProviderNotice.body(notice(isAgain: true)).isEmpty)
        #expect(ModelProviderNotice.content(notice(isAgain: true), ownerId: "owner").categoryIdentifier.isEmpty)
    }

    // MARK: Reset

    private func reset(_ body: KitBody = .content, revision: String = "1") -> ModelSettingsScreen.Reset {
        .init(shown: KitShown(body: body), rows: [], revision: revision, isChanged: false, isSaving: false)
    }

    @Test func resetWaitsForTheEndOfEveryModel() {
        let agree = ModelResetSheet(reset: reset(), controller: nil).agree
        #expect(agree.needsAll)
        #expect(agree.isEnabled)
        #expect(reset().asked == reset().asked)
        #expect(reset().asked != reset(revision: "2").asked)
        // nothing of it shows yet, or there is nothing to confirm
        for reset in [reset(.skeleton), reset(.failed), reset(revision: "")] {
            #expect(reset.asked == nil)
            #expect(!ModelResetSheet(reset: reset, controller: nil).agree.isEnabled)
        }
    }

    @Test func aResetThatFailedSaysSoOnItsSheet() {
        var screen = ModelSettingsScreen()
        #expect(ModelResetSheet.failure(in: screen) == nil)
        screen.errorActId = SdkSidecarModelActReset
        screen.errorId = SdkSidecarModelErrorRefused
        #expect(ModelResetSheet.failure(in: screen) == sidecarText("models_not_allowed"))
        // another act's stands on the page
        screen.errorActId = SdkSidecarModelActTeeOnly
        #expect(ModelResetSheet.failure(in: screen) == nil)
    }

    // MARK: a mentor (T28)

    @Test func aFigureThatNobodyMeasuredSaysSo() throws {
        func said(isProjected: Bool) throws -> String {
            try #require(MentorWords.suggestion(.init(
                model: "Example", tag: "1.4x", isProjected: isProjected, reason: "", tests: "", price: "",
                tierId: ""
            )))
        }
        #expect(try said(isProjected: false).contains("1.4x"))
        #expect(try said(isProjected: true).contains(sidecarText("amp_projected", "1.4x")))
    }
}
