//
//  CalendarOfferView.swift
//  URnetwork
//
//  The card of the events that an agent proposed, each with Add and No.
//

import SwiftUI
import URnetworkSdk

/// It stands in a call's card. `titles` stand until its events are there, and
/// where there is no sidecar to open it.
struct CalendarOfferEvents<Titles: View>: View {
    let offer: String
    @ViewBuilder let titles: () -> Titles

    var body: some View {
        SidecarScreen(isPart: true, open: { CalendarOfferController($0, offer: offer) }) { screen, controller in
            VStack(alignment: .leading, spacing: KitSpace.l) {
                if let screen, !screen.events.isEmpty {
                    ForEach(screen.events) { CalendarOfferEvent(event: $0, controller: controller) }
                    if screen.shown.canRetry {
                        KitButton(
                            action: KitAction(label: String(localized: "Retry")) { controller?.refresh() },
                            weight: .text
                        )
                    }
                } else {
                    titles()
                }
            }
            .background(CalendarOfferHandOver(
                file: screen?.file, event: screen?.events.first { $0.id == screen?.file?.eventId }
            ) { controller?.ended($0, $1) })
        }
        .id(offer)
    }
}

private struct CalendarOfferEvent: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var isWhole = false

    let event: CalendarOfferScreen.Event
    let controller: CalendarOfferController?

    var body: some View {
        let theme = themeManager.currentTheme
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                Text(verbatim: sidecarName(CalendarsWords.title(event.shown)))
                    .font(theme.kitBodyFont)
                    .foregroundColor(theme.textColor)
                Text(verbatim: CalendarOfferWords.when(event))
                    .foregroundColor(theme.textColor)
                if !event.place.isEmpty {
                    Text(verbatim: sidecarName(event.place))
                        .foregroundColor(theme.textMutedColor)
                }
                if !event.notes.isEmpty {
                    Text(verbatim: event.notes)
                        .foregroundColor(theme.textMutedColor)
                        .lineLimit(isWhole ? nil : Self.noteLineCount)
                    if isLong {
                        KitButton(
                            action: KitAction(
                                label: isWhole ? sidecarText("bot_run_show_less") : sidecarText("bot_run_show_more")
                            ) { isWhole.toggle() },
                            weight: .text
                        )
                    }
                }
                if let people = CalendarOfferWords.people(event) {
                    Text(verbatim: people)
                        .foregroundColor(theme.textMutedColor)
                }
            }
            .privacySensitive()
            if let state = CalendarOfferWords.state(event.stateId) {
                Text(verbatim: state)
                    .foregroundColor(theme.textColor)
            }
            if let error = CalendarOfferWords.error(event.errorId) {
                KitNote(text: error, tone: .danger)
            }
            acts
        }
        .font(theme.kitDetailFont)
        .kitOnChange(of: event.stateId) { stateId in
            if let state = CalendarOfferWords.state(stateId) { KitAnnouncement.say(state) }
        }
        .kitOnChange(of: event.errorId) { errorId in
            if let error = CalendarOfferWords.error(errorId) { KitAnnouncement.say(error) }
        }
    }

    private static let noteLineCount = 3
    /// longer than a narrow window has in those lines
    private var isLong: Bool {
        90 < event.notes.count || Self.noteLineCount < event.notes.split(separator: "\n", omittingEmptySubsequences: false).count
    }

    /// Each names its event, for there can be several of them.
    @ViewBuilder
    private var acts: some View {
        if event.canAdd || event.canDecline || event.canUndo {
            HStack(spacing: KitSpace.s) {
                if event.canAdd {
                    KitButton(action: KitAction(
                        label: event.stateId == SdkSidecarCalendarOfferOpened
                            ? sidecarText("calendar_offer_open_again") : sidecarText("add")
                    ) { controller?.add(event) })
                }
                if event.canDecline {
                    KitButton(action: KitAction(label: sidecarText("no")) { controller?.decline(event) })
                }
                if event.canUndo {
                    KitButton(
                        action: KitAction(label: sidecarText("calendar_offer_undo")) { controller?.undo(event) },
                        weight: .text
                    )
                }
            }
            .padding(.top, KitSpace.xs)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(verbatim: sidecarName(CalendarsWords.title(event.shown))))
        }
    }
}
