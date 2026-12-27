//
//  CalendarOfferController.swift
//  URnetwork
//
//  The events that an agent proposed and no linked calendar took, over the
//  sdk's SidecarCalendarOfferViewController (DESIGN-COMPUTE.md 23.11). URnetwork
//  writes into no calendar: Add gives one event to the device's own sheet or
//  calendar app, and the person saves it there.
//

import Foundation
import URnetworkSdk

struct CalendarOfferScreen: SidecarScreenValue {
    /// Its words are the agent's: plain text, whatever is in it.
    struct Event: Identifiable, Equatable {
        let id: String
        /// an SdkSidecarCalendarOffer* state
        var stateId = SdkSidecarCalendarOfferOpen
        var title = ""
        var place = ""
        var notes = ""
        /// its first and last day, "2026-12-29"
        var day = ""
        var lastDay = ""
        var isAllDay = false
        /// nil for whole days
        var startsAt: Date?
        var endsAt: Date?
        /// the zone that it is set in, "" for whole days
        var zone = ""
        /// whom the agent named. Nothing here invites them
        var people: [String] = []
        /// before the start
        var remindMinutes: [Int64] = []
        var isRepeated = false
        /// "daily", "weekly", "monthly" or "yearly", every so many of them, so
        /// many times or until then
        var repeatEvery = ""
        var repeatInterval = 0
        var repeatCount = 0
        var repeatsUntil: Date?
        /// an event sheet that takes only these parts would lose nothing
        var fitsSheet = true
        var canAdd = false
        var canDecline = false
        var canUndo = false
        /// an SdkSidecarCalendarOfferError* or SdkSidecarStaleOffline, "" for none
        var errorId = ""
    }

    /// What Add gave the app to open, once.
    struct File: Identifiable, Equatable {
        let id: Int64
        let eventId: String
        let name: String
        let content: String
    }

    var version: Int64 = 0
    /// of the answers alone: the events are there at once
    var shown = KitShown.loading
    var events: [Event] = []
    var file: File?
}

/// What became of the sheet or the file that the app opened.
enum CalendarOfferEnd {
    /// the person saved it in the event sheet
    case saved
    /// another app has it, which doesn't say whether it is saved
    case opened
    /// the person closed it
    case closed
    /// nothing on this device opens it
    case notOpened
}

final class CalendarOfferController: SidecarScreenController {
    private let offers: SdkSidecarCalendarOfferViewController

    /// `offer` is the row's own.
    init?(_ source: SidecarSource, offer: String) {
        guard let offers = source.sidecar.openCalendarOfferViewController(source.api, offer: offer) else { return nil }
        self.offers = offers
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = offers.add(CalendarOfferChanges(changed))
        return { sub?.close() }
    }

    func start() {
        // the days that an event is on are those of where the person is
        let zone = BurnerZone()
        offers.setTimeZone(zone.name, offsetSeconds: zone.offsetSeconds)
        offers.start()
    }
    func stop() { offers.stop() }
    func close() { offers.close() }

    func read(after held: CalendarOfferScreen?) -> CalendarOfferScreen? {
        sidecarRead(after: held, from: CalendarOfferScreen(), since: offers.getSnapshotSince) { next, snapshot in
            next = CalendarOfferScreen(
                version: snapshot.version,
                shown: KitShown(snapshot.read),
                events: sidecarValues(snapshot.events?.len(), { snapshot.events?.get($0) }, CalendarOfferScreen.Event.init),
                file: snapshot.file.map {
                    .init(id: $0.number, eventId: $0.eventId, name: $0.name, content: $0.content)
                }
            )
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { offers.refresh() }
    func add(_ event: CalendarOfferScreen.Event) { offers.add(event.id) }
    func decline(_ event: CalendarOfferScreen.Event) { offers.decline(event.id) }
    func undo(_ event: CalendarOfferScreen.Event) { offers.undo(event.id) }

    func ended(_ file: CalendarOfferScreen.File, _ end: CalendarOfferEnd) {
        switch end {
        case .saved: offers.fileSaved(file.eventId)
        case .opened: offers.fileOpened(file.eventId)
        case .closed: offers.fileClosed(file.eventId)
        case .notOpened: offers.fileNotOpened(file.eventId)
        }
    }
}

/// The controller's listener, on an sdk thread.
private final class CalendarOfferChanges: NSObject, SdkSidecarCalendarOfferChangeListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func calendarOfferChanged() {
        changed()
    }
}

extension CalendarOfferScreen.Event {
    init(_ event: SdkSidecarCalendarOfferEvent) {
        let minutes = event.remindMinutes
        self.init(
            id: event.id_, stateId: event.stateId, title: event.title, place: event.place, notes: event.notes,
            day: event.day, lastDay: event.lastDay, isAllDay: event.allDay,
            startsAt: event.allDay ? nil : Date(timeIntervalSince1970: Double(event.startMillis) / 1000),
            endsAt: event.allDay ? nil : Date(timeIntervalSince1970: Double(event.endMillis) / 1000),
            zone: event.timeZone, people: event.people.map(sidecarStrings) ?? [],
            remindMinutes: (0..<(minutes?.len() ?? 0)).compactMap { minutes?.get($0) },
            isRepeated: event.repeats, repeatEvery: event.repeatEvery, repeatInterval: event.repeatInterval,
            repeatCount: event.repeatCount, repeatsUntil: sidecarDate(millis: event.repeatUntilMillis),
            fitsSheet: event.fitsSheet, canAdd: event.canAdd, canDecline: event.canDecline, canUndo: event.canUndo,
            errorId: event.errorId
        )
    }

    /// As the Calendars page draws one.
    var shown: CalendarsScreen.Event {
        .init(
            id: id, calendarLabel: "", title: title, day: day, lastDay: lastDay, isAllDay: isAllDay,
            startsAt: startsAt, endsAt: endsAt, isRepeated: isRepeated, place: place, organizer: "", peopleCount: 0,
            notes: notes, isDeclined: false
        )
    }
}

enum CalendarOfferWords {
    /// "Tuesday, December 29 · 9:00 – 10:00 AM · Repeats". An event over
    /// several days has them all.
    static func when(_ event: CalendarOfferScreen.Event) -> String {
        KitRules.facts([
            event.isAllDay && event.day != event.lastDay ? nil : CalendarsWords.day(event.day),
            CalendarsWords.time(event.shown),
            event.isRepeated ? sidecarText("calendar_events_repeats") : nil,
        ]) ?? ""
    }

    static func people(_ event: CalendarOfferScreen.Event) -> String? {
        event.people.isEmpty ? nil : sidecarText(
            "calendar_offer_people", event.people.map { sidecarName($0) }.formatted(.list(type: .and))
        )
    }

    /// What became of it, nil while the person hasn't answered.
    static func state(_ stateId: String) -> String? {
        switch stateId {
        case SdkSidecarCalendarOfferOpened: return sidecarText("calendar_offer_opened")
        case SdkSidecarCalendarOfferAdded: return sidecarText("calendar_offer_added")
        case SdkSidecarCalendarOfferDeclined: return sidecarText("calendar_offer_declined")
        default: return nil
        }
    }

    static func error(_ errorId: String) -> String? {
        switch errorId {
        case "": return nil
        case SdkSidecarCalendarOfferErrorNotOpened: return sidecarText("calendar_offer_not_opened")
        case SdkSidecarStaleOffline: return sidecarText("connected_apps_unconfirmed")
        default: return sidecarText("calendar_offer_failed")
        }
    }
}
