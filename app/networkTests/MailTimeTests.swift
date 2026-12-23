//
//  MailTimeTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/// What a mail row says of its time: the table every app tests against
/// (MailTimeTest.kt in the android repository).
struct MailTimeTests {

    private struct Vector {
        let zone: String
        let now: Int64
        let mail: Int64
        let heading: MailTime.Heading
        let says: MailTime

        init(_ zone: String, _ now: Int64, _ mail: Int64, _ heading: MailTime.Heading, _ says: MailTime) {
            self.zone = zone
            self.now = now
            self.mail = mail
            self.heading = heading
            self.says = says
        }
    }

    private static let vectors = [
        // no day headings: search, a category, a group
        Vector("UTC", 1798023600000, 1798022460000, .none, .time),
        Vector("UTC", 1798023600000, 1797984000000, .none, .time),
        // a sender's clock ahead of this one
        Vector("UTC", 1798023600000, 1798077600000, .none, .time),
        Vector("UTC", 1798023600000, 1797983940000, .none, .weekday),
        Vector("UTC", 1798023600000, 1797465600000, .none, .weekday),
        Vector("UTC", 1798023600000, 1797465540000, .none, .date(hasYear: false)),
        Vector("UTC", 1798023600000, 1766486460000, .none, .date(hasYear: true)),
        // the same two moments, each by its own zone's day
        Vector("UTC", 1797980400000, 1797949800000, .none, .time),
        Vector("Asia/Tokyo", 1797980400000, 1797949800000, .none, .weekday),
        // the clocks went forward this morning
        Vector("America/New_York", 1772985600000, 1772427600000, .none, .weekday),
        Vector("America/New_York", 1772985600000, 1772425800000, .none, .date(hasYear: false)),
        // under a day's heading
        Vector("UTC", 1798023600000, 1798022460000, .today, .time),
        Vector("UTC", 1798023600000, 1797930000000, .yesterday, .time),
        Vector("UTC", 1798023600000, 1797757200000, .week, .weekday),
        Vector("UTC", 1798023600000, 1796202000000, .older, .date(hasYear: false)),
        Vector("UTC", 1798023600000, 1762074000000, .older, .date(hasYear: true)),
    ]

    @Test func aRowSaysTheTimeTheWeekdayOrTheDate() throws {
        for vector in Self.vectors {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: vector.zone))
            let said = MailTime.of(
                Date(timeIntervalSince1970: Double(vector.mail) / 1000),
                under: vector.heading,
                now: Date(timeIntervalSince1970: Double(vector.now) / 1000),
                calendar: calendar
            )
            #expect(said == vector.says, "\(vector.mail) at \(vector.now) in \(vector.zone) under \(vector.heading)")
        }
    }
}
