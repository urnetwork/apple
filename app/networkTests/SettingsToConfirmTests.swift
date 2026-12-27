//
//  SettingsToConfirmTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The settings that wait for the person since a device was removed (D-UI-109),
/// on their page and in a run.
struct SettingsToConfirmTests {

    private func setting(
        _ key: String, value: SettingToConfirm.Value = .init(kindId: SdkSidecarSettingValueOff),
        theirs: SettingToConfirm.Value? = nil, reasonId: String = SdkSidecarSettingWritten,
        deviceName: String = "Laptop", waits: Bool = false
    ) -> SettingToConfirm {
        .init(id: key, value: value, theirs: theirs, reasonId: reasonId, deviceName: deviceName, waits: waits)
    }

    private func sdkSetting(_ key: String, reason: String) -> SdkSidecarSettingToConfirm {
        let value = SdkSidecarSettingValue()
        value.kind = SdkSidecarSettingValueOff
        let setting = SdkSidecarSettingToConfirm()
        setting.key = key
        setting.reason = reason
        setting.deviceName = "Laptop"
        setting.value = value
        return setting
    }

    // MARK: the page

    /// Neither value of an unclear one is chosen for the person.
    @Test func anUnclearSettingStartsWithNothingChosen() throws {
        let unclear = sdkSetting(SdkSidecarSettingModelsEgress, reason: SdkSidecarSettingUnclear)
        unclear.theirs = SdkSidecarSettingValue()
        let row = SdkSidecarSettingToConfirmRow()
        row.setting = unclear
        row.choice = SdkSidecarSettingChoiceNone
        row.canChooseTheirs = true
        let rows = SdkNewSidecarSettingToConfirmRowList()
        rows?.add(row)
        let snapshot = SdkSidecarSettingsToConfirmSnapshot()
        snapshot.settings = rows
        snapshot.revision = "r1"
        let screen = SettingsToConfirmScreen(snapshot)
        let shown = try #require(screen.rows.first)
        #expect(shown.choiceId == SdkSidecarSettingChoiceNone)
        #expect(shown.canChooseTheirs && shown.setting.theirs != nil)
        #expect(!screen.canConfirm && screen.revision == "r1")
        #expect(screen.count == 1)
    }

    /// Nothing leads to a page that has nothing.
    @Test func anEmptyPageHasNoRowAnywhere() {
        #expect(SettingsToConfirmScreen().count == nil)
        #expect(SettingsToConfirmScreen(SdkSidecarSettingsToConfirmSnapshot()).count == nil)
        var screen = SettingsToConfirmScreen()
        screen.notUsed = [
            .init(id: "models.allow", value: .init(kindId: SdkSidecarSettingValueList), deviceName: ""),
        ]
        #expect(screen.count == 0)
        #expect(screen.asked == nil)
    }

    /// What Confirm answers is all that is shown, and what is chosen of it
    /// isn't read again.
    @Test func confirmAnswersWhatWasOnTheScreen() {
        func screen(_ setting: SettingToConfirm, choiceId: String) -> SettingsToConfirmScreen {
            var screen = SettingsToConfirmScreen()
            screen.rows = [.init(setting: setting, choiceId: choiceId, canChooseTheirs: false)]
            return screen
        }
        let mail = setting(SdkSidecarSettingModelsMcpMail)
        let on = setting(SdkSidecarSettingModelsMcpMail, value: .init(kindId: SdkSidecarSettingValueOn))
        let asked = screen(mail, choiceId: SdkSidecarSettingChoiceKeep).asked
        #expect(asked != nil)
        #expect(screen(mail, choiceId: SdkSidecarSettingChoiceNone).asked == asked)
        #expect(screen(on, choiceId: SdkSidecarSettingChoiceKeep).asked != asked)
    }

    @Test func theModelsThatWaitAreSaidOnce() {
        var screen = SettingsToConfirmScreen()
        #expect(SettingsToConfirmWords.models(screen) == nil)
        screen.doRemoteModelsWait = true
        #expect(SettingsToConfirmWords.models(screen) == sidecarText("settings_confirm_remote_wait"))
        screen.doModelsWait = true
        #expect(SettingsToConfirmWords.models(screen) == sidecarText("settings_confirm_models_wait"))
    }

