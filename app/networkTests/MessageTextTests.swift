//
//  MessageTextTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/// Which way a sender's words read, whatever language the app is in.
struct MessageTextTests {

    private static let arabic = "\u{0631}\u{0645}\u{0632}\u{0643}"
    private static let hebrew = "\u{05E7}\u{05D5}\u{05D3}"

    @Test func theFirstLetterSaysTheDirection() {
        #expect(BurnerDirection(of: "418 302 is your code") == .leftToRight)
        #expect(BurnerDirection(of: "418 302 \(Self.arabic)") == .rightToLeft)
        #expect(BurnerDirection(of: "1. \(Self.hebrew) GitHub") == .rightToLeft)
        #expect(BurnerDirection(of: "GitHub \(Self.hebrew)") == .leftToRight)
    }

    @Test func numbersAloneReadLeftToRight() {
        #expect(BurnerDirection(of: "418 302") == .leftToRight)
        #expect(BurnerDirection(of: "+1 (555) 0100") == .leftToRight)
        #expect(BurnerDirection(of: "") == .leftToRight)
    }

    @Test func aMessageInOneDirectionStaysOneText() {
        let text = "Hello,\n\nyour code is\n418 302\n\nThanks"
        let runs = MessageRun.runs(of: [MessagePart(text: text)])
        #expect(runs == [
            MessageRun(id: 0, direction: .leftToRight, hasLetters: true, parts: [MessagePart(text: text)]),
        ])
    }

    @Test func aCodeOnItsOwnLineIsPartedFromWordsThatReadRightToLeft() {
        let runs = MessageRun.runs(of: [MessagePart(text: "\(Self.arabic)\n\n418 302\n\(Self.hebrew)")])
        #expect(runs == [
            MessageRun(id: 0, direction: .rightToLeft, hasLetters: true, parts: [MessagePart(text: Self.arabic)]),
            MessageRun(id: 1, direction: .leftToRight, hasLetters: false, parts: [MessagePart(text: "\n418 302")]),
            MessageRun(id: 2, direction: .rightToLeft, hasLetters: true, parts: [MessagePart(text: Self.hebrew)]),
        ])
    }

    @Test func anAddressKeepsWhereItLeads() {
        let link = MessagePart(text: "example.com/a", url: "https://example.com/a", host: "example.com")
        let runs = MessageRun.runs(of: [MessagePart(text: "\(Self.arabic) "), link, MessagePart(text: "\nSee you")])
        #expect(runs.map(\.parts) == [[MessagePart(text: "\(Self.arabic) "), link], [MessagePart(text: "See you")]])
    }

    @Test func aSenderCannotMakeAViewOfEachLine() {
        let text = Array(repeating: "\(Self.arabic)\n1", count: 5000).joined(separator: "\n")
        let runs = MessageRun.runs(of: [MessagePart(text: text)], maxCount: 10)
        #expect(runs.count == 10)
        // nothing of the text is lost
        #expect(runs.flatMap(\.parts).map(\.text).joined(separator: "\n") == text)
    }
}
