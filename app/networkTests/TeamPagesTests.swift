//
//  TeamPagesTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/// What the Team's pages say that the sdk leaves to the app.
struct TeamPagesTests {

    @Test func aPersonWithoutAnAddressIsToldApartByTheStartOfTheirId() {
        #expect(TeamWords.personId("", id: "0123456789abcdef")?.contains("01234567") == true)
        #expect(TeamWords.personId("", id: "0123456789abcdef")?.contains("012345678") == false)
        #expect(TeamWords.personId("ada@example.com", id: "0123456789abcdef") == nil)
        #expect(TeamWords.personId("", id: "") == nil)
    }

    @Test func everyEventOfTheAuditLogHasASentence() {
        for (event, key) in TeamAuditWords.wordsIds {
            #expect(sidecarText(key) != key, "\(event)")
        }
    }

    /// One that a newer server sends still says what it was.
    @Test func anUnknownEventShowsTheServersWord() {
        let nobody = TeamAuditScreen.Party(kindId: "", id: "", email: "")
        let event = TeamAuditScreen.Event(
            id: "1", version: 1, at: Date(timeIntervalSince1970: 0), wordId: "", actor: nobody,
            actionId: "moon.landing", target: nobody, isTargetShown: false, resultId: "", isResultTold: false
        )
        #expect(TeamAuditWords.title(of: event).contains("moon.landing"))
        #expect(TeamAuditWords.actor(nobody) == nil)
    }
}
