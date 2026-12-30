//
//  CalendarsTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What the calendars' page says of a calendar, of adding one and of an event
/// (DESIGN-UI B18).
struct CalendarsTests {

    private func calendar(
        label: String = "home", calendar: String = "Personal", host: String = "caldav.example.com",
        formId: String = SdkSidecarCalendarFormCaldav, isWritable: Bool = true, isDefault: Bool = false,
        stateId: String = ""
    ) -> CalendarsScreen.Calendar {
        .init(
            id: "1", label: label, calendar: calendar, host: host, formId: formId, isWritable: isWritable,
            isDefault: isDefault, stateId: stateId
        )
    }

    private func event(
        _ id: String = "1", day: String = "2026-12-28", lastDay: String? = nil, isAllDay: Bool = false,
        startsAt: Date? = nil, endsAt: Date? = nil, title: String = "Dinner", place: String = "", isDeclined: Bool = false
    ) -> CalendarsScreen.Event {
        .init(
            id: id, calendarLabel: "home", title: title, day: day, lastDay: lastDay ?? day, isAllDay: isAllDay,
            startsAt: startsAt, endsAt: endsAt, isRepeated: false, place: place, organizer: "", peopleCount: 0,
            notes: "", isDeclined: isDeclined
        )
    }

    // MARK: a calendar

    @Test func aRowSaysWhatAnAgentMayDo() throws {
        let row = try #require(CalendarsWords.row(calendar(isDefault: true)))
        for words in ["Personal", "caldav.example.com", sidecarText("calendar_links_writable"),
                      sidecarText("calendar_links_default")] {
            #expect(row.contains(words))
        }
        let readOnly = try #require(CalendarsWords.row(calendar(calendar: "home", isWritable: false)))
        #expect(readOnly.contains(sidecarText("calendar_links_read_only")))
        #expect(!readOnly.contains("home"))
    }

    @Test func aRowSaysWhatIsWrong() throws {
        let words = [
            SdkSidecarCalendarRejected: "calendar_row_rejected",
            SdkSidecarCalendarNeedsConnection: "calendar_row_connection",
            SdkSidecarCalendarNotReached: "calendar_row_unreached",
        ]
        for (stateId, id) in words {
            let row = try #require(CalendarsWords.row(calendar(stateId: stateId)))
            #expect(row.contains(sidecarText(id)))
        }
        #expect(CalendarsWords.state(SdkSidecarCalendarReached) == nil)
    }

    @Test func onlyOneWithItsOwnPasswordIsSetAgain() {
        #expect(CalendarsWords.canSetAgain(calendar()))
        #expect(CalendarsWords.canSetAgain(calendar(formId: SdkSidecarCalendarFormIcs)))
        #expect(!CalendarsWords.canSetAgain(calendar(formId: SdkSidecarCalendarFormGoogle)))
        #expect(!CalendarsWords.canSetAgain(calendar(formId: SdkSidecarCalendarFormMicrosoft)))
    }

    /// The app password goes on at the provider, and the question says so.
    @Test func removingSaysThatThePasswordStays() {
        #expect(CalendarsWords.removal(calendar()).contains("caldav.example.com"))
        for formId in [SdkSidecarCalendarFormIcs, SdkSidecarCalendarFormGoogle] {
            #expect(CalendarsWords.removal(calendar(formId: formId)) == sidecarText("calendar_remove_note"))
        }
    }

    @Test func aNoticeNamesItsCalendar() throws {
        var screen = CalendarsScreen()
        #expect(CalendarsWords.notice(screen) == nil)
        screen.noticeName = "home"
        for id in [SdkSidecarCalendarNoticeSaved, SdkSidecarCalendarNoticeRemoved, SdkSidecarCalendarNoticeCheck] {
            screen.noticeId = id
            #expect(try #require(CalendarsWords.notice(screen)).contains("home"))
        }
        screen.noticeId = SdkSidecarCalendarNoticeRefused
        screen.noticeErrorId = SdkSidecarCalendarErrorNotAllowed
        #expect(CalendarsWords.notice(screen) == sidecarText("calendar_add_error_not_allowed"))
    }

    // MARK: adding one

