//
//  BotDayTimeTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/** A schedule's days and times of day, which are of no zone (DESIGN-UI T18, T51). */
struct BotDayTimeTests {

    @Test func aTimeOfDayComesBackAsItWas() {
        for (hour, minute) in [(0, 0), (7, 5), (12, 0), (23, 59)] {
            let time = BotDayTime.time(BotDayTime.date(hour: hour, minute: minute))
            #expect(time.hour == hour)
            #expect(time.minute == minute)
        }
    }

    @Test func aDayComesBackAsItWas() throws {
        // the days that a zone's summer time would move
        for day in ["2026-01-01", "2026-03-29", "2026-10-25", "2026-12-31", "2028-02-29"] {
            #expect(BotDayTime.day(try #require(BotDayTime.date(day: day))) == day)
        }
    }

    @Test func whatIsNoDayIsNone() {
        for day in ["", "2026-12", "2026-02-30", "2026-13-01", "tomorrow", "2026-12-31-4"] {
            #expect(BotDayTime.date(day: day) == nil)
            #expect(BotDayTime.words(day: day) == nil)
        }
    }

    @Test func todayIsThePersonsOwnDay() throws {
        let now = Date()
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: now)
        let year = try #require(parts.year), month = try #require(parts.month), day = try #require(parts.day)
        #expect(BotDayTime.day(BotDayTime.today(now: now)) == String(format: "%04d-%02d-%02d", year, month, day))
    }

    @Test func theWeekHasEachOfTheSdksDaysOnce() {
        let ids = BotDayTime.weekDays.map(\.id)
        #expect(Set(ids) == ["mon", "tue", "wed", "thu", "fri", "sat", "sun"])
        #expect(ids.count == 7)
        #expect(Set(BotDayTime.weekDays.map(\.label)).count == 7)
    }
}
