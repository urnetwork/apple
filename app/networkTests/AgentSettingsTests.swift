//
//  AgentSettingsTests.swift
//  networkTests
//
//  What the agents' settings say and ask (DESIGN-UI T72).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct AgentSettingsTests {
    private let approval = AgentSettingsScreen.Approval(
        id: "1", repository: "ur://home/site", destination: "work", target: "main", isMerge: true, isStanding: true
    )

    @Test func theDeadlineInForceIsAmongThoseToChoose() {
        #expect(AgentSettingsWords.choices([15, 30, 60], with: 45) == [15, 30, 45, 60])
        #expect(AgentSettingsWords.choices([15, 30, 60], with: 30) == [15, 30, 60])
    }

    @Test func aDayThatIsNoneIsNotADay() {
        let calendar = Calendar(identifier: .gregorian)
        #expect(AgentSettingsWords.day(0, calendar: calendar) == calendar.standaloneWeekdaySymbols[0])
        #expect(AgentSettingsWords.day(7, calendar: calendar).isEmpty)
        #expect(AgentSettingsWords.day(-1, calendar: calendar).isEmpty)
    }

    @Test func theDigestsTimeIsTodaysInThisZone() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 3600))
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let date = AgentSettingsWords.date(.init(isOn: true, day: 1, hour: 9, minute: 30), now: now, calendar: calendar)
        #expect(calendar.dateComponents([.hour, .minute], from: date) == DateComponents(hour: 9, minute: 30))
        #expect(calendar.isDate(date, inSameDayAs: now))
    }

    @Test func revokingNamesWhatIsRevoked() throws {
        let asked = try #require(AgentSettingsWords.question(
            .init(revision: "1", kindId: SdkSidecarAgentReviewRevoke, approval: approval, path: "")
        ))
        #expect(asked.message == "ur://home/site\n" + AgentSettingsWords.approval(approval))
        #expect(asked.message.contains("main"))
        #expect(asked.message.contains("work"))
    }

    @Test func nothingIsAskedInWordsThatArentThere() {
        #expect(AgentSettingsWords.question(
            .init(revision: "1", kindId: SdkSidecarAgentReviewRevoke, approval: nil, path: "")
        ) == nil)
        #expect(AgentSettingsWords.question(
            .init(revision: "1", kindId: "new question", approval: approval, path: "")
        ) == nil)
    }

    @Test func aFolderSaysHowItIsKept() throws {
        let words = try #require(AgentSettingsWords.folder(.init(
            path: "/home/one", stateId: SdkSidecarAgentFolderReady, fileCount: 12, repositoryCount: 2,
            warningId: SdkSidecarAgentFolderPeriodic
        )))
        #expect(words.contains(sidecarText("agent_prefs_index_totals", "12", "2")))
        #expect(words.contains(sidecarText("agent_prefs_index_periodic")))
    }
}
