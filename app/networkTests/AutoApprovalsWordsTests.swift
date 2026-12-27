//
//  AutoApprovalsWordsTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Settings > Automatic approvals: the check on this device, and what it
/// decided.
struct AutoApprovalsWordsTests {
    private static let kinds = [
        SdkSidecarAutoApprovalKindAddress, SdkSidecarAutoApprovalKindEnclave, SdkSidecarAutoApprovalKindCalendar,
        SdkSidecarAutoApprovalKindService, SdkSidecarAutoApprovalKindSupport,
    ]

    private func row(
        _ outcomeId: String, kindId: String, placeText: String = "example.com", reasons: [ApprovalNote] = []
    ) -> AutoApprovalsScreen.Row {
        .init(
            id: "r", version: 1, outcomeId: outcomeId, kindId: kindId, placeText: placeText, reasons: reasons,
            actionId: "", deviceName: "Studio", modelText: "", at: Date(timeIntervalSince1970: 1_800_000_000),
            reviewText: "", canMark: true, isMarked: false
        )
    }

    /// What it approved and what it left to the person never read the same.
    @Test func eachKindSaysWhatWasDecided() {
        let titles = [SdkSidecarAutoApprovalApproved, SdkSidecarAutoApprovalAsked].flatMap { outcomeId in
            Self.kinds.map { AutoApprovalsWords.title(row(outcomeId, kindId: $0)) }
                + [AutoApprovalsWords.title(row(outcomeId, kindId: ""))]
        }
        #expect(Set(titles).count == titles.count)
        #expect(titles.filter { $0.contains("example.com") }.count == 8)
    }

    /// A sentence with an empty name is never shown.
    @Test(arguments: [SdkSidecarAutoApprovalApproved, SdkSidecarAutoApprovalAsked])
    func aPlaceThatIsntKnownIsLeftOut(outcomeId: String) {
        let plain = AutoApprovalsWords.title(row(outcomeId, kindId: ""))
        for kindId in Self.kinds where kindId != SdkSidecarAutoApprovalKindSupport {
            #expect(AutoApprovalsWords.title(row(outcomeId, kindId: kindId, placeText: "")) == plain)
        }
        #expect(AutoApprovalsWords.title(row(outcomeId, kindId: "newer")) == plain)
    }

    @Test func oneThatWasLeftToThePersonSaysWhy() throws {
        let why = ApprovalNote(id: "", fieldId: "", values: [], text: "It goes to a new site.")
        let asked = row(SdkSidecarAutoApprovalAsked, kindId: SdkSidecarAutoApprovalKindAddress, reasons: [why])
        #expect(try #require(AutoApprovalsWords.line(asked)).contains("It goes to a new site."))
    }

    @Test func theCheckSaysWhereItStands() {
        let ids = [
            SdkSidecarSafetyCheckReady, SdkSidecarSafetyCheckNeeded, SdkSidecarSafetyCheckGetting,
            SdkSidecarSafetyCheckFailed, SdkSidecarSafetyCheckNone,
        ]
        let words = ids.compactMap { AutoApprovalsWords.check(.init(stateId: $0, byteCount: 5_000_000)) }
        #expect(Set(words).count == ids.count)
        #expect(AutoApprovalsWords.check(.init()) == nil)
    }

    @Test func aReasonOfAnotherKindOfDeviceIsNotSaid() {
        #expect(AutoApprovalsWords.reason(SdkSidecarSafetyCheckReasonBrowser) == nil)
        #expect(AutoApprovalsWords.reason(SdkSidecarSafetyCheckReasonNone) == nil)
        #expect(AutoApprovalsWords.reason(SdkSidecarSafetyCheckReasonMemory) != nil)
    }

    /// Automatic can be chosen here, and holds for the person's other devices.
    @Test func automaticWithoutACheckHereNamesTheOtherDevices() {
        var screen = AutoApprovalsScreen()
        screen.check.stateId = SdkSidecarSafetyCheckNone
        screen.modeId = SdkSidecarAutoApprovalAsk
        #expect(!screen.isOthersOnly)
        screen.changingToId = SdkSidecarAutoApprovalAuto
        #expect(screen.isOthersOnly)
        screen.check.stateId = SdkSidecarSafetyCheckReady
        #expect(!screen.isOthersOnly)
    }

    @Test func aCountThatIsntKnownIsLeftOut() {
        var screen = AutoApprovalsScreen()
        #expect(AutoApprovalsWords.today(screen).isEmpty)
        screen.todayCount = 3
        screen.todayAskedCount = 0
        #expect(AutoApprovalsWords.today(screen).count == 2)
    }
}