    /// Each refusal has words of its own, and a new one of the sdk's has some.
    @Test func everyRefusalHasWords() {
        let ids = [
            SdkSidecarCalendarErrorRejected, SdkSidecarCalendarErrorAddress, SdkSidecarCalendarErrorUnanswered,
            SdkSidecarCalendarErrorTooLarge, SdkSidecarCalendarErrorMaxCount, SdkSidecarCalendarErrorNotAllowed,
            SdkSidecarCalendarErrorConnection, SdkSidecarCalendarErrorGone, SdkSidecarCalendarErrorFailed,
        ]
        let words = ids.compactMap { CalendarsWords.error($0, formId: SdkSidecarCalendarFormCaldav) }
        #expect(Set(words).count == ids.count)
        #expect(CalendarsWords.error("", formId: "") == nil)
        #expect(CalendarsWords.error("something_new", formId: "") == sidecarText("calendar_add_error_failed"))
        #expect(CalendarsWords.error(SdkSidecarCalendarErrorRejected, formId: SdkSidecarCalendarFormIcs)
            == sidecarText("calendar_add_error_rejected_address"))
    }

    @Test func theNameSaysWhatBecomesOfIt() {
        var add = CalendarsScreen.Add()
        add.label = "our-family"
        #expect(CalendarsWords.labelNote(add, typed: "") == sidecarText("calendar_add_name_note"))
        #expect(CalendarsWords.labelNote(add, typed: "our-family ") == sidecarText("calendar_add_name_note"))
        #expect(CalendarsWords.labelNote(add, typed: "Our Family").contains("our-family"))
        add.labelErrorId = SdkSidecarCalendarLabelTaken
        #expect(CalendarsWords.labelNote(add, typed: "Our Family") == sidecarText("calendar_add_name_taken"))
        add.labelErrorId = SdkSidecarCalendarLabelInvalid
        #expect(CalendarsWords.labelNote(add, typed: "?") == sidecarText("calendar_add_name_invalid"))
    }

    @Test func aPasswordsReachIsSaid() {
        let ids = [
            SdkSidecarCalendarReachIcloud, SdkSidecarCalendarReachFastmail, SdkSidecarCalendarReachNextcloud,
            SdkSidecarCalendarReachOther,
        ]
        #expect(Set(ids.compactMap(CalendarsWords.reach)).count == ids.count)
        #expect(CalendarsWords.reach(SdkSidecarCalendarReachNone) == nil)
    }

    @Test func aKeyIsReadInFours() {
        #expect(CalendarsWords.key("abcdef0123") == "abcd ef01 23")
        #expect(CalendarsWords.key("") == "")
    }

    /// The page says that it holds a password, so that its stop takes it away.
    @Test func aHeldPasswordIsKnownToThePage() {
        var screen = CalendarsScreen()
        #expect(!screen.holdsOnceGiven)
        screen.add = .init()
        #expect(!screen.holdsOnceGiven)
        screen.add?.hasSecret = true
        #expect(screen.holdsOnceGiven)
    }

    // MARK: the events

    @Test func eventsStandUnderTheirDays() {
        let days = CalendarsWords.days([event("1"), event("2"), event("3", day: "2026-12-29")])
        #expect(days.map(\.id) == ["2026-12-28", "2026-12-29"])
        #expect(days.map(\.events.count) == [2, 1])
        #expect(CalendarsWords.days([]).isEmpty)
    }

    @Test func aDayIsNamed() throws {
        #expect(CalendarsWords.date("no day") == nil)
        #expect(CalendarsWords.day("no day") == "no day")
        let date = try #require(CalendarsWords.date("2026-12-28"))
        #expect(CalendarsWords.day("2026-12-28").contains(date.formatted(.dateTime.day())))
    }

    @Test func anEventSaysItsTime() throws {
        #expect(CalendarsWords.time(event(isAllDay: true)) == sidecarText("settings_calendar_all_day"))
        #expect(CalendarsWords.time(event(lastDay: "2026-12-30", isAllDay: true)) != sidecarText("settings_calendar_all_day"))
        let start = try #require(CalendarsWords.date("2026-12-28"))
        let clock = start.formatted(date: .omitted, time: .shortened)
        #expect(CalendarsWords.time(event(startsAt: start, endsAt: start)) == clock)
        #expect(!CalendarsWords.time(event(startsAt: start, endsAt: start.addingTimeInterval(3600))).isEmpty)
        #expect(CalendarsWords.time(event()) == "")
    }

    @Test func anEventsRowNamesItsCalendarAmongSeveral() throws {
        let shown = event(isAllDay: true, place: "Harbor", isDeclined: true)
        let row = try #require(CalendarsWords.row(shown, namesCalendar: true))
        for words in ["home", "Harbor", sidecarText("calendar_events_declined")] {
            #expect(row.contains(words))
        }
        #expect(CalendarsWords.row(shown, namesCalendar: false)?.contains("home") == false)
        #expect(CalendarsWords.title(event(title: "")) == sidecarText("calendar_events_untitled"))
        #expect(CalendarsWords.facts(shown).contains { $0.value == "Harbor" })
    }

    @Test func howTheServerWasReachedIsSaidWhereItDiffersOrShows() {
        #expect(CalendarsWords.over(SdkSidecarCalendarOverDevice, isOwn: true)
            == sidecarText("calendar_add_over_is_device"))
        #expect(CalendarsWords.over(SdkSidecarCalendarOverDevice, isOwn: false)
            == sidecarText("calendar_add_over_rule_device"))
        #expect(CalendarsWords.over(SdkSidecarCalendarOverNetwork, isOwn: false) == nil)
        #expect(CalendarsWords.over(SdkSidecarCalendarOverNetwork, isOwn: true)
            == sidecarText("calendar_add_over_rule_network"))
        #expect(CalendarsWords.over("", isOwn: true) == nil)
    }
}
