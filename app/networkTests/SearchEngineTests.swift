//
//  SearchEngineTests.swift
//  networkTests
//
//  Who a web search goes to, and what is said of one that a second company may
//  have read.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct SearchEngineTests {
    private func screen(brave: String = "", parallel: String = "", chosen: String = SdkSidecarModelSearchEngineAuto)
        -> ModelSettingsScreen {
        var screen = ModelSettingsScreen()
        screen.canChange = true
        screen.searchEngineId = chosen
        screen.searchEngines = [
            .init(id: SdkSidecarModelSearchEngineAuto),
            .init(id: SdkSidecarModelSearchEngineBrave, name: "Brave", usdPerSearch: "0.005", stateId: brave),
            .init(id: SdkSidecarModelSearchEngineParallel, name: "Parallel", stateId: parallel),
        ]
        return screen
    }

    private func detail(_ screen: ModelSettingsScreen, _ id: String) -> String? {
        ModelSearchEngineWords.options(screen).first { $0.id == id }?.detail
    }

    @Test func theAutomaticChoiceNamesBothWhoMayReadASearch() {
        let brave = sidecarName("Brave"), parallel = sidecarName("Parallel")
        #expect(detail(screen(), SdkSidecarModelSearchEngineAuto)
            == sidecarText("models_search_engine_auto_note", brave, parallel))
        #expect(detail(screen(brave: SdkSidecarModelSearchEngineNotOffered), SdkSidecarModelSearchEngineAuto)
            == sidecarText("models_search_engine_one_note", parallel))
        let none = screen(brave: SdkSidecarModelSearchEngineTeamOff, parallel: SdkSidecarModelSearchEngineNotOffered)
        #expect(detail(none, SdkSidecarModelSearchEngineAuto) == nil)
    }

    @Test func oneThatCannotBeChosenIsShownWithWhy() throws {
        let options = ModelSearchEngineWords.options(screen(
            brave: SdkSidecarModelSearchEngineTeamOff, parallel: SdkSidecarModelSearchEngineNotOffered
        ))
        #expect(options.map(\.isEnabled) == [true, false, false])
        #expect(options[1].detail == sidecarText("models_search_engine_team_off", sidecarName("Brave")))
        #expect(options[2].detail == sidecarText("models_search_engine_not_offered", sidecarName("Parallel")))
    }

    /// Its tier is what holds it off, so the tier is named and not the company, and Automatic doesn't count it.
    @Test func oneWhoseTierIsOffNamesTheTier() {
        let companies = [
            ("Parallel", SdkSidecarModelTierNotPrivate, "model_tier_not_private"),
            ("Brave", SdkSidecarModelTierLight, "model_tier_light"),
        ]
        for (company, tierId, tier) in companies {
            let other = company == "Brave" ? "Parallel" : "Brave"
            var off = screen()
            off.searchEngines = [
                .init(id: SdkSidecarModelSearchEngineAuto),
                .init(id: other.lowercased(), name: other),
                .init(
                    id: company.lowercased(), name: company, tierId: tierId, stateId: SdkSidecarModelSearchEngineTierOff
                ),
            ]
            let options = ModelSearchEngineWords.options(off)
            #expect(options.map(\.isEnabled) == [true, true, false])
            #expect(options[2].detail == sidecarText("models_search_engine_tier_off", sidecarText(tier)))
            #expect(options[2].detail?.contains(company) == false)
            #expect(options[0].detail == sidecarText("models_search_engine_one_note", sidecarName(other)))
        }
    }

    /// A tier that this build has no name for is never put into the sentence.
    @Test func aTierWithoutANameSaysOnlyThatItIsNotOffered() {
        for tierId in ["", "a newer tier"] {
            var off = screen()
            off.searchEngines = [
                .init(id: SdkSidecarModelSearchEngineAuto),
                .init(
                    id: SdkSidecarModelSearchEngineParallel, name: "Parallel",
                    tierId: tierId, stateId: SdkSidecarModelSearchEngineTierOff
                ),
            ]
            #expect(detail(off, SdkSidecarModelSearchEngineParallel)
                == sidecarText("models_search_engine_not_offered", sidecarName("Parallel")))
        }
    }

    @Test func aCompanysTierStandsBesideItsName() {
        let engine = ModelSettingsScreen.SearchEngine(
            id: SdkSidecarModelSearchEngineBrave, name: "Brave", tierId: SdkSidecarModelTierLight
        )
        #expect(ModelSearchEngineWords.label(engine).contains(sidecarText("model_tier_light")))
    }

    @Test func aPriceStandsOnlyWhereItIsKnown() throws {
        let options = ModelSearchEngineWords.options(screen())
        let price = try #require(ModelWords.searchPrice(usd: "0.005"))
        #expect(options[1].label.contains(sidecarText("models_search_engine_price", price)))
        #expect(options[2].label == sidecarName("Parallel"))
    }

    @Test func aChoiceOfANewerAppIsShownByItsName() {
        let options = ModelSearchEngineWords.options(screen(chosen: "later"))
        #expect(options.last?.id == "later")
        #expect(options.last?.label == sidecarName("later"))
        #expect(options.last?.detail == nil)
    }

    /// A second company may have read the search, whatever the reason was.
    @Test func eachReasonNamesBothCompanies() {
        let reasons = [
            SdkSidecarThreadSearchPassedUnavailable, SdkSidecarThreadSearchPassedRefused,
            SdkSidecarThreadSearchPassedRateLimited, SdkSidecarThreadSearchPassedPrice, SdkSidecarThreadSearchPassedPayee,
            SdkSidecarThreadSearchPassedOffer, SdkSidecarThreadSearchPassedClosed, "a later one",
        ]
        let lines = reasons.map { BotRunWords.passed(.init(providerName: "Brave", reasonId: $0), to: "Parallel") }
        for line in lines {
            #expect(line.contains("Brave") && line.contains("Parallel"))
        }
        #expect(Set(lines).count == 5)
        #expect(lines.last == lines.first)
    }
}
