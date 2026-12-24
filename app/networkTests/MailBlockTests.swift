//
//  MailBlockTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/// Which blocks of a message as it was sent stand on the page, and how.
struct MailBlockTests {

    private func picture(_ id: Int, _ picture: MailPicture, opens link: BurnerLink? = nil) -> MailBlock {
        MailBlock(id: id, kind: .picture(picture, opens: link))
    }

    @Test func aPictureOnTheWebThatSaysNothingWaitsForThePerson() {
        let silent = picture(0, MailPicture(number: 1))
        #expect(!silent.shows(hasAskedForWeb: false))
        #expect(silent.shows(hasAskedForWeb: true))
        #expect(picture(0, MailPicture(number: 1, text: "Our shop")).shows(hasAskedForWeb: false))
        #expect(picture(0, MailPicture(number: 1, isInside: true)).shows(hasAskedForWeb: false))
        let link = BurnerLink(url: "https://example.com", host: "example.com")
        #expect(picture(0, MailPicture(number: 1), opens: link).shows(hasAskedForWeb: false))
    }

    @Test func anItemKeepsToTheOneAboveIt() {
        let places = MailBlockPlace.places([
            MailBlock(id: 0, kind: .paragraph),
            MailBlock(id: 1, kind: .item(number: 1), list: 1),
            MailBlock(id: 2, kind: .paragraph, list: 1),
            MailBlock(id: 3, kind: .paragraph),
        ], hasAskedForWeb: false)
        #expect(places.map(\.gap) == [.none, .wide, .tight, .wide])
    }

    @Test func aQuotesLineGoesOnWhileItIsNoDeeper() {
        let quotes = [0, 1, 2, 1, 0, 1]
        let blocks = quotes.enumerated().map { MailBlock(id: $0.offset, kind: .paragraph, quote: $0.element) }
        let places = MailBlockPlace.places(blocks, hasAskedForWeb: false)
        #expect(places.map(\.isQuoteJoined) == [false, false, false, true, false, false])
    }

    @Test func whatIsLeftOutPartsNothing() {
        let places = MailBlockPlace.places([
            MailBlock(id: 0, kind: .paragraph, quote: 1),
            picture(1, MailPicture(number: 1)),
            MailBlock(id: 2, kind: .paragraph, quote: 1),
        ], hasAskedForWeb: false)
        #expect(places.map(\.id) == [0, 2])
        #expect(places.last?.isQuoteJoined == true)
    }
}
