//
//  CalendarsController.swift
//  URnetwork
//
//  The calendars as plain values (sdk, sidecar_calendars_view_controller.go).
//

import Foundation
import URnetworkSdk

struct CalendarsScreen: SidecarScreenValue {
    struct Calendar: Identifiable, Equatable {
        let id: String
        /// the person's name for it, which agents use too
        let label: String
        /// its own name and its server, "" where the label says it
        let calendar: String
        let host: String
        /// an SdkSidecarCalendarForm* value
        let formId: String
        let isWritable: Bool
        let isDefault: Bool
        /// an SdkSidecarCalendar* state, "" while it is reached
        let stateId: String
        /// each device reaches it over its own connection
        var isOwnConnection = false
    }

    /// An event. Its words are other people's: plain text, whatever is in it.
    struct Event: Identifiable, Equatable {
        let id: String
        let calendarLabel: String
        let title: String
        /// the day it stands under and the last it goes on to, "2026-12-26"
        let day: String
        let lastDay: String
        let isAllDay: Bool
        /// nil for whole days
        let startsAt: Date?
        let endsAt: Date?
        let isRepeated: Bool
        let place: String
        let organizer: String
        let peopleCount: Int
        let notes: String
        let isDeclined: Bool
    }

    struct Account: Identifiable, Equatable {
        let id: String
        let label: String
        let accountName: String
    }

    /// A calendar that the server has.
    struct Found: Identifiable, Equatable {
        let id: String
        let name: String
        let isWritable: Bool
        let isShared: Bool
    }

    /// The calendar that is being added. It says that a password is held, and
    /// never the password.
    struct Add: Equatable {
        /// an SdkSidecarCalendarStep* value
        var stepId = ""
        var formIds: [String] = []
        var formId = ""
        var isSetAgain = false
        /// whether the person can say how it is reached
        var canChooseConnection = false
        /// over this device's own connection, and not through the network
        var isOwnConnection = false
        /// an SdkSidecarCalendarOver* value: how the check reached the server
        var overId = ""
        var address = ""
        var username = ""
        var hasSecret = false
        var accountsShown = KitShown.loading
        var accounts: [Account] = []
        var accountId = ""
        var canCheck = false
        var isChecking = false
        /// an SdkSidecarCalendarError* value
        var errorId = ""
        var host = ""
        var hosts: [String] = []
        var key = ""
        var found: [Found] = []
        var foundId = ""
        /// an SdkSidecarCalendarReach* value
        var reachId = ""
        var label = ""
        /// an SdkSidecarCalendarLabel* value
        var labelErrorId = ""
        var canBeDefault = false
        var isDefault = false
        var canSave = false
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var calendars: [Calendar] = []
    var canAdd = false
    var add: Add?

    var eventsShown = KitShown.loading
    var events: [Event] = []
    var dayCount = 0
    var canShowLater = false
    var isShowingLater = false
    var isTruncated = false

    /// an SdkSidecarCalendarAct* value, and the calendar it is of
    var actId = ""
    var actKey = ""
    /// an SdkSidecarCalendarNotice* value
    var noticeId = ""
    var noticeName = ""
    var noticeErrorId = ""

    var holdsOnceGiven: Bool { add?.hasSecret == true }
}

final class CalendarsController: SidecarScreenController {
    private let calendars: SdkSidecarCalendarsViewController

    init?(_ source: SidecarSource) {
        guard let calendars = source.sidecar.openCalendarsViewController(source.api) else { return nil }
        self.calendars = calendars
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = calendars.add(Changed(changed))
        return { sub?.close() }
    }

    func start() {
        let zone = BurnerZone()
        calendars.setTimeZone(zone.name, offsetSeconds: zone.offsetSeconds)
        calendars.start()
    }
    func stop() { calendars.stop() }
    func close() { calendars.close() }

    func read(after held: CalendarsScreen?) -> CalendarsScreen? {
        guard let snapshot = calendars.getSnapshotSince(held?.version ?? 0) else { return nil }
        var next = CalendarsScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.canAdd = snapshot.canAdd
        next.calendars = burnerValues(snapshot.calendars?.len()) { index in
            snapshot.calendars?.get(index).map {
                .init(
                    id: $0.key, label: $0.label, calendar: $0.calendar, host: $0.host, formId: $0.formId,
                    isWritable: $0.writable, isDefault: $0.isDefault, stateId: $0.stateId,
                    isOwnConnection: $0.ownConnection
                )
            }
        }
        next.add = snapshot.add.map(Self.add)
        next.eventsShown = KitShown(snapshot.eventsRead)
        next.events = burnerValues(snapshot.events?.len()) { index in
            snapshot.events?.get(index).map(Self.event)
        }
        next.dayCount = snapshot.dayCount
        next.canShowLater = snapshot.canShowLater
        next.isShowingLater = snapshot.showingLater
        next.isTruncated = snapshot.truncated
        next.actId = snapshot.actId
        next.actKey = snapshot.actKey
        next.noticeId = snapshot.noticeId
        next.noticeName = snapshot.noticeName
        next.noticeErrorId = snapshot.noticeErrorId
        return next
    }

