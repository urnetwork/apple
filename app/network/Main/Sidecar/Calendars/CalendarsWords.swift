//
//  CalendarsWords.swift
//  URnetwork
//
//  What the calendars' page says of a calendar, of adding one and of an event.
//

import Foundation
import URnetworkSdk

enum CalendarsWords {
    // MARK: a calendar

    /// Under its name: what it is, what an agent may do in it, and what is
    /// wrong with it.
    static func row(_ calendar: CalendarsScreen.Calendar) -> String? {
        KitRules.facts([
            calendar.calendar == calendar.label ? nil : calendar.calendar,
            calendar.host.isEmpty ? nil : sidecarAddress(calendar.host),
            calendar.isWritable ? sidecarText("calendar_links_writable") : sidecarText("calendar_links_read_only"),
            calendar.isDefault ? sidecarText("calendar_links_default") : nil,
            calendar.isOwnConnection ? sidecarText("calendar_row_own_connection") : nil,
            state(calendar.stateId),
        ])
    }

    /// How the check really reached the server, where that is worth a line: the
    /// network's rules come before the person's choice.
    static func over(_ overId: String, isOwn: Bool) -> String? {
        switch overId {
        case SdkSidecarCalendarOverDevice:
            return sidecarText(isOwn ? "calendar_add_over_is_device" : "calendar_add_over_rule_device")
        case SdkSidecarCalendarOverNetwork: return isOwn ? sidecarText("calendar_add_over_rule_network") : nil
        case SdkSidecarCalendarOverPrivate: return isOwn ? sidecarText("calendar_add_over_private") : nil
        default: return nil
        }
    }

    static func state(_ id: String) -> String? {
        switch id {
        case SdkSidecarCalendarReached: return nil
        case SdkSidecarCalendarRejected: return sidecarText("calendar_row_rejected")
        case SdkSidecarCalendarNeedsConnection: return sidecarText("calendar_row_connection")
        default: return sidecarText("calendar_row_unreached")
        }
    }

    /// It has a password or an address of its own, which can be typed again.
    static func canSetAgain(_ calendar: CalendarsScreen.Calendar) -> Bool {
        calendar.formId == SdkSidecarCalendarFormCaldav || calendar.formId == SdkSidecarCalendarFormIcs
    }

    static func removal(_ calendar: CalendarsScreen.Calendar) -> String {
        guard calendar.formId == SdkSidecarCalendarFormCaldav, !calendar.host.isEmpty else {
            return sidecarText("calendar_remove_note")
        }
        return sidecarText("calendar_remove_note") + "\n\n"
            + sidecarText("calendar_remove_note_password", sidecarName(calendar.host))
    }

    /// How the last act went; nil for nothing to say.
    static func notice(_ screen: CalendarsScreen) -> String? {
        let name = sidecarName(screen.noticeName)
        switch screen.noticeId {
        case SdkSidecarCalendarNoticeNone: return nil
        case SdkSidecarCalendarNoticeSaved: return sidecarText("calendar_notice_saved", name)
        case SdkSidecarCalendarNoticeRemoved: return sidecarText("calendar_notice_removed", name)
        case SdkSidecarCalendarNoticeCheck: return sidecarText("calendar_notice_check", name)
        default: return error(screen.noticeErrorId, formId: "")
        }
    }

    // MARK: adding one

    static func form(_ id: String) -> String {
        switch id {
        case SdkSidecarCalendarFormGoogle: return sidecarText("calendar_add_form_google")
        case SdkSidecarCalendarFormMicrosoft: return sidecarText("calendar_add_form_microsoft")
        case SdkSidecarCalendarFormIcs: return sidecarText("calendar_add_form_ics")
        default: return sidecarText("calendar_add_form_caldav")
        }
    }

    static func formNote(_ id: String) -> String? {
        switch id {
        case SdkSidecarCalendarFormCaldav: return sidecarText("calendar_add_form_caldav_note")
        case SdkSidecarCalendarFormIcs: return sidecarText("calendar_links_read_only")
        default: return nil
        }
    }