    @Test func aRefusedConfirmSaysWhy() {
        #expect(SettingsToConfirmWords.failed("") == nil)
        let words = [
            SdkSidecarSettingsToConfirmFailed, SdkSidecarSettingsToConfirmOffline, SdkSidecarSettingsToConfirmChanged,
            SdkSidecarVaultNotReady,
        ].compactMap(SettingsToConfirmWords.failed)
        #expect(Set(words).count == 4)
        let failed = SettingsToConfirmWords.failed(SdkSidecarSettingsToConfirmFailed)
        #expect(SettingsToConfirmWords.failed("of a newer sdk") == failed)
    }

    @Test func theButtonSaysHowManyItConfirms() {
        var screen = SettingsToConfirmScreen()
        #expect(SettingsToConfirmWords.confirm(screen) == sidecarText("settings_confirm_do"))
        screen.chosenCount = 3
        #expect(SettingsToConfirmWords.confirm(screen).contains(3.formatted()))
    }

    // MARK: a setting

    @Test func eachSettingHasANameAndANewerOneItsKey() {
        let keys = [
            SdkSidecarSettingApprovals, SdkSidecarSettingModelsAllow, SdkSidecarSettingModelsTiers,
            SdkSidecarSettingModelsTeeOnly, SdkSidecarSettingModelsResidency, SdkSidecarSettingModelsEgress,
            SdkSidecarSettingModelsAnySeller, SdkSidecarSettingModelsMcpMail, SdkSidecarSettingModelsSignInMail,
            SdkSidecarSettingCacheLonger, SdkSidecarSettingDeadlines, SdkSidecarSettingDisclosures,
            SdkSidecarSettingIndexerGrant, SdkSidecarSettingPrograms, SdkSidecarSettingInstructions,
            SdkSidecarSettingModelsSearchEngine,
        ]
        let labels = keys.map(SettingsToConfirmWords.label)
        #expect(Set(labels).count == keys.count)
        for (key, label) in zip(keys, labels) {
            #expect(label != sidecarAddress(key), "\(key)")
        }
        #expect(SettingsToConfirmWords.label("models.later").contains("models.later"))
    }

