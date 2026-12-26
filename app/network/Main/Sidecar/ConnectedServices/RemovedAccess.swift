//
//  RemovedAccess.swift
//  URnetwork
//
//  What a removed device may still open at other services (sdk
//  sidecar_connection_replaces.go). Taking a device away ends nothing at Google,
//  at Microsoft or at a calendar's provider, so each account and calendar it
//  held is listed until the person replaced it or says that they saw to it. No
//  text says that an old sign-in ended, unless the service confirmed it.
//

import SwiftUI
import URnetworkSdk

struct RemovedAccess: Identifiable, Equatable {
    /// the connection's or the calendar's own key
    let id: String
    /// an SdkSidecarReplace*, or one that a later sdk has
    var kindId = SdkSidecarReplaceConnection
    /// the person's name for it
    var label = ""
    /// a connection's service, by its id where it has no name
    var serviceName = ""
    var accountName = ""
    /// a calendar's
    var formId = ""
    var host = ""
    var reachId = ""
    /// the removed devices, empty where none of them had a name
    var deviceNames: [String] = []
    var isLostOrStolen = false
    /// one of them held it for certain
    var isHeld = false
    /// the person signed in again since, and the old sign-in may still work
    var isRenewed = false
    /// a calendar that was removed here since
    var isGone = false
    /// it can be signed in to again from this device
    var canReplace = false
    /// Replace ends no old sign-in there: the person removes URnetwork at the
    /// service first
    var keepsOld = false
    /// where they do, "" where that isn't known, also with `keepsOld`
    var pageUrl = ""

    var isConnection: Bool { kindId == SdkSidecarReplaceConnection }

    /// A calendar of a form that this app can tell about.
    var isCalendar: Bool {
        kindId == SdkSidecarReplaceCalendar
            && (formId == SdkSidecarCalendarFormCaldav || formId == SdkSidecarCalendarFormIcs)
    }

    var offersReplace: Bool { isConnection && canReplace }
    var offersSetAgain: Bool { isCalendar && !isGone }
    /// The service's own page, https alone.
    var page: URL? { RemovedAccessWords.page(pageUrl) }

    static func all(_ list: SdkSidecarConnectionReplaceList?) -> [RemovedAccess] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            .init(
                id: $0.key,
                kindId: $0.kindId,
                label: $0.label,
                serviceName: $0.serviceName.isEmpty ? $0.serviceId : $0.serviceName,
                accountName: $0.accountName,
                formId: $0.formId,
                host: $0.host,
                reachId: $0.reachId,
                deviceNames: $0.deviceNames.map(sidecarStrings) ?? [],
                isLostOrStolen: $0.lostOrStolen,
                isHeld: $0.held,
                isRenewed: $0.renewed,
                isGone: $0.gone,
                canReplace: $0.canReplace,
                keepsOld: $0.keepsOld,
                pageUrl: $0.pageUrl
            )
        }
    }
}

enum RemovedAccessWords {
    enum Line: Equatable {
        case text(String)
        /// the removed devices, under their label
        case devices(String)
    }

    /// What the section says in the entries' place; nil while there is nothing
    /// to say. An answer that is missing is never "nothing".
    static func missing(_ shown: KitShown) -> String? {
        switch shown.body {
        case .failed, .unavailable: return sidecarText("removed_access_failed")
        default: return nil
        }
    }

    static func devices(_ entry: RemovedAccess) -> String {
        entry.deviceNames.isEmpty
            ? sidecarText("remote_harnesses_unnamed")
            : entry.deviceNames.map(sidecarName).formatted(.list(type: .and))
    }

    /// Under its name in the list.
    static func row(_ entry: RemovedAccess) -> String? {
        let place = entry.kindId == SdkSidecarReplaceCalendar ? sidecarAddress(entry.host) : sidecarName(entry.serviceName)
        return KitRules.facts([
            place.isEmpty || place == entry.label ? nil : place,
            entry.accountName.isEmpty ? nil : sidecarAddress(entry.accountName),
            devices(entry),
        ])
    }

    /// Its page, in order. One of a kind or a form that this app doesn't know
    /// says whose it was and no more.
    static func lines(_ entry: RemovedAccess) -> [Line] {
        guard entry.isConnection || entry.isCalendar else { return [.devices(devices(entry))] }
        let known: [Line?] = [
            .text(sidecarText(entry.isHeld ? "removed_access_held" : "removed_access_maybe")),
            .devices(devices(entry)),
            entry.isLostOrStolen ? .text(sidecarText("other_device_gone")) : nil,
            entry.isRenewed ? .text(sidecarText("removed_access_renewed")) : nil,
        ]
        return known.compactMap { $0 } + (entry.isConnection ? connection(entry) : calendar(entry)).map(Line.text)
    }

    private static func connection(_ entry: RemovedAccess) -> [String] {
        [replacing(entry)] + (entry.canReplace ? [] : [sidecarText("removed_access_elsewhere")])
    }

    private static func calendar(_ entry: RemovedAccess) -> [String] {
        [
            entry.isGone ? sidecarText("removed_access_gone") : nil,
            entry.formId == SdkSidecarCalendarFormCaldav
                ? CalendarsWords.reach(entry.reachId) : sidecarText("removed_access_calendar_address"),
            entry.isGone ? nil : sidecarText("removed_access_calendar_again"),
        ].compactMap { $0 }
    }

