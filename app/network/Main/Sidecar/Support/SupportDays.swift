//
//  SupportDays.swift
//  URnetwork
//

import Foundation

/// The days a long conversation stands under.
enum SupportDays {
    /// The day of each message by its id; one with no time stands with the one
    /// before it, and "" is none.
    static func names(
        _ messages: [(id: String, at: Date?)],
        name: (Date) -> String = SupportDays.name
    ) -> [String: String] {
        var day = ""
        var days: [String: String] = [:]
        for message in messages {
            if let at = message.at {
                day = name(at)
            }
            days[message.id] = day
        }
        return days
    }

    /// The system's own words: Today and Yesterday, else the date.
    static func name(_ at: Date) -> String {
        formatter.string(from: at)
    }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()
}
