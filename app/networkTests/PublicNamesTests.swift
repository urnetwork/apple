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
        isUrlSecret: Bool = false, canNewLink: Bool = false, errorUntil: Date? = nil,
        own: PublicNamesScreen.Own? = nil
    ) -> PublicNamesScreen.Name {
        .init(
            id: "n", host: "shop.example.test", url: TeamSecret(url), isUrlSecret: isUrlSecret, canNewLink: canNewLink,
            port: 5173, service: service,
            audienceId: audienceId, until: Date(timeIntervalSince1970: 1_790_000_000),
            stateId: stateId, endedId: endedId, approvalId: "", canStop: true, canAgain: false, canForget: false,
            isWorking: isWorking, errorId: errorId, errorUntil: errorUntil, own: own
        )
    }

    private func own(
        _ stateId: String, wayId: String = SdkSidecarPublishNameWayAddress, found: [String] = [],
        problemId: String = "", canAllow: Bool = false
    ) -> PublicNamesScreen.Own {
        .init(
            alsoHost: "shop.kim.example.test", stateId: stateId, problemId: problemId, wayId: wayId,
            records: [
                SdkSidecarPublishNameRecordCaa, SdkSidecarPublishNameRecordAddress,
                SdkSidecarPublishNameRecordCaaDomain,
            ].map { .init(useId: $0, type: "CAA", name: "shop", value: "v", isFound: found.contains($0)) },
            checkedAt: nil, canAllow: canAllow, canCheck: true
        )
    }

    private func form(
        audienceId: String = SdkSidecarBridgeAudienceMembers, isForStrangers: Bool = false, host: String = "shop",
        digest: String = "d", stepId: String = "", errorId: String = "", domains: [String] = [],
        domainsReasonId: String = "", domain: String = "", wayId: String = "", termsUrl: String = "",
        termsVersion: String = ""
    ) -> PublicNamesScreen.Form {
        .init(
            digest: digest, portText: "5173", isPortFixed: true, portErrorId: "", service: "vite",
            domains: domains, domainsReasonId: domainsReasonId, domain: domain, wayIds: [], wayId: wayId,
            alsoHost: "", termsUrl: termsUrl, termsVersion: termsVersion, name: "shop", host: host, nameErrorId: "", audienceIds: [], audienceId: audienceId, durationsMillis: [],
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
            SdkSidecarPublishNameStateWaiting, SdkSidecarPublishNameStateEnded,
        ]
        #expect(Set(ids.compactMap { PublicNamesWords.state(name($0)) }).count == ids.count)
        // one of a newer sdk is never said to be up
        #expect(PublicNamesWords.state(name("new")) == nil)
        // a limit of the network says itself what ended the address
        var limited = name(SdkSidecarPublishNameStateEnded, endedId: SdkSidecarPublishNameEndedRefused)
        limited.limit = LimitLine(plain: "plain", offer: "plain")
        #expect(PublicNamesWords.state(limited) == "plain")
    }

    /// One that was open before a restart opens by itself: it says what it waits for
    /// and never that it is up or has ended.
    @Test func aNameThatWaitsAfterARestartSaysForWhat() {
        func waiting(_ waitsId: String) -> PublicNamesScreen.Name {
            var waiting = name(SdkSidecarPublishNameStateWaiting)
            waiting.waitsId = waitsId
            waiting.isUntilEnded = true
            return waiting
        }
        let ids = [
            SdkSidecarPublishNameWaitsNetwork, SdkSidecarPublishNameWaitsPortClosed, SdkSidecarPublishNameWaitsChanged,
            SdkSidecarPublishNameWaitsPlan, SdkSidecarPublishNameWaitsRules, SdkSidecarPublishNameWaitsTaken,
            SdkSidecarPublishNameWaitsFailed,
        ]
        for id in ids {
            #expect(PublicNamesWords.state(waiting(id)) == sidecarText("publish_name_waiting_\(id)"))
        }
        #expect(Set(ids.compactMap { PublicNamesWords.state(waiting($0)) }).count == ids.count)
        for id in ["", "newer"] {
            #expect(PublicNamesWords.state(waiting(id)) == sidecarText("publish_name_waiting_failed"))
        }
        // nothing opens it now, whatever the sdk sent with it
        #expect(PublicNamesWords.address(waiting(SdkSidecarPublishNameWaitsNetwork)) == nil)
        var limited = waiting(SdkSidecarPublishNameWaitsPlan)
        limited.limit = LimitLine(plain: "plain", offer: "plain")
        #expect(PublicNamesWords.state(limited) == "plain")
    }

    /// One without an end says so, which a time that isn't known doesn't.
    @Test func aNameThatStaysUntilItIsEndedSaysSo() {
        var staying = name(SdkSidecarPublishNameStateOpen)
        staying.isUntilEnded = true
        #expect(PublicNamesWords.state(staying) == sidecarText("publish_name_open_until_ended"))
        #expect(PublicNamesWords.state(name(SdkSidecarPublishNameStateOpen)) != PublicNamesWords.state(staying))
        #expect(PublicNamesWords.duration(SdkSidecarPublishNameUntilEndedMillis) == sidecarText("publish_name_until_ended"))
        #expect(PublicNamesWords.duration(86_400_000) == BotWorkWords.duration(seconds: 86_400))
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

    // MARK: an address on a domain of the network's own

    /// The way that lets somebody else get certificates is a caution, and the terms
    /// are named with what opens them.
    @Test func anOwnAddressSaysWhatItsWayAndItsTermsMean() throws {
        let alias = form(
            host: "www.example.test", domains: ["example.test"], domain: "example.test",
            wayId: SdkSidecarPublishNameWayAlias, termsUrl: "https://ca.example.test/terms", termsVersion: "v2"
        )
        let note = try #require(PublicNamesWords.wayNote(alias))
        #expect(note.tone == .caution)
        #expect(note.text == sidecarText("publish_name_way_alias_note", "www.example.test"))
        #expect(PublicNamesWords.next(alias) == sidecarText("publish_name_own_next"))
        let terms = try #require(PublicNamesWords.terms(alias))
        #expect(terms.url.absoluteString == "https://ca.example.test/terms")
        #expect(terms.label.contains("ca.example.test") && terms.label.contains("v2"))
        let address = form(host: "www.example.test", domain: "example.test", wayId: SdkSidecarPublishNameWayAddress)
        #expect(PublicNamesWords.wayNote(address)?.tone == nil)
        #expect(PublicNamesWords.wayNote(address)?.text
            == sidecarText("publish_name_way_address_note", "www.example.test"))
        // a name of ours has neither
        #expect(PublicNamesWords.wayNote(form()) == nil)
        #expect(PublicNamesWords.next(form()) == sidecarText("publish_name_next"))
        for url in ["", "http://ca.example.test", "javascript:alert(1)", "https://kim@ca.example.test"] {
            #expect(PublicNamesWords.terms(form(termsUrl: url)) == nil)
        }
    }

    @Test func withNoDomainTheSheetSaysWhy() {
        let none = form(domainsReasonId: SdkSidecarPublishNameDomainsNone)
        #expect(PublicNamesWords.addsDomain(none))
        #expect(PublicNamesWords.noDomains(none) == nil)
        for id in [
            SdkSidecarPublishNameDomainsRole, SdkSidecarPublishNameDomainsSignIn, SdkSidecarPublishNameDomainsUnread,
        ] {
            #expect(!PublicNamesWords.addsDomain(form(domainsReasonId: id)))
            #expect(PublicNamesWords.noDomains(form(domainsReasonId: id)) != nil)
        }
        for id in ["", SdkSidecarPublishNameDomainsReading] {
            #expect(!PublicNamesWords.addsDomain(form(domainsReasonId: id)))
            #expect(PublicNamesWords.noDomains(form(domainsReasonId: id)) == nil)
        }
        #expect(!PublicNamesWords.addsDomain(form(domains: ["example.test"])))
    }

    /// A new sign-in signs out first: never while a name of this device needs it.
    @Test func aNewSignInIsOfferedOnlyWhereItEndsNoName() {
        #expect(PublicNamesWords.noDomains(form(domainsReasonId: SdkSidecarPublishNameDomainsSignIn))
            == sidecarText("publish_name_domain_sign_in"))
        var screen = PublicNamesScreen()
        #expect(PublicNamesWords.canSignOut(screen))
        screen.names = [name(SdkSidecarPublishNameStateEnded)]
        #expect(PublicNamesWords.canSignOut(screen))
        for stateId in [
            SdkSidecarPublishNameStateOpen, SdkSidecarPublishNameStateOpening, SdkSidecarPublishNameStateAsking,
            SdkSidecarPublishNameStateWaiting,
        ] {
            screen.names = [name(SdkSidecarPublishNameStateEnded), name(stateId)]
            screen.deviceName = ""
            #expect(!PublicNamesWords.canSignOut(screen))
            // another computer goes on without this app
            screen.deviceName = "Studio"
            #expect(PublicNamesWords.canSignOut(screen))
        }
    }

    /// Another domain, way or terms is another request.
    @Test func whatAnOwnAddressIsAskedWithIsPartOfTheYes() {
        let asked = PublicNamesWords.asked(form(domain: "example.test", wayId: SdkSidecarPublishNameWayAddress))
        for other in [
            form(wayId: SdkSidecarPublishNameWayAddress),
            form(domain: "example.test", wayId: SdkSidecarPublishNameWayAlias),
            form(domain: "example.test", wayId: SdkSidecarPublishNameWayAddress, termsUrl: "https://ca.example.test"),
            form(domain: "example.test", wayId: SdkSidecarPublishNameWayAddress, termsVersion: "v2"),
        ] {
            #expect(PublicNamesWords.asked(other) != asked)
        }
    }

    /// The CAA record goes first, with the way that needs it.
    @Test func theRecordsSayWhichComesFirst() {
        let opening = SdkSidecarPublishNameStateOpening, records = SdkSidecarPublishNameOwnRecords
        let first = sidecarText("publish_name_own_records_first"), all = sidecarText("publish_name_own_records")
        #expect(PublicNamesWords.state(name(opening, own: own(records))) == first)
        let address = own(records, found: [SdkSidecarPublishNameRecordAddress])
        #expect(PublicNamesWords.state(name(opening, own: address)) == first)
        for id in [SdkSidecarPublishNameRecordCaa, SdkSidecarPublishNameRecordCaaDomain] {
            #expect(PublicNamesWords.state(name(opening, own: own(records, found: [id]))) == all)
        }
        #expect(PublicNamesWords.state(name(opening, own: own(records, wayId: SdkSidecarPublishNameWayAlias))) == all)
        // a name of ours looks as before, and an own one is up only once it is open
        #expect(PublicNamesWords.state(name(opening)) == sidecarText("publish_name_opening"))
        let notYet = name(opening, own: own(SdkSidecarPublishNameOwnOpen))
        #expect(PublicNamesWords.state(notYet) == sidecarText("publish_name_opening"))
        #expect(PublicNamesWords.address(notYet) == nil)
    }

    /// Whoever adds the address may not have chosen how it is led here.
    @Test func addingAnAddressSaysWhatItAllows() {
        let opening = SdkSidecarPublishNameStateOpening, unallowed = SdkSidecarPublishNameOwnUnallowed
        let alias = own(unallowed, wayId: SdkSidecarPublishNameWayAlias, canAllow: true)
        #expect(PublicNamesWords.allowing(name(opening, own: alias))
            == sidecarText("publish_name_way_alias_note", "shop.example.test"))
        #expect(PublicNamesWords.needsRole(alias) == nil)
        #expect(PublicNamesWords.allowing(name(opening, own: own(unallowed, canAllow: true))) == nil)
        #expect(PublicNamesWords.needsRole(own(unallowed)) == sidecarText("publish_name_error_role"))
        #expect(PublicNamesWords.needsRole(own(SdkSidecarPublishNameOwnChecking)) == nil)
    }

    @Test func eachRefusalOfAnAddressSaysItsOwn() {
        let state = SdkSidecarPublishNameStateOpening
        let ids = [
            SdkSidecarPublishNameErrorOwnTaken, SdkSidecarPublishNameErrorOwnNone, SdkSidecarPublishNameErrorRole,
            SdkSidecarPublishNameErrorSignIn, SdkSidecarPublishNameErrorEntries,
            SdkSidecarPublishNameErrorFirstDays, SdkSidecarPublishNameErrorRestricted,
            SdkSidecarPublishNameErrorMapped, SdkSidecarPublishNameErrorRefused, SdkSidecarPublishNameErrorFailed,
        ]
        let until = Date(timeIntervalSince1970: 1_790_000_000)
        let said = ids.compactMap { PublicNamesWords.unsettled(name(state, errorId: $0, errorUntil: until)) }
        #expect(Set(said).count == ids.count)
        // never without its time
        #expect(PublicNamesWords.error(SdkSidecarPublishNameErrorFirstDays)
            == PublicNamesWords.error(SdkSidecarPublishNameErrorFailed))
        let problems = [
            SdkSidecarPublishNameOwnProblemTerms, SdkSidecarPublishNameOwnProblemAccount,
            SdkSidecarPublishNameOwnProblemAdmin, SdkSidecarPublishNameOwnProblemCaa,
        ]
        #expect(Set(problems.compactMap { PublicNamesWords.problem(own("", problemId: $0)) }).count == problems.count)
        #expect(PublicNamesWords.problem(own("")) == nil)
    }

    /// Who can open it is always said, also where this build has no word.
    @Test func anUnknownAudienceKeepsItsName() {
        #expect(PublicNamesWords.audience("new") == "new")
        #expect(PublicNamesWords.facts(name(SdkSidecarPublishNameStateOpen, service: "")) != nil)
    }
}
