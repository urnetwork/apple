//
//  ProviderKeysTests.swift
//  networkTests
//
//  The person's own provider keys: what a yes is about, what the pages say,
//  and what becomes of a key that is typed. No key is in here, not even an
//  invented one: what is typed are zeros.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct ProviderKeysTests {
    private func key(_ change: (inout ProviderKeysScreen.Key) -> Void = { _ in }) -> ProviderKeysScreen.Key {
        var key = ProviderKeysScreen.Key(id: "examplekey", name: "Example", stateId: SdkSidecarProviderKeyActive)
        key.limitNanoUsd = 20_000_000_000
        change(&key)
        return key
    }

    private func step(
        _ kindId: String, _ change: (inout ProviderKeysScreen.Step) -> Void = { _ in }
    ) -> ProviderKeysScreen.Step {
        var step = ProviderKeysScreen.Step(kindId: kindId, actId: SdkSidecarProviderKeyActConnect)
        step.name = "Example"
        change(&step)
        return step
    }

    @MainActor
    private func sheet(_ step: ProviderKeysScreen.Step) -> ProviderKeyStepSheet {
        ProviderKeyStepSheet(step: step, screen: ProviderKeysScreen(), controller: nil)
    }

    // MARK: a yes is of what was shown whole

    @Test @MainActor func eachYesWaitsForTheEndOfWhatItIsAbout() throws {
        let understood = try #require(sheet(step(SdkSidecarProviderKeyStepTerms)).understood)
        #expect(understood.needsAll)
        #expect(sheet(step(SdkSidecarProviderKeyStepWarning)).turnOn.needsAll)
        let notice = ProviderKeyNotice(
            noticeId: SdkSidecarProviderKeyNoticeChoices, key: key(), isFree: true, controller: nil
        )
        #expect(notice.keepChoices.needsAll)
        #expect(notice.keepChoices.isEnabled)
    }

    /// Opened from the key's page there is nothing to agree to.
    @Test @MainActor func termsThatAreReadAgainHaveNoYes() {
        let again = step(SdkSidecarProviderKeyStepTerms) { $0.actId = SdkSidecarProviderKeyActRead }
        #expect(sheet(again).understood == nil)
    }

    /// What a removed device wrote is said before it is kept.
    @Test func theChoicesOfARemovedDeviceAreNamed() {
        let words = ProviderKeyNotice.unconfirmed(key {
            $0.unconfirmedLimitNanoUsd = 75_000_000_000
            $0.unconfirmedModelCount = 6
        }) ?? ""
        #expect(words.contains(ProviderKeysWords.money(75_000_000_000)))
        #expect(words.contains(sidecarText("models_allow_some", 6)))
        let unlimited = ProviderKeyNotice.unconfirmed(key { $0.isUnconfirmedUnlimited = true }) ?? ""
        #expect(unlimited.contains(String(localized: "No limit")))
    }

    // MARK: a month

    /// Not known isn't 0.
    @Test func aMonthThatIsNotKnownSaysTheLimitAlone() {
        let zero = ProviderKeysWords.row(key { $0.spentNanoUsd = 0 }) ?? ""
        let unknown = ProviderKeysWords.row(key()) ?? ""
        #expect(zero.contains(ProviderKeysWords.money(0)))
        #expect(!unknown.contains(ProviderKeysWords.money(0)))
        #expect(unknown.contains(ProviderKeysWords.money(20_000_000_000)))
        #expect(ProviderKeysWords.row(key { $0.canConnect = true }) == nil)
    }

    @Test func onlyWhatThePersonCanDoIsMarked() {
        for id in [
            SdkSidecarProviderKeyNoticeTypeAgain, SdkSidecarProviderKeyNoticeRefused,
            SdkSidecarProviderKeyNoticeChoices, SdkSidecarProviderKeyNoticeFormer,
        ] {
            #expect(ProviderKeysWords.needsPerson(key { $0.noticeIds = [id] }))
        }
        for id in [
            SdkSidecarProviderKeyNoticeWaiting, SdkSidecarProviderKeyNoticeUnchecked,
            SdkSidecarProviderKeyNoticeOpen, SdkSidecarProviderKeyNoticeUnpriced,
        ] {
            #expect(!ProviderKeysWords.needsPerson(key { $0.noticeIds = [id] }))
        }
    }

    // MARK: words

    @Test func eachErrorHasItsOwnWords() {
        let ids = [
            SdkSidecarProviderKeyErrorOffline, SdkSidecarProviderKeyErrorChanged,
            SdkSidecarProviderKeyErrorNotAllowed, SdkSidecarProviderKeyErrorOff, SdkSidecarProviderKeyErrorWaiting,
            SdkSidecarProviderKeyErrorNeedsLimit, SdkSidecarProviderKeyErrorTooMany, SdkSidecarProviderKeyErrorName,
            SdkSidecarProviderKeyErrorNameTaken, SdkSidecarProviderKeyErrorAddressHttps,
            SdkSidecarProviderKeyErrorAddressForm, SdkSidecarProviderKeyErrorAddressPrivate,
            SdkSidecarProviderKeyErrorAddressListed, SdkSidecarProviderKeyErrorAddressPort,
            SdkSidecarProviderKeyErrorKeyForm, SdkSidecarProviderKeyErrorKeyOther,
            SdkSidecarProviderKeyErrorUnreachable, SdkSidecarProviderKeyErrorRefused,
            SdkSidecarProviderKeyErrorLimit, SdkSidecarProviderKeyErrorRegion, SdkSidecarProviderKeyErrorWorkspace,
            SdkSidecarProviderKeyErrorProvider, SdkSidecarProviderKeyErrorNoModel,
            SdkSidecarProviderKeyErrorManyModels, SdkSidecarProviderKeyErrorModelName,
            SdkSidecarProviderKeyErrorAmount,
        ]
        let words = ids.map { ProviderKeysWords.error($0, name: "Example", otherName: "Other", most: 8) }
        #expect(Set(words).count == ids.count)
        #expect(!words.contains(ProviderKeysWords.error("of a newer sdk", name: "Example")))
    }

    /// It was sent nowhere, and the words say whose it is.
    @Test func aKeyOfAnotherProviderIsNamed() {
        let words = ProviderKeysWords.error(SdkSidecarProviderKeyErrorKeyOther, name: "Example", otherName: "Other")
        #expect(words.contains("Other"))
        #expect(!words.contains("Example"))
    }

    /// Whoever runs the host reads what is sent there, whatever it is called.
    @Test func anAddressIsNamedByItsHost() {
        #expect(step("") { $0.host = "models.example.com" }.reader == "models.example.com")
        #expect(step("").reader == "Example")
    }

    // MARK: a run that stopped at a key

    @Test func aStoppedRunSaysWhyAndWhatMendsIt() {
        let stops = [SdkSidecarRunKeyStopLimit, SdkSidecarRunKeyStopProviderLimit, SdkSidecarRunKeyStopRefused].map {
            BotRequestsScreen.KeyStop(id: $0, keyId: "examplekey", name: "Example", providerText: "")
        }
        #expect(Set(stops.map(ProviderKeysWords.stop)).count == 3)
        #expect(Set(stops.map(ProviderKeysWords.mend)).count == 3)
        #expect(ProviderKeysWords.said("", by: "Example") == nil)
        #expect(ProviderKeysWords.said("No credit.", by: "Example")?.hasSuffix("No credit.") == true)
    }

    @Test func theAnswersOfAStoppedRunAreTheAppsWords() {
        func words(_ choiceId: String) -> String {
            BotRequestCard.words(.init(option: "in English", label: "in English", choiceId: choiceId, price: nil))
        }
        for choiceId in [SdkSidecarRunChoiceRetry, SdkSidecarRunChoiceLocalModel, SdkSidecarRunChoicePaidModel] {
            #expect(words(choiceId) != "in English")
            #expect(!BotRequestCard.decides(
                .init(option: "", label: "", choiceId: choiceId, price: nil), purposeId: SdkSidecarRunPurposeProviderKey
            ))
        }
    }

    // MARK: what is typed

    /// The one call that takes it leaves the field empty.
    @Test @MainActor func aTypedKeyIsTakenOnce() {
        let entry = SecretEntry()
        entry.text = "0000"
        let bytes = entry.take()
        #expect(bytes.count == 4)
        #expect(entry.isEmpty)
        #expect(entry.take().count == 0)
        bytes.clear()
        #expect(bytes.count == 0)
    }
}
