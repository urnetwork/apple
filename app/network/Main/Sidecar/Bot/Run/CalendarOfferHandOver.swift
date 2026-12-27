//
//  CalendarOfferHandOver.swift
//  URnetwork
//
//  Opens an event that the person pressed Add on: in the system's event sheet,
//  which they save it from, or as a file in another app. Nobody is invited, and
//  nothing is written into a calendar without them.
//

import SwiftUI
import URnetworkSdk

/// The one copy that another app reads. The one before it goes first.
enum CalendarOfferFile {
    static func write(_ file: CalendarOfferScreen.File) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("calendar-offer", isDirectory: true)
        // the name is the sdk's, and only its last part is used
        let url = folder.appendingPathComponent((file.name as NSString).lastPathComponent)
        do {
            clear()
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            try Data(file.content.utf8).write(to: url, options: .withoutOverwriting)
            return url
        } catch {
            clear()
            return nil
        }
    }

    static func clear() {
        try? FileManager.default.removeItem(
            at: FileManager.default.temporaryDirectory.appendingPathComponent("calendar-offer", isDirectory: true)
        )
    }
}

#if os(iOS)
import EventKit
import EventKitUI
import UIKit

struct CalendarOfferHandOver: UIViewRepresentable {
    let file: CalendarOfferScreen.File?
    let event: CalendarOfferScreen.Event?
    let onEnd: (CalendarOfferScreen.File, CalendarOfferEnd) -> Void

    func makeUIView(context: Context) -> UIView { UIView() }

    /// Once for each file: another controller begins to count anew, and has
    /// none at first.
    func updateUIView(_ view: UIView, context: Context) {
        guard let file, let event else {
            context.coordinator.openedId = nil
            return
        }
        guard context.coordinator.openedId != file.id else { return }
        context.coordinator.openedId = file.id
        let onEnd = onEnd
        DispatchQueue.main.async {
            CalendarOfferPresenter.open(file, event, from: view) { onEnd(file, $0) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var openedId: Int64?
    }
}

/// What is open now. The sheet and the menu hold their delegate weakly, and the
/// row that opened them may be gone before they are.
@MainActor
private final class CalendarOfferPresenter: NSObject {
    private static var current: CalendarOfferPresenter?

    private let onEnd: (CalendarOfferEnd) -> Void
    private var menu: UIDocumentInteractionController?
    private var isSent = false

    private init(onEnd: @escaping (CalendarOfferEnd) -> Void) {
        self.onEnd = onEnd
    }

    static func open(
        _ file: CalendarOfferScreen.File, _ event: CalendarOfferScreen.Event, from view: UIView,
        onEnd: @escaping (CalendarOfferEnd) -> Void
    ) {
        guard current == nil else { return onEnd(.closed) }
        let presenter = CalendarOfferPresenter(onEnd: onEnd)
        current = presenter
        let store = EKEventStore()
        guard let filled = CalendarOfferSheet.event(event, in: store) else {
            return presenter.openMenu(file, from: view)
        }
        if #available(iOS 17, *) {
            // it runs in the system's own process, and reads no calendar for the app
            presenter.openSheet(filled, store, file, from: view)
        } else {
            store.requestAccess(to: .event) { isAllowed, _ in
                DispatchQueue.main.async {
                    if isAllowed {
                        presenter.openSheet(filled, store, file, from: view)
                    } else {
                        presenter.openMenu(file, from: view)
                    }
                }
            }
        }
    }

    private func openSheet(_ event: EKEvent, _ store: EKEventStore, _ file: CalendarOfferScreen.File, from view: UIView) {
        guard let over = Self.front(of: view) else { return end(.closed) }
        let sheet = EKEventEditViewController()
        sheet.eventStore = store
        sheet.event = event
        sheet.editViewDelegate = self
        over.present(sheet, animated: true)
    }

    private func openMenu(_ file: CalendarOfferScreen.File, from view: UIView) {
        guard view.window != nil, let url = CalendarOfferFile.write(file) else { return end(.closed) }
        let menu = UIDocumentInteractionController(url: url)
        menu.delegate = self
        self.menu = menu
        if !menu.presentOpenInMenu(from: view.bounds, in: view, animated: true) {
            end(.notOpened)
        }
    }

    private static func front(of view: UIView) -> UIViewController? {
        var front = view.window?.rootViewController
        while let next = front?.presentedViewController, !next.isBeingDismissed {
            front = next
        }
        return front
    }

    private func end(_ end: CalendarOfferEnd) {
        guard Self.current === self else { return }
        Self.current = nil
        // an app that took it reads the copy on its own time
        if !isSent { CalendarOfferFile.clear() }
        onEnd(end)
    }
}

extension CalendarOfferPresenter: EKEventEditViewDelegate {
    func eventEditViewController(
        _ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction
    ) {
        controller.dismiss(animated: true)
        end(action == .saved ? .saved : .closed)
    }
}

extension CalendarOfferPresenter: UIDocumentInteractionControllerDelegate {
    func documentInteractionController(
        _ controller: UIDocumentInteractionController, willBeginSendingToApplication application: String?
    ) {
        isSent = true
        end(.opened)
    }