    /// What Replace does, or what the person does before it.
    static func replacing(_ entry: RemovedAccess) -> String {
        sidecarText(entry.keepsOld ? "removed_access_page_first" : "plans_replace_body", sidecarName(entry.serviceName))
    }

    static func page(_ address: String) -> URL? {
        guard let url = URL(string: address), url.scheme?.lowercased() == "https", url.host?.isEmpty == false
        else { return nil }
        return url
    }
}

/// Over the connections: the entries, or that they couldn't be read. Nothing
/// where there are none.
struct RemovedAccessSection: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: ConnectedServicesScreen
    let onOpen: (RemovedAccess) -> Void
    let onRetry: () -> Void

    static func detailId(of entry: RemovedAccess) -> String {
        "removed:" + entry.id
    }

    var body: some View {
        switch screen.removedShown.body {
        case .content:
            KitSection(title: sidecarText("removed_access_title")) {
                KitPlainText(text: sidecarText("removed_access_intro"))
                    .padding(.bottom, KitSpace.s)
                KitRows(rows: screen.removed) { entry in
                    KitRow(
                        title: entry.label,
                        supporting: RemovedAccessWords.row(entry),
                        end: screen.actKey == entry.id ? .busy : .go(),
                        isSelected: Self.detailId(of: entry) == besideId,
                        action: { onOpen(entry) }
                    )
                }
            }
        case .locked, .notAllowed:
            // the connections under it say the same where they can't be read
            if screen.shown.body != screen.removedShown.body {
                KitSection(title: sidecarText("removed_access_title")) {
                    KitRead(
                        shown: screen.removedShown,
                        words: .page(empty: "", failed: sidecarText("removed_access_failed")),
                        isInCard: true,
                        onRetry: onRetry
                    ) {}
                }
            }
        default:
            if let missing = RemovedAccessWords.missing(screen.removedShown) {
                KitSection(title: sidecarText("removed_access_title")) {
                    KitMessage(
                        text: missing,
                        action: screen.removedShown.canRetry
                            ? KitAction(label: String(localized: "Retry"), run: onRetry) : nil,
                        isInCard: true
                    )
                }
            }
        }
    }
}

/// One entry: who may still open what, and what the person can do. Each act is
/// asked first, and none is done by itself.
struct RemovedAccessPage: View {
    @Environment(\.openURL) private var openURL

    let screen: ConnectedServicesScreen
    let entry: RemovedAccess
    let controller: ConnectedServicesController?
    /// Settings > Calendars, where the calendar of that key is set up again
    let onSetAgain: (_ key: String) -> Void

    @State private var confirmation: KitConfirmation?

    private var isIdle: Bool { screen.actId.isEmpty && controller != nil }

    var body: some View {
        KitScreen(title: entry.label) {
            KitOutcome(ConnectedServicesWords.notice(screen))
            ConnectedSignIn(screen: screen, controller: controller)
            ForEach(Array(RemovedAccessWords.lines(entry).enumerated()), id: \.offset) { _, line in
                KitSection {
                    switch line {
                    case .text(let text):
                        KitPlainText(text: text)
                    case .devices(let names):
                        KitGroup {
                            KitFacts(facts: [KitFact(label: sidecarText("removed_access_devices"), value: names)])
                        }
                    }
                }
            }
            if entry.isConnection, let page = entry.page {
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("connections_provider_page"), end: .go(), action: { openURL(page) })
                    }
                }
            }
        }
        .kitFoot { foot }
        .kitConfirmation($confirmation)
    }

    @ViewBuilder
    private var foot: some View {
        if !screen.disclosureId.isEmpty {
            SignInAnswers(controller: controller)
        } else if entry.offersReplace {
            KitButtonPair(secondary: dismiss, primary: replace, isBusy: screen.actKey == entry.id)
        } else if entry.offersSetAgain {
            KitButtonPair(
                secondary: dismiss,
                primary: KitAction(label: sidecarText("calendar_row_set_again"), isEnabled: isIdle) {
                    onSetAgain(entry.id)
                },
                isBusy: screen.actKey == entry.id
            )
        } else {
            KitButton(
                action: dismiss, weight: .secondary, isFullWidth: true, isBusy: screen.actKey == entry.id
            )
        }
    }

    private var replace: KitAction {
        let label = sidecarText("plans_replace")
        return KitAction(label: label, isEnabled: isIdle) {
            confirmation = KitConfirmation(
                title: sidecarText("plans_replace_title", sidecarName(entry.serviceName)),
                message: RemovedAccessWords.replacing(entry),
                action: KitAction(label: label, isDanger: true) { controller?.replace(entry) }
            )
        }
    }

    private var dismiss: KitAction {
        let label = sidecarText("removed_access_dismiss")
        return KitAction(label: label, isEnabled: isIdle) {
            confirmation = KitConfirmation(
                title: sidecarText("removed_access_dismiss_title", sidecarName(entry.label)),
                message: sidecarText("removed_access_dismiss_body"),
                action: KitAction(label: label) { controller?.dismiss(entry) }
            )
        }
    }
}
