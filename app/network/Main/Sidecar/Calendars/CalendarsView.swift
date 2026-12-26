//
//  CalendarsView.swift
//  URnetwork
//
//  Settings > Calendars: the calendars the person's agents may use, adding
//  one, taking one away, and the events of the coming days.
//

import SwiftUI
import URnetworkSdk

struct CalendarsView: View {
    let open: SidecarAccountOpen
    /// the page begins at setting up this one again
    var setAgainKey = ""

    @State private var isSetAgainOpened = false

    var body: some View {
        SidecarScreen(open: CalendarsController.init) { screen, controller in
            CalendarsPage(screen: screen ?? CalendarsScreen(), controller: controller, open: open)
                .onAppear { setAgain(screen, controller) }
                .kitOnChange(of: screen?.version) { _ in setAgain(screen, controller) }
        }
    }

    /// Once: whoever closes it is at the calendars.
    private func setAgain(_ screen: CalendarsScreen?, _ controller: CalendarsController?) {
        guard !isSetAgainOpened, let controller,
              let calendar = screen?.calendars.first(where: { $0.id == setAgainKey }) else { return }
        isSetAgainOpened = true
        controller.setAgain(calendar)
    }
}

private struct CalendarsPage: View {
    let screen: CalendarsScreen
    let controller: CalendarsController?
    let open: SidecarAccountOpen

    @State private var confirmation: KitConfirmation?
    @State private var event: CalendarsScreen.Event?

    private var isIdle: Bool { screen.actId.isEmpty && controller != nil }

    var body: some View {
        KitScreen(title: sidecarText("calendar_links_title")) {
            KitOutcome(CalendarsWords.notice(screen))
            KitPageNote(sidecarText("calendar_add_intro"))
            KitSection(note: isFull ? sidecarText("calendar_add_full") : nil) {
                KitRead(
                    shown: screen.shown,
                    words: .page(
                        empty: sidecarText("calendar_links_empty"),
                        failed: sidecarText("calendar_links_failed"),
                        notAllowed: sidecarText("calendar_links_refused")
                    ),
                    skeletonCount: 2,
                    isInCard: true,
                    onRetry: { controller?.refresh() }
                ) {
                    KitRows(rows: screen.calendars) { calendar in
                        KitRow(
                            title: calendar.label,
                            supporting: CalendarsWords.row(calendar),
                            end: end(calendar),
                            supportingLines: 3
                        )
                    }
                }
            }
            if !screen.calendars.isEmpty {
                CalendarEvents(screen: screen, controller: controller) { event = $0 }
            }
        }
        .kitFoot(isShown: screen.canAdd) {
            KitButton(
                action: KitAction(label: sidecarText("calendar_add"), isEnabled: isIdle) { controller?.openAdd() },
                weight: .primary,
                isFullWidth: true
            )
        }
        .kitConfirmation($confirmation)
        .sidecarSheet(event, id: \.id, onClose: { event = nil }) { event in
            CalendarEventSheet(event: event) { self.event = nil }
        }
        .sidecarSheet(
            screen.add, id: { $0.isSetAgain ? "again" : "add" }, onClose: { controller?.closeAdd() }
        ) { add in
            CalendarAddSheet(
                add: add,
                isSaving: screen.actId == SdkSidecarCalendarActSave,
                controller: controller,
                openConnectedServices: openConnectedServices
            )
        }
    }

    /// There are as many as there can be.
    private var isFull: Bool {
        screen.shown.body == .content && !screen.calendars.isEmpty && !screen.canAdd
    }

    private func openConnectedServices() {
        controller?.closeAdd()
        open(.connectedServices(.home))
    }

    private func end(_ calendar: CalendarsScreen.Calendar) -> KitEnd {
        if !screen.actKey.isEmpty, screen.actKey == calendar.id {
            return .busy
        }
        var actions: [KitAction] = []
        if calendar.stateId == SdkSidecarCalendarNeedsConnection {
            actions.append(KitAction(
                label: sidecarText("settings_connected_services"), isEnabled: isIdle, run: openConnectedServices
            ))
        }
        if CalendarsWords.canSetAgain(calendar) {
            actions.append(KitAction(label: sidecarText("calendar_row_set_again"), isEnabled: isIdle) {
                controller?.setAgain(calendar)
            })
        }
        if calendar.isWritable, !calendar.isDefault {
            actions.append(KitAction(label: sidecarText("calendar_add_default"), isEnabled: isIdle) {
                controller?.makeDefault(calendar)
            })
        }
        actions.append(KitAction(label: String(localized: "Remove"), isDanger: true, isEnabled: isIdle) {
            confirmation = KitConfirmation(
                title: sidecarText("calendar_remove_title", sidecarName(calendar.label)),
                message: CalendarsWords.removal(calendar),
                action: KitAction(label: String(localized: "Remove"), isDanger: true) {
                    controller?.remove(calendar)
                }
            )
        })
        return .menu(actions, label: calendar.label)
    }
}

/// The events of the coming days, each day under its name.
private struct CalendarEvents: View {
    let screen: CalendarsScreen
    let controller: CalendarsController?
    let onOpen: (CalendarsScreen.Event) -> Void

    private var isEmpty: Bool { screen.events.isEmpty }

    var body: some View {
        KitSection(title: sidecarText("calendar_events_title")) {
            KitRead(
                shown: screen.eventsShown,
                words: .page(
                    empty: sidecarText("calendar_events_empty", screen.dayCount),
                    failed: sidecarText("calendar_events_failed"),
                    unavailable: sidecarText("calendar_events_unavailable")
                ),
                skeletonCount: 3,
                isInCard: true,
                onRetry: { controller?.refresh() }
            ) {
                // the days follow as sections of their own
                if isEmpty {
                    KitMessage(text: sidecarText("calendar_events_empty", screen.dayCount), isInCard: true)
                }
            }
        }
        if screen.eventsShown.body == .content {
            ForEach(CalendarsWords.days(screen.events)) { day in
                KitSection(title: CalendarsWords.day(day.id)) {
                    KitRows(rows: day.events) { event in
                        KitRow(
                            title: CalendarsWords.title(event),
                            supporting: CalendarsWords.row(event, namesCalendar: 1 < screen.calendars.count),
                            end: .go(),
                            action: { onOpen(event) }
                        )
                    }
                }
            }
            if screen.isTruncated {
                KitPageNote(sidecarText("calendar_events_truncated"))
            }
        }
        if screen.canShowLater || screen.isShowingLater {
            KitSection {
                KitButton(
                    action: KitAction(label: sidecarText("calendar_events_later")) { controller?.showLater() },
                    isFullWidth: true,
                    isBusy: screen.isShowingLater
                )
            }
        }
        // here an event is only read
        KitPageNote(sidecarText("calendar_events_change_note"))
    }
}

/// One event, as text alone: whoever sent the invitation wrote it.
private struct CalendarEventSheet: View {
    let event: CalendarsScreen.Event
    let onClose: () -> Void

    var body: some View {
        KitSheet(heading: CalendarsWords.title(event)) {
            KitSection {
                KitGroup { KitFacts(facts: CalendarsWords.facts(event)) }
            }
            if !event.notes.isEmpty {
                KitSection(title: sidecarText("settings_calendar_description")) {
                    KitCode(text: event.notes, isWords: true)
                }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Done"), run: onClose), isFullWidth: true)
        }
        .presentationDetents([.medium, .large])
    }
}