    /// Nil for no error.
    static func error(_ id: String, formId: String) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarCalendarErrorRejected:
            return formId == SdkSidecarCalendarFormIcs
                ? sidecarText("calendar_add_error_rejected_address") : sidecarText("calendar_add_error_rejected")
        case SdkSidecarCalendarErrorAddress: return sidecarText("calendar_add_error_address")
        case SdkSidecarCalendarErrorUnanswered: return sidecarText("calendar_add_error_unanswered")
        case SdkSidecarCalendarErrorTooLarge: return sidecarText("calendar_add_error_too_large")
        case SdkSidecarCalendarErrorMaxCount: return sidecarText("calendar_add_full")
        case SdkSidecarCalendarErrorNotAllowed: return sidecarText("calendar_add_error_not_allowed")
        case SdkSidecarCalendarErrorConnection: return sidecarText("calendar_add_error_connection")
        case SdkSidecarCalendarErrorGone: return sidecarText("calendar_add_error_gone")
        default: return sidecarText("calendar_add_error_failed")
        }
    }

    static func labelError(_ id: String) -> String? {
        switch id {
        case SdkSidecarCalendarLabelFine: return nil
        case SdkSidecarCalendarLabelTaken: return sidecarText("calendar_add_name_taken")
        default: return sidecarText("calendar_add_name_invalid")
        }
    }

    /// Under the field for the name: what is wrong with it, what becomes of it,
    /// or what it is for.
    static func labelNote(_ add: CalendarsScreen.Add, typed: String) -> String {
        if let error = labelError(add.labelErrorId) {
            return error
        }
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty, !add.label.isEmpty, typed != add.label {
            return sidecarText("calendar_add_name_becomes", sidecarName(add.label))
        }
        return sidecarText("calendar_add_name_note")
    }

    /// What else the app password opens, and where the person ends it.
    static func reach(_ id: String) -> String? {
        switch id {
        case SdkSidecarCalendarReachNone: return nil
        case SdkSidecarCalendarReachIcloud: return sidecarText("calendar_add_reach_icloud")
        case SdkSidecarCalendarReachFastmail: return sidecarText("calendar_add_reach_fastmail")
        case SdkSidecarCalendarReachNextcloud: return sidecarText("calendar_add_reach_nextcloud")
        default: return sidecarText("calendar_add_reach_other")
        }
    }

    /// Under a calendar that was found.
    static func found(_ found: CalendarsScreen.Found) -> String? {
        KitRules.facts([
            found.isWritable ? sidecarText("calendar_links_writable") : sidecarText("calendar_links_read_only"),
            found.isShared ? sidecarText("approval_note_check_calendar_shared") : nil,
        ])
    }

    /// In fours, so that a person can compare it.
    static func key(_ key: String) -> String {
        stride(from: 0, to: key.count, by: 4).map { at -> String in
            let start = key.index(key.startIndex, offsetBy: at)
            return String(key[start..<(key.index(start, offsetBy: 4, limitedBy: key.endIndex) ?? key.endIndex)])
        }
        .joined(separator: " ")
    }

    // MARK: the events

    /// The events of one day.
    struct Day: Identifiable, Equatable {
        /// "2026-12-26"
        let id: String
        var events: [CalendarsScreen.Event]
    }

    /// The events by their days, in the order they come in.
    static func days(_ events: [CalendarsScreen.Event]) -> [Day] {
        events.reduce(into: []) { days, event in
            if days.last?.id == event.day {
                days[days.count - 1].events.append(event)
            } else {
                days.append(Day(id: event.day, events: [event]))
            }
        }
    }

    /// The noon of a day, so that no change of the clocks moves it; nil for
    /// what is no day.
    static func date(_ day: String, in calendar: Calendar = .current) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// "Today", "Tomorrow", then "Monday, December 28".
    static func day(_ day: String, in calendar: Calendar = .current) -> String {
        guard let date = date(day, in: calendar) else { return day }
        guard calendar.isDateInToday(date) || calendar.isDateInTomorrow(date) else {
            return date.formatted(.dateTime.weekday(.wide).month(.wide).day())
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }

    static func title(_ event: CalendarsScreen.Event) -> String {
        event.title.isEmpty ? sidecarText("calendar_events_untitled") : event.title
    }

    /// Its time on its day, or its days where it goes on for more.
    static func time(_ event: CalendarsScreen.Event) -> String {
        if event.isAllDay {
            guard event.day != event.lastDay, let start = date(event.day), let end = date(event.lastDay), start < end else {
                return sidecarText("settings_calendar_all_day")
            }
            return (start..<end).formatted(date: .abbreviated, time: .omitted)
        }
        guard let start = event.startsAt, let end = event.endsAt else { return "" }
        guard start < end else {
            return start.formatted(date: .omitted, time: .shortened)
        }
        return (start..<end).formatted(date: event.day == event.lastDay ? .omitted : .abbreviated, time: .shortened)
    }

    /// Under an event's title. The calendar is named where there is more than
    /// one.
    static func row(_ event: CalendarsScreen.Event, namesCalendar: Bool) -> String? {
        KitRules.facts([
            time(event),
            event.isDeclined ? sidecarText("calendar_events_declined") : nil,
            event.place,
            namesCalendar ? event.calendarLabel : nil,
        ])
    }

    static func facts(_ event: CalendarsScreen.Event) -> [KitFact] {
        var facts = [KitFact(
            label: sidecarText("calendar_events_when"),
            value: KitRules.facts([
                event.isAllDay || event.day == event.lastDay ? day(event.day) : nil,
                time(event),
                event.isRepeated ? sidecarText("calendar_events_repeats") : nil,
                event.isDeclined ? sidecarText("calendar_events_declined") : nil,
            ]) ?? ""
        )]
        func add(_ wordsId: String, _ value: String) {
            if !value.isEmpty {
                facts.append(KitFact(label: sidecarText(wordsId), value: value))
            }
        }
        add("settings_calendar_location", event.place)
        add("calendar_events_calendar", event.calendarLabel)
        add("calendar_events_organizer", event.organizer)
        add("settings_calendar_attendees", 0 < event.peopleCount ? event.peopleCount.formatted() : "")
        return facts
    }
}
