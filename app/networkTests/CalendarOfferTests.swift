//
//  CalendarOfferTests.swift
//  networkTests
//
//  The events that an agent proposed: what a card says of one, and what of it
//  goes into the system's event sheet.
//

#if os(iOS)
import EventKit
#endif
import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct CalendarOfferTests {
    typealias Event = CalendarOfferScreen.Event

    private let meeting = Event(
        id: "a", title: "Planning", place: "Room 2", notes: "Bring the numbers", day: "2027-03-01",
        lastDay: "2027-03-01", startsAt: Date(timeIntervalSince1970: 1_803_891_600),
        endsAt: Date(timeIntervalSince1970: 1_803_895_200), zone: "Europe/Berlin", people: ["Ann", "Ben"],
        remindMinutes: [10]
    )

    @Test func whomTheAgentNamedIsSaidAndNobodyIsInvited() throws {
        let words = try #require(CalendarOfferWords.people(meeting))
        #expect(words.contains("Ann") && words.contains("Ben"))
        #expect(CalendarOfferWords.people(Event(id: "b")) == nil)
    }

    @Test func everyAnswerAndEveryRefusalHasWords() {
        #expect(CalendarOfferWords.state(SdkSidecarCalendarOfferOpen) == nil)
        let states = [SdkSidecarCalendarOfferOpened, SdkSidecarCalendarOfferAdded, SdkSidecarCalendarOfferDeclined]
        #expect(Set(states.compactMap(CalendarOfferWords.state)).count == states.count)
        #expect(CalendarOfferWords.error("") == nil)
        let errors = [
            SdkSidecarCalendarOfferErrorNotOpened, SdkSidecarCalendarOfferErrorFailed, SdkSidecarStaleOffline,
        ]
        #expect(Set(errors.compactMap(CalendarOfferWords.error)).count == errors.count)
    }

    /// Days are days: no zone moves them.
    @Test func wholeDaysKeepTheirDays() {
        var days = Event(id: "b", day: "2027-03-01", lastDay: "2027-03-01", isAllDay: true)
        #expect(CalendarOfferWords.when(days).contains(sidecarText("settings_calendar_all_day")))
        #expect(CalendarOfferWords.when(days).contains(CalendarsWords.day("2027-03-01")))
        days.lastDay = "2027-03-03"
        #expect(CalendarOfferWords.when(days) == CalendarsWords.time(days.shown))
        days.isRepeated = true
        #expect(CalendarOfferWords.when(days).contains(sidecarText("calendar_events_repeats")))
    }

    /// Another app gets one file, and the one before it is gone.
    @Test func aFileOfAnEventReplacesTheOneBefore() throws {
        defer { CalendarOfferFile.clear() }
        let first = try #require(CalendarOfferFile.write(.init(id: 1, eventId: "a", name: "a.ics", content: "one")))
        let second = try #require(CalendarOfferFile.write(.init(id: 2, eventId: "b", name: "../b.ics", content: "two")))
        #expect(!FileManager.default.fileExists(atPath: first.path))
        #expect(try String(contentsOf: second, encoding: .utf8) == "two")
        #expect(second.lastPathComponent == "b.ics")
        #expect(second.deletingLastPathComponent().lastPathComponent == "calendar-offer")
    }

    #if os(iOS)
    @Test func theSheetHasAllOfTheEventButThePeople() throws {
        var event = meeting
        event.isRepeated = true
        event.repeatEvery = "weekly"
        event.repeatInterval = 2
        event.repeatCount = 5
        let filled = try #require(CalendarOfferSheet.event(event, in: EKEventStore()))
        #expect(filled.title == "Planning")
        #expect(filled.location == "Room 2")
        #expect(filled.notes == "Bring the numbers")
        #expect(filled.startDate == event.startsAt)
        #expect(filled.endDate == event.endsAt)
        #expect(filled.timeZone?.identifier == "Europe/Berlin")
        #expect(filled.alarms?.map(\.relativeOffset) == [-600])
        let rule = try #require(filled.recurrenceRules?.first)
        #expect(rule.frequency == .weekly && rule.interval == 2 && rule.recurrenceEnd?.occurrenceCount == 5)
        #expect(!filled.hasAttendees)
    }

    /// The file has the whole of what a sheet would lose.
    @Test func whatTheSheetWouldLoseGoesAsAFile() {
        var event = meeting
        event.fitsSheet = false
        #expect(CalendarOfferSheet.event(event, in: EKEventStore()) == nil)
        event.fitsSheet = true
        event.isRepeated = true
        event.repeatEvery = "every_full_moon"
        #expect(CalendarOfferSheet.event(event, in: EKEventStore()) == nil)
    }
    #endif
}
