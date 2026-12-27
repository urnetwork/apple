//
//  MailSpamTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What looks for spam is said to be, and who gets the mail for it (DESIGN-UI
/// B18, B20).
struct MailSpamTests {

    private func choice(
        _ kindId: String, modelName: String = "Model", providerName: String = "Company", notHereId: String = ""
    ) -> MailSpamScreen.Choice {
        .init(
            id: kindId, choiceId: kindId, kindId: kindId, modelName: modelName, providerName: providerName, tierId: "",
            isChosen: false, canChoose: true, isWorking: false, notHereId: notHereId, canGetModel: false
        )
    }

    @Test func whoeverElseGetsTheMailIsAskedAboutFirst() {
        #expect(!MailSpamWords.asksFirst(choice(SdkSidecarMailSpamKindFilter)))
        #expect(!MailSpamWords.asksFirst(choice(SdkSidecarMailSpamKindDevice)))
        for kindId in [
            SdkSidecarMailSpamKindSealed, SdkSidecarMailSpamKindProvider, SdkSidecarMailSpamKindKey, "newer",
        ] {
            #expect(MailSpamWords.asksFirst(choice(kindId)))
            #expect(MailSpamWords.ask(choice(kindId)).contains(sidecarText("burner_spam_model_ask_line")))
        }
    }

    /// One this app doesn't know never reads as if nobody could read the mail.
    @Test func whoCanReadTheMailStandsUnderTheName() {
        #expect(MailSpamWords.line(choice(SdkSidecarMailSpamKindFilter)) == nil)
        #expect(MailSpamWords.line(choice("newer"))
            == sidecarText("burner_spam_model_provider_line", sidecarName("Company")))
        #expect(MailSpamWords.supporting(choice(SdkSidecarMailSpamKindSealed), refusedId: "")
            == sidecarText("burner_spam_model_sealed_line"))
    }

    @Test func whyItWasNotChosenIsSaidOnce() throws {
        let here = choice(SdkSidecarMailSpamKindDevice, modelName: "", notHereId: SdkSidecarMailSpamNoModel)
        let words = try #require(MailSpamWords.supporting(here, refusedId: SdkSidecarMailSpamNoModel))
        #expect(words.components(separatedBy: sidecarText("burner_spam_why_no_model")).count == 2)
        #expect(try #require(MailSpamWords.supporting(here, refusedId: SdkSidecarMailSpamNotAllowed))
            .contains(sidecarText("burner_spam_why_not_allowed")))
        #expect(MailSpamWords.why("newer") == sidecarText("burner_spam_failed"))
    }

    /// Whoever a report tells is named in the question, and what became of it
    /// always in words.
    @Test func aReportSaysWhomItTellsAndHowItWent() {
        #expect(MailWords.reportQuestion(to: SdkSidecarMailReportToUrnetwork) == sidecarText("burner_spam_report_ask"))
        #expect(MailWords.reportQuestion(to: SdkSidecarMailReportToProvider)
            == sidecarText("burner_spam_report_ask_provider"))
        let said = [
            SdkSidecarMailReportSending, SdkSidecarMailReportSent, SdkSidecarMailReportWaiting,
            SdkSidecarMailReportFailed, SdkSidecarMailReportRefused, SdkSidecarMailReportNobody,
        ].map(MailWords.report)
        #expect(!said.contains(nil))
        #expect(Set(said).count == said.count)
        #expect(MailWords.report("") == nil)
    }

    @Test func aMessageSaysWhichModelFoundIt() {
        #expect(MailWords.spam(SdkSidecarMailSpamModel, percent: -1, modelName: "")
            == sidecarText("burner_spam_by_model_plain"))
        #expect(MailWords.spam(SdkSidecarMailSpamModel, percent: 90, modelName: "Model")
            == sidecarText("burner_spam_by_model", sidecarName("Model")))
        #expect(MailWords.spam("", percent: 90, modelName: "Model") == nil)
    }

    /// Only the disclosure is opened by itself, and only one that has a name.
    @Test func aRefusalForTheDisclosureOpensIt() {
        var screen = MailSpamScreen()
        screen.refusedId = SdkSidecarMailSpamDisclosure
        #expect(!screen.asksDisclosure)
        screen.disclosureId = "disclosure"
        #expect(screen.asksDisclosure)
        screen.refusedId = SdkSidecarMailSpamNoBalance
        #expect(!screen.asksDisclosure)
    }
}
