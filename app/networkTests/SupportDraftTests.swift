//
//  SupportDraftTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

private final class Writer: SupportWriter {
    let isForm: Bool
    private(set) var restored: [String] = []

    init(isForm: Bool) {
        self.isForm = isForm
    }

    func restore(_ message: String) {
        restored.append(message)
    }
}

/**
 * The message being written goes on from one controller to the next, once and
 * to one of them.
 */
struct SupportDraftTests {

    private let conversation = Writer(isForm: false)
    private let form = Writer(isForm: true)
    private let draft = SupportDraft()

    @Test func theNextOneTakesItOnce() {
        #expect(draft.take(by: conversation) == "")
        draft.keep("hello", of: conversation)
        let next = Writer(isForm: false)
        #expect(draft.take(by: next) == "hello")
        #expect(draft.take(by: Writer(isForm: false)) == "")
        #expect(next.restored.isEmpty)
    }

    @Test func oneThatComesBackGoesOnWithItItself() {
        _ = draft.take(by: conversation)
        draft.keep("hello", of: conversation)
        draft.goOn(conversation)
        #expect(draft.take(by: form) == "")
    }

    @Test func theFormTakesWhatTheConversationKept() {
        _ = draft.take(by: conversation)
        draft.keep("hello", of: conversation)
        #expect(draft.take(by: form) == "hello")
        #expect(form.restored.isEmpty)
    }

    @Test func oneThatEndsAfterTheOtherOpenedHandsItOver() {
        _ = draft.take(by: form)
        #expect(draft.take(by: conversation) == "")
        draft.keep("hello", of: form)
        #expect(conversation.restored == ["hello"])
        #expect(draft.take(by: Writer(isForm: false)) == "")
    }

    @Test func nothingIsHandedOverWhereNothingWasTyped() {
        _ = draft.take(by: form)
        _ = draft.take(by: conversation)
        draft.keep("", of: form)
        #expect(conversation.restored.isEmpty)
        draft.keep("hello", of: conversation)
        #expect(draft.take(by: form) == "hello")
    }

    @Test func anotherWindowsMessageWaitsForTheNextOne() {
        _ = draft.take(by: conversation)
        let other = Writer(isForm: false)
        _ = draft.take(by: other)
        draft.keep("hello", of: conversation)
        #expect(other.restored.isEmpty)
        #expect(draft.take(by: Writer(isForm: false)) == "hello")
    }
}

/** A message that another page wrote for Support's field. */
@MainActor
struct SupportOfferTests {

    @Test func itIsTakenOnceAfterWhatIsWritten() {
        let offer = SupportOffer()
        offer.write("the move stopped")
        #expect(offer.take(after: "hello") == "hello\n\nthe move stopped")
        #expect(offer.take(after: "") == nil)
    }

    @Test func aSignOutTakesItAway() {
        let offer = SupportOffer()
        offer.write("the move stopped")
        offer.signedOut()
        #expect(offer.take(after: "") == nil)
    }
}
