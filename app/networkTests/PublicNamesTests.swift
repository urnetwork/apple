//
//  PublicNamesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct PublicNamesTests {
    private func name(
        _ stateId: String, url: String = "https://shop.example.test", endedId: String = "", service: String = "vite",
        audienceId: String = SdkSidecarBridgeAudiencePublic, isWorking: Bool = false, errorId: String = "",
        isUrlSecret: Bool = false, canNewLink: Bool = false
    ) -> PublicNamesScreen.Name {
        .init(
            id: "n", host: "shop.example.test", url: TeamSecret(url), isUrlSecret: isUrlSecret, canNewLink: canNewLink,
            port: 5173, service: service,
            audienceId: audienceId, until: Date(timeIntervalSince1970: 1_790_000_000),
            stateId: stateId, endedId: endedId, approvalId: "", canStop: true, canAgain: false, canForget: false,
            isWorking: isWorking, errorId: errorId
        )
    }

    private func form(
        audienceId: String = SdkSidecarBridgeAudienceMembers, isForStrangers: Bool = false, host: String = "shop",
        digest: String = "d", stepId: String = "", errorId: String = ""
    ) -> PublicNamesScreen.Form {
        .init(
            digest: digest, portText: "5173", isPortFixed: true, portErrorId: "", service: "vite", name: "shop",
            host: host, nameErrorId: "", audienceIds: [], audienceId: audienceId, durationsMillis: [],
            durationMillis: 3_600_000, isForStrangers: isForStrangers, networkHost: "example.test",
            showsNetwork: true, isReading: false, canPublish: true, stepId: stepId, errorId: errorId
        )
    }

    /// Nothing is copied or opened before the name is up, nor after.
    @Test func onlyAnOpenNameHasAnAddress() {
        #expect(PublicNamesWords.address(name(SdkSidecarPublishNameStateOpen)) != nil)
        for id in [
            SdkSidecarPublishNameStateAsking, SdkSidecarPublishNameStateOpening, SdkSidecarPublishNameStateEnded, "new",
        ] {
            #expect(PublicNamesWords.address(name(id)) == nil)
        }
    }

    /// The address is the one that the row names, over https.
    @Test func anAddressThatIsNotTheNameOpensNothing() {
        for url in [
            "http://shop.example.test", "https://other.example.test", "https://shop.example.test@other.test",
            "javascript:alert(1)", "",
        ] {
            #expect(PublicNamesWords.address(name(SdkSidecarPublishNameStateOpen, url: url)) == nil)
        }
    }

    /// A link that lets in whoever has it is copied as a secret, and so is one
    /// whose audience this build doesn't know.
    @Test func aLinkForWhoeverHasItIsASecret() {
        let state = SdkSidecarPublishNameStateOpen
        #expect(PublicNamesWords.isSecret(name(state, audienceId: SdkSidecarBridgeAudienceLink)))
        #expect(PublicNamesWords.isSecret(name(state, audienceId: "new")))
        #expect(!PublicNamesWords.isSecret(name(state, audienceId: SdkSidecarBridgeAudiencePublic)))
        // and never stands among what the row says
        let signed = name(state, url: "https://shop.example.test/?key=secret", audienceId: SdkSidecarBridgeAudienceLink)
        #expect(PublicNamesWords.address(signed) != nil)
        #expect(PublicNamesWords.facts(signed)?.contains("secret") == false)
        #expect(!"\(signed)".contains("key=secret"))
        #expect(!String(reflecting: signed).contains("key=secret"))
        #expect(PublicNamesWords.isSecret(name(state, isUrlSecret: true)))
    }

    /// The name says what the link does, or that there is none yet.
    @Test func aNameSaysWhetherItHasALink() {
        let state = SdkSidecarPublishNameStateOpen, audienceId = SdkSidecarBridgeAudienceLink
        let made = name(state, audienceId: audienceId, isUrlSecret: true, canNewLink: true)
        #expect(PublicNamesWords.link(made) == sidecarText("publish_name_link_secret"))
        let none = name(state, url: "", audienceId: audienceId, canNewLink: true)
        #expect(PublicNamesWords.link(none) == sidecarText("publish_name_no_link"))
        #expect(PublicNamesWords.address(none) == nil)
        #expect(PublicNamesWords.link(name(state)) == nil)
    }

    /// Only the name that is asked about, and only while the sdk offers it.
    @Test func aNewLinkIsAskedForWhereItIsOffered() {
        let state = SdkSidecarPublishNameStateOpen
        #expect(PublicNameAct.newLink.isOffered(for: name(state, canNewLink: true)))
        #expect(!PublicNameAct.newLink.isOffered(for: name(state)))
        #expect(PublicNameAct.stop.line != PublicNameAct.newLink.line)
        #expect(PublicNameAct.newLink.title(name(state)).contains("shop.example.test"))
    }

    /// A stop that nobody confirmed isn't said to have worked.
    @Test func aStopThatDidNotComeThroughSaysSo() {
        let state = SdkSidecarPublishNameStateOpen, id = SdkSidecarPublishNameErrorNotReached
        #expect(PublicNamesWords.unsettled(name(state, errorId: id)) != nil)
        #expect(PublicNamesWords.unsettled(name(state, isWorking: true, errorId: id)) == nil)
        #expect(PublicNamesWords.unsettled(name(state)) == nil)
    }

    @Test func eachStateSaysItsOwn() {
        let ids = [
            SdkSidecarPublishNameStateAsking, SdkSidecarPublishNameStateOpening, SdkSidecarPublishNameStateOpen,
            SdkSidecarPublishNameStateEnded,
        ]
        #expect(Set(ids.compactMap { PublicNamesWords.state(name($0)) }).count == ids.count)
        // one of a newer sdk is never said to be up
        #expect(PublicNamesWords.state(name("new")) == nil)
        // a limit of the network says itself what ended the address
        var limited = name(SdkSidecarPublishNameStateEnded, endedId: SdkSidecarPublishNameEndedRefused)
        limited.limit = LimitLine(plain: "plain", offer: "plain")
        #expect(PublicNamesWords.state(limited) == "plain")
    }

    @Test func eachEndSaysWhy() {
        let ids = [
            SdkSidecarPublishNameEndedRestarted, SdkSidecarPublishNameEndedTime, SdkSidecarPublishNameEndedStopped,
            SdkSidecarPublishNameEndedRefused, SdkSidecarPublishNameEndedUnanswered,
            SdkSidecarPublishNameEndedChanged, SdkSidecarPublishNameEndedPortClosed, SdkSidecarPublishNameEndedRules,
            SdkSidecarPublishNameEndedTaken, SdkSidecarPublishNameEndedCertificate, SdkSidecarPublishNameEndedFailed,
        ]
        #expect(Set(ids.map(PublicNamesWords.ended)).count == ids.count)
        #expect(PublicNamesWords.ended("new") == PublicNamesWords.ended(SdkSidecarPublishNameEndedFailed))
    }

    /// A port and a name can both be wrong, in their own ways.
    @Test func aWrongPortIsNotAWrongName() {
        let id = SdkSidecarPublishNameErrorInvalid
        #expect(PublicNamesWords.portError(id) != PublicNamesWords.error(id))
        #expect(PublicNamesWords.portError("") == nil)
        #expect(PublicNamesWords.error("new") == PublicNamesWords.error(SdkSidecarPublishNameErrorFailed))
    }

    /// Whatever changes what a yes opens asks for the end of the sheet again.
    @Test func aChangeOfWhatIsAskedIsAnotherRequest() {
        let asked = PublicNamesWords.asked(form())
        #expect(asked == PublicNamesWords.asked(form()))
        #expect(asked != PublicNamesWords.asked(form(audienceId: SdkSidecarBridgeAudiencePublic)))
        #expect(asked != PublicNamesWords.asked(form(isForStrangers: true)))
        #expect(asked != PublicNamesWords.asked(form(host: "other")))
        #expect(asked != PublicNamesWords.asked(form(digest: "e")))
    }

    @Test func aFailedPublishAlwaysSaysSo() {
        #expect(PublicNamesWords.outcome(form()) == nil)
        #expect(PublicNamesWords.outcome(form(stepId: SdkSidecarPublishNameStepWorking)) == nil)
        #expect(PublicNamesWords.outcome(form(stepId: SdkSidecarPublishNameStepFailed)) != nil)
        #expect(PublicNamesWords.outcome(form(stepId: SdkSidecarPublishNameStepChanged)) != nil)
    }

    /// Who can open it is always said, also where this build has no word.
    @Test func anUnknownAudienceKeepsItsName() {
        #expect(PublicNamesWords.audience("new") == "new")
        #expect(PublicNamesWords.facts(name(SdkSidecarPublishNameStateOpen, service: "")) != nil)
    }
}
