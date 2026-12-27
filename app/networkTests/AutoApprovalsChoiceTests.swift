//
//  AutoApprovalsChoiceTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

@MainActor
struct AutoApprovalsChoiceTests {
    /// Ask shows as chosen while Automatic is kept without its disclosure, so a
    /// press on it has to be heard: only rows answer one on what is chosen.
    @Test(arguments: [false, true]) func aPressOnAskIsHeardWhileItIsChosen(isAutoOffered: Bool) {
        var screen = AutoApprovalsScreen()
        screen.modeId = SdkSidecarAutoApprovalAsk
        screen.canChange = true
        screen.isAutoOffered = isAutoOffered
        let choice = KitChoice(label: "", options: screen.choices, selected: screen.modeId, onSelect: { _ in })
        #expect(choice.isRows)
        #expect(screen.choices.first?.id == SdkSidecarAutoApprovalAsk)
    }
}