    private static func event(_ event: SdkSidecarCalendarEvent) -> CalendarsScreen.Event {
        .init(
            id: event.key, calendarLabel: event.calendarLabel, title: event.title, day: event.day,
            lastDay: event.lastDay, isAllDay: event.allDay,
            startsAt: event.allDay ? nil : Date(timeIntervalSince1970: Double(event.startMillis) / 1000),
            endsAt: event.allDay ? nil : Date(timeIntervalSince1970: Double(event.endMillis) / 1000),
            isRepeated: event.repeats, place: event.place, organizer: event.organizer,
            peopleCount: event.peopleCount, notes: event.notes, isDeclined: event.declined
        )
    }

    private static func add(_ add: SdkSidecarCalendarAdd) -> CalendarsScreen.Add {
        var next = CalendarsScreen.Add()
        next.stepId = add.stepId
        next.formIds = burnerValues(add.formIds?.len()) { add.formIds?.get($0) }
        next.formId = add.formId
        next.isSetAgain = add.isSetAgain
        next.canChooseConnection = add.canChooseConnection
        next.isOwnConnection = add.ownConnection
        next.overId = add.overId
        next.address = add.address
        next.username = add.username
        next.hasSecret = add.hasSecret
        next.accountsShown = KitShown(add.accountsRead)
        next.accounts = burnerValues(add.accounts?.len()) { index in
            add.accounts?.get(index).map { .init(id: $0.key, label: $0.label, accountName: $0.accountName) }
        }
        next.accountId = add.accountKey
        next.canCheck = add.canCheck
        next.isChecking = add.checking
        next.errorId = add.errorId
        next.host = add.host
        next.hosts = burnerValues(add.hosts?.len()) { add.hosts?.get($0) }
        next.key = add.keyHex
        next.found = burnerValues(add.found?.len()) { index in
            add.found?.get(index).map {
                .init(id: $0.key, name: $0.name, isWritable: $0.writable, isShared: $0.isShared)
            }
        }
        next.foundId = add.foundKey
        next.reachId = add.reachId
        next.label = add.label
        next.labelErrorId = add.labelErrorId
        next.canBeDefault = add.canBeDefault
        next.isDefault = add.isDefault
        next.canSave = add.canSave
        return next
    }

    // MARK: what the person does. Each returns at once

    func refresh() { calendars.refresh() }
    func showLater() { calendars.showLater() }
    func dismissNotice() { calendars.dismissNotice() }
    func makeDefault(_ calendar: CalendarsScreen.Calendar) { calendars.setDefault(calendar.id) }
    func remove(_ calendar: CalendarsScreen.Calendar) { calendars.remove(calendar.id) }

    // MARK: adding one

    func openAdd() { calendars.openAdd() }
    func setAgain(_ calendar: CalendarsScreen.Calendar) { calendars.setAgain(calendar.id) }
    func back() { calendars.back() }
    func closeAdd() { calendars.closeAdd() }
    func chooseForm(_ id: String) { calendars.chooseForm(id) }
    /// Lets go of what a check found, and keeps the password.
    func setOwnConnection(_ isOwn: Bool) { calendars.setOwnConnection(isOwn) }
    func choose(_ account: CalendarsScreen.Account) { calendars.chooseAccount(account.id) }

    /// `secret` is nil for the one that is held. Its bytes are overwritten once
    /// the controller has its copy.
    func check(address: String, username: String, secret: PrivateBytes?) {
        calendars.setAddress(address)
        calendars.setUsername(username)
        if let secret {
            defer { secret.clear() }
            calendars.setSecret(secret.data)
        }
        calendars.check()
    }
    func check() { calendars.check() }
    /// The key as the page showed it.
    func confirm(key: String) { calendars.confirmKey(key) }
    func choose(_ found: CalendarsScreen.Found) { calendars.chooseFound(found.id) }
    func setName(_ name: String) { calendars.setName(name) }
    func setAddDefault(_ isDefault: Bool) { calendars.setAddDefault(isDefault) }
    func save() { calendars.save() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarCalendarsViewListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func calendarsViewChanged() { changed() }
}
