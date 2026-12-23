//
//  MailTime.swift
//  URnetwork
//

import Foundation

/// How a list says when a message came.
enum MailTime: Equatable {
    case time
    case weekday
    /// with its year where that is not this one
    case date(hasYear: Bool)

    /// The heading a message stands under in a list grouped by day.
    enum Heading {
        /// a list without days: search, a category, a group
        case none
        case today
        case yesterday
        case week
        /// a month
        case older
    }

    /// The one rule of every list of mail, the same in every app. Under
    /// Yesterday the heading says the day, so the row says the time. A week is
    /// the headings' own: today and the six days before it, by the calendar.
    static func of(_ date: Date, under heading: Heading, now: Date, calendar: Calendar) -> MailTime {
        switch heading {
        case .today, .yesterday:
            return .time
        case .week:
            return .weekday
        case .none:
            let today = calendar.startOfDay(for: now)
            // a sender's clock ahead of this one is today too
            if today <= date {
                return .time
            }
            if let week = calendar.date(byAdding: .day, value: -6, to: today), week <= date {
                return .weekday
            }
        case .older:
            break
        }
        return .date(hasYear: !calendar.isDate(date, equalTo: now, toGranularity: .year))
    }
}