    /// It comes for an app that was picked too, before that app has it.
    func documentInteractionControllerDidDismissOpenInMenu(_ controller: UIDocumentInteractionController) {
        DispatchQueue.main.async { self.end(.closed) }
    }
}

/// The event as the system's sheet takes it.
enum CalendarOfferSheet {
    /// Nil where the sheet would lose some of it: then the file is opened. The
    /// people whom the agent named are not in it.
    static func event(_ event: CalendarOfferScreen.Event, in store: EKEventStore) -> EKEvent? {
        guard event.fitsSheet, let start = start(event), let end = end(event) else { return nil }
        let filled = EKEvent(eventStore: store)
        filled.title = event.title
        filled.location = event.place.isEmpty ? nil : event.place
        filled.notes = event.notes.isEmpty ? nil : event.notes
        filled.isAllDay = event.isAllDay
        filled.startDate = start
        filled.endDate = end
        if !event.isAllDay, let zone = TimeZone(identifier: event.zone) {
            filled.timeZone = zone
        }
        if event.isRepeated {
            guard let rule = rule(event) else { return nil }
            filled.recurrenceRules = [rule]
        }
        for minutes in event.remindMinutes {
            filled.addAlarm(EKAlarm(relativeOffset: -60 * Double(minutes)))
        }
        return filled
    }

    /// Whole days are days and no moments: any time on them says which.
    private static func start(_ event: CalendarOfferScreen.Event) -> Date? {
        event.isAllDay ? CalendarsWords.date(event.day) : event.startsAt
    }

    private static func end(_ event: CalendarOfferScreen.Event) -> Date? {
        event.isAllDay ? CalendarsWords.date(event.lastDay) : event.endsAt
    }

    private static func rule(_ event: CalendarOfferScreen.Event) -> EKRecurrenceRule? {
        let every: EKRecurrenceFrequency
        switch event.repeatEvery {
        case "daily": every = .daily
        case "weekly": every = .weekly
        case "monthly": every = .monthly
        case "yearly": every = .yearly
        default: return nil
        }
        let end = 0 < event.repeatCount
            ? EKRecurrenceEnd(occurrenceCount: event.repeatCount) : event.repeatsUntil.map(EKRecurrenceEnd.init(end:))
        return EKRecurrenceRule(recurrenceWith: every, interval: max(1, event.repeatInterval), end: end)
    }
}

#elseif os(macOS)
import AppKit

struct CalendarOfferHandOver: View {
    let file: CalendarOfferScreen.File?
    let event: CalendarOfferScreen.Event?
    let onEnd: (CalendarOfferScreen.File, CalendarOfferEnd) -> Void

    var body: some View {
        Color.clear
            .kitOnChange(of: file) { file in
                guard let file else { return }
                let url = CalendarOfferFile.write(file)
                onEnd(file, url.map { NSWorkspace.shared.open($0) } == true ? .opened : .notOpened)
            }
    }
}
#endif
