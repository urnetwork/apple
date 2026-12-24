//
//  MainNavigationTabIconTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * Which drawing a tab's icon has, by its real pixels (DESIGN-ICON.md 1).
 */
struct MainNavigationTabIconTests {

    @Test func fewRealPixelsHaveTheSimplerDrawing() {
        for (width, scale, isTiny) in [
            (32.0, 2.0, false), (32, 3, false),
            // the Mac's sidebar and the mark in Bot's head
            (16, 1, true), (16, 2, false),
            (20, 1.25, true), (20, 1.5, false),
            (48, 1, false),
        ] {
            for tab in [MainNavigationTab.bot, .burner] {
                let name = MainNavigationTabIcon.name(tab, width: width, scale: scale)
                #expect(name == "ur.symbols.tab.\(tab.rawValue)" + (isTiny ? ".tiny" : ""))
            }
        }
    }

    @Test func aSelectedTabHasAFilledDrawingOnlyWhereThereIsOne() {
        #expect(MainNavigationTabIcon.name(.account, isSelected: true, width: 32, scale: 3) == "ur.symbols.tab.account.fill")
        #expect(MainNavigationTabIcon.name(.account, width: 16, scale: 1) == "ur.symbols.tab.account")
        #expect(MainNavigationTabIcon.name(.bot, isSelected: true, width: 32, scale: 3) == "ur.symbols.tab.bot")
        #expect(MainNavigationTabIcon.name(.burner, isSelected: true, width: 32, scale: 3) == "ur.symbols.tab.burner")
    }
}
