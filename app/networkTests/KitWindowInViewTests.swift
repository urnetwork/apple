//
//  KitWindowInViewTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

struct KitWindowInViewTests {

    private let frames: [String: CGRect] = [
        "above": CGRect(x: 0, y: -80, width: 300, height: 80),
        "cut at the top": CGRect(x: 0, y: -10, width: 300, height: 40),
        "whole": CGRect(x: 0, y: 30, width: 300, height: 40),
        "cut at the bottom": CGRect(x: 0, y: 70, width: 300, height: 400),
        "made ready below": CGRect(x: 0, y: 470, width: 300, height: 40),
    ]

    @Test func aRowThatIsOnlyMadeReadyIsNotInView() {
        let inView = KitWindowInView(
            rowIds: ["not made", "above", "cut at the top", "whole", "cut at the bottom", "made ready below"],
            frames: frames, viewportHeight: 470
        )
        #expect(inView.ids == ["cut at the top", "whole", "cut at the bottom"])
        #expect(inView.firstId == "cut at the top")
        #expect(inView.lastId == "cut at the bottom")
    }

    @Test func theyStandInTheListsOrder() {
        let inView = KitWindowInView(rowIds: ["whole", "cut at the top"], frames: frames, viewportHeight: 470)
        #expect(inView.firstId == "whole")
        #expect(inView.lastId == "cut at the top")
    }

    @Test func aListThatIsNotOnTheScreenHasNone() {
        #expect(KitWindowInView().firstId == "")
        let left = KitWindowInView(rowIds: ["whole"], frames: [:], viewportHeight: 470)
        #expect(left.ids.isEmpty && left.lastId == "")
    }
}
