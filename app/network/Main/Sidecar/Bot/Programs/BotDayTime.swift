//
//  BotDayTime.swift
//  URnetwork
//
//  A schedule's days and times of day, which the sdk has as numbers and names
//  of no zone.
//

import Foundation

/// A day and a time of day of no zone, as the sdk has them. Both are held in
/// one zone without summer time, where every one of them is there once.
enum BotDayTime {
    static let zone = TimeZone.gmt

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    static func date(hour: Int, minute: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: TimeInterval((hour * 60 + minute) * 60))
    }

    static func time(_ at: Date) -> (hour: Int, minute: Int) {
        let parts = calendar.dateComponents([.hour, .minute], from: at)
        return (parts.hour ?? 0, parts.minute ?? 0)
    }

    /// The day named "2026-12-31"; nil for none.
    static func date(day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
    }

    static func day(_ at: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: at)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The person's own day now, whatever day it is in `zone`.
    static func today(now: Date) -> Date {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: now)
        return calendar.date(from: parts) ?? now
    }

    /// "11:55 PM" or "23:55", as the person writes it.
    static func clock(hour: Int, minute: Int) -> String {
        date(hour: hour, minute: minute).formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone)
        )
    }

    /// "Dec 31, 2026"; nil for none.
    static func words(day: String) -> String? {
        date(day: day)?.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: zone))
    }

    /// The sdk's names of the days of the week, in the order they are shown,
    /// each with the language's short one.
    static let weekDays: [(id: String, label: String)] = {
        // the first is Sunday, whatever day the person's week begins on
        let symbols = Calendar.current.shortStandaloneWeekdaySymbols
        let ids = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        let days = zip(ids, symbols).map { (id: $0, label: $1) }
        let first = Calendar.current.firstWeekday - 1
        return days.indices.contains(first) ? Array(days[first...] + days[..<first]) : days
    }()
}
