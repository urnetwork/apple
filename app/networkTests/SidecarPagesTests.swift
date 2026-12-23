//
//  SidecarPagesTests.swift
//  networkTests
//

import Foundation
import SwiftUI
import Testing
@testable import URnetwork

/** What a page with a detail keeps, and what it lets go of (UI-KIT "List beside detail"). */
@MainActor
struct SidecarPagesTests {

    @Test func theNextItemStartsWithoutTheFieldsOfTheLast() {
        let fields = SidecarFields()
        fields.belong(to: "a")
        fields.binding("reason", "lost").wrappedValue = "used"
        fields.belong(to: "a")
        #expect(fields.binding("reason", "lost").wrappedValue == "used")

        // straight from one to the other, beside the list
        fields.belong(to: "b")
        #expect(fields.binding("reason", "lost").wrappedValue == "lost")
    }

    @Test func aClosedItemKeepsItsFieldsUntilOneOpensAgain() {
        let fields = SidecarFields()
        fields.belong(to: "a")
        fields.binding("reason", "lost").wrappedValue = "used"
        fields.belong(to: nil)
        #expect(fields.binding("reason", "lost").wrappedValue == "used")
        fields.belong(to: "a")
        #expect(fields.binding("reason", "lost").wrappedValue == "lost")
    }

    @Test func aFieldTakenAwayIsNotTheOneItStartedWith() {
        let fields = SidecarFields()
        fields.belong(to: "a")
        let start: Date? = Date(timeIntervalSince1970: 0)
        #expect(fields.binding("held", start).wrappedValue == start)
        fields.binding("held", start).wrappedValue = nil
        #expect(fields.binding("held", start).wrappedValue == nil)
    }

    private final class PageState {}

    @Test func aPageBuiltAnewGoesOnWithTheSameState() {
        let pages = SidecarPages()
        let old = SidecarTaken<PageState>()
        let new = SidecarTaken<PageState>()
        let state = old.take(from: pages) { PageState() }
        #expect(new.take(from: pages) { PageState() } === state)
        // a page that nobody rebuilds has its own
        #expect(SidecarTaken<PageState>().take(from: nil) { PageState() } !== state)
    }

    @Test func aPageThatIsGoneIsNotKept() {
        let pages = SidecarPages()
        weak var gone: PageState?
        do {
            let view = SidecarTaken<PageState>()
            gone = view.take(from: pages) { PageState() }
            #expect(gone != nil)
        }
        #expect(gone == nil)
    }

    @Test func aViewThatLeavesLateDoesNotTakeTheNewOneOffTheScreen() {
        let presence = SidecarScreenPresence()
        let old = UUID()
        let new = UUID()
        presence.set(old, isOnScreen: true)
        presence.set(new, isOnScreen: true)
        presence.set(old, isOnScreen: false)
        #expect(presence.isOnScreen)
        presence.set(new, isOnScreen: false)
        #expect(!presence.isOnScreen)
    }
}