    @Test func aSearchEngineIsCalledByItsName() {
        let key = SdkSidecarSettingModelsSearchEngine
        func said(_ text: String) -> String {
            SettingsToConfirmWords.value(.init(kindId: SdkSidecarSettingValueWord, text: text), of: key)
        }
        #expect(said(SdkSidecarModelSearchEngineAuto) == sidecarText("models_search_engine_auto"))
        #expect(said(SdkSidecarModelSearchEngineBrave) == "Brave")
        #expect(said("later") == sidecarAddress("later"))
        #expect(SettingsToConfirmWords.value(.init(kindId: SdkSidecarSettingValueDefault), of: key)
            == sidecarText("models_search_engine_auto"))
    }

    /// An empty list of models is none, and no list is every one.
    @Test func noModelIsNeverSaidToBeEveryModel() {
        let none = SettingToConfirm.Value(kindId: SdkSidecarSettingValueList)
        let every = SettingToConfirm.Value(kindId: SdkSidecarSettingValueDefault)
        let key = SdkSidecarSettingModelsAllow
        #expect(SettingsToConfirmWords.value(none, of: key) == sidecarText("settings_confirm_list_none"))
        #expect(SettingsToConfirmWords.value(every, of: key) == sidecarText("models_allow_every"))
    }

    @Test func aValueIsShownWhole() {
        let fields = SettingToConfirm.Value(kindId: SdkSidecarSettingValueFields, fields: [
            .init(name: "default", value: "device"), .init(name: "example", value: "exit:de"),
        ])
        let words = SettingsToConfirmWords.value(fields, of: SdkSidecarSettingModelsEgress)
        #expect(words.contains("exit:de") && words.contains("example") && words.contains("device"))
        let deadlines = SettingToConfirm.Value(kindId: SdkSidecarSettingValueFields, fields: [
            .init(name: "default_minutes", value: "15"), .init(name: "notify_first_pass", value: "false"),
        ])
        let times = SettingsToConfirmWords.value(deadlines, of: SdkSidecarSettingDeadlines)
        #expect(!times.contains("default_minutes") && times.contains(AgentSettingsWords.minutes(15)))
        #expect(times.contains(String(localized: "Off")))
        let text = SettingToConfirm.Value(kindId: SdkSidecarSettingValueText, text: "Never push.\nAsk first.")
        #expect(SettingsToConfirmWords.value(text, of: SdkSidecarSettingInstructions) == "Never push.\nAsk first.")
    }

    @Test func eachReasonHasASentenceWithAndWithoutADevice() {
        let reasons = [
            SdkSidecarSettingWritten, SdkSidecarSettingReset, SdkSidecarSettingUnclear, SdkSidecarSettingOther,
        ]
        let named = reasons.compactMap { SettingsToConfirmWords.reason(setting("k", reasonId: $0)) }
        #expect(named.count == reasons.count && named.allSatisfy { $0.contains("Laptop") })
        let unnamed = reasons.compactMap { SettingsToConfirmWords.reason(setting("k", reasonId: $0, deviceName: "")) }
        #expect(Set(unnamed).count == reasons.count)
        #expect(!unnamed.contains { $0.hasPrefix("settings_confirm") || $0.contains("%") })
        #expect(SettingsToConfirmWords.reason(setting("k", reasonId: SdkSidecarSettingUnread)) != nil)
        // one of a newer sdk's has none
        #expect(SettingsToConfirmWords.why(setting("k", reasonId: "later")) == nil)
        #expect(SettingsToConfirmWords.why(setting("k", reasonId: "later", waits: true)) != nil)
    }

    // MARK: in a run

    private func request(settings: [SettingToConfirm], failed: String = "") -> BotRequestsScreen.Request {
        .init(
            id: "ask", version: 1, kindId: SdkSidecarRunRequestSelect, purposeId: SdkSidecarRunPurposeSettings,
            isUntrusted: false, title: "terminal words", message: "terminal words",
            options: [
                .init(option: "yes", label: "", choiceId: SdkSidecarRunChoiceConfirmSettings, price: nil),
                .init(option: "no", label: "", choiceId: SdkSidecarRunChoiceStop, price: nil),
            ],
            placeholder: "", text: "", plan: "", resetAt: nil, review: nil, canAlwaysWait: false, isAlwaysWait: false,
            hasAlwaysWaitFailed: false, disclosure: nil, disclosureShown: .loading, canAnswer: true, canCancel: false,
            isSending: false, failedReasonId: failed, settings: settings
        )
    }

    @Test func aRunAsksInTheAppsWordsWithEachSetting() {
        let asked = request(settings: [setting(SdkSidecarSettingModelsMcpMail, waits: true)])
        #expect(BotRequestCard.title(asked) == sidecarText("settings_confirm_run_title"))
        #expect(BotRequestCard.words(asked.options[0]) == sidecarText("settings_confirm_do"))
        #expect(BotRequestCard.words(asked.options[1]) == sidecarText("bot_run_stop"))
        let shown = asked.settings.map(SettingsToConfirmWords.inRun)
        #expect(shown.first?.contains(sidecarText("bot_run_needs_confirmation")) == true)
    }

    /// Confirm waits until all of it was on the screen, and Stop doesn't.
    @Test func confirmingInARunDecides() {
        let options = request(settings: []).options
        #expect(BotRequestCard.decides(options[0], purposeId: SdkSidecarRunPurposeSettings))
        #expect(!BotRequestCard.decides(options[1], purposeId: SdkSidecarRunPurposeSettings))
    }

    /// The sdk's request carries them, and one that failed still does.
    @Test func aFailedAnswerKeepsTheRequest() {
        let settings = SdkNewSidecarSettingToConfirmList()
        settings?.add(sdkSetting(SdkSidecarSettingModelsMcpMail, reason: SdkSidecarSettingWritten))
        let asked = SdkSidecarRunRequest()
        asked.key = "ask"
        asked.purpose = SdkSidecarRunPurposeSettings
        asked.settings = settings
        asked.canAnswer = true
        asked.failedReason = SdkSidecarSettingsToConfirmOffline
        let request = BotRequestsScreen.Request(asked)
        #expect(request.settings.map(\.id) == [SdkSidecarSettingModelsMcpMail])
        #expect(request.canAnswer && request.failedReasonId == SdkSidecarSettingsToConfirmOffline)
    }
}
