//
//  ConnectedServicesView.swift
//  URnetwork
//
//  Settings > Connected services: the accounts the person's agents may use,
//  connecting one, and ending one.
//

import SwiftUI
import URnetworkSdk

struct ConnectedServicesView: View {
    /// what an agent asked for, nil for a page that the person opened
    let asked: AskedService?
    /// sets the calendar of that key up again, in Calendars
    let onSetAgain: (_ key: String) -> Void

    /// the connection that an agent wants more of, "" once another was opened
    /// or the person went back
    @State private var askedLabel: String

    init(asked: AskedService?, onSetAgain: @escaping (_ key: String) -> Void) {
        self.asked = asked
        self.onSetAgain = onSetAgain
        _askedLabel = State(initialValue: asked?.connection ?? "")
    }

    var body: some View {
        SidecarDetailScreen(
            open: { ConnectedServicesController($0, asked: asked) },
            // a service to connect, else the connection the page opened
            detailId: { screen, openKey in
                screen.service.map { ConnectedServicesList.detailId(ofService: $0.id) }
                    ?? openKey.flatMap { key in
                        screen.rows.rows.contains { $0.id == key }
                            || screen.removed.contains { RemovedAccessSection.detailId(of: $0) == key } ? key : nil
                    }
                    ?? screen.connection(askedAs: askedLabel)?.id
            },
            onCloseDetail: { controller in
                askedLabel = ""
                controller.cancelSignIn()
                controller.closeService()
            }
        ) { screen, controller, open in
            // the sign-in of what was open beside them ends with it
            ConnectedServicesList(
                screen: screen ?? ConnectedServicesScreen(),
                controller: controller,
                openConnection: { connection in
                    controller?.cancelSignIn()
                    controller?.closeService()
                    askedLabel = ""
                    open(connection.id)
                },
                openRemoved: { entry in
                    controller?.cancelSignIn()
                    controller?.closeService()
                    askedLabel = ""
                    open(RemovedAccessSection.detailId(of: entry))
                },
                openService: { service in
                    askedLabel = ""
                    controller?.cancelSignIn()
                    open(nil)
                    controller?.chooseService(service)
                }
            )
        } detail: { screen, openKey, controller in
            if let service = screen.service {
                ConnectServicePage(screen: screen, service: service, controller: controller)
            } else if let connection = screen.rows.rows.first(where: { $0.id == openKey })
                ?? (openKey == nil ? screen.connection(askedAs: askedLabel) : nil) {
                ConnectionPage(screen: screen, connection: connection, controller: controller)
            } else if let entry = screen.removed.first(where: { RemovedAccessSection.detailId(of: $0) == openKey }) {
                RemovedAccessPage(screen: screen, entry: entry, controller: controller, onSetAgain: onSetAgain)
            }
        }
    }
}

private struct ConnectedServicesList: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.sidecarBesideId) private var besideId

    let screen: ConnectedServicesScreen
    let controller: ConnectedServicesController?
    let openConnection: (ConnectedServicesScreen.Connection) -> Void
    let openRemoved: (RemovedAccess) -> Void
    let openService: (ConnectedServicesScreen.Service) -> Void

    static func detailId(ofService id: String) -> String {
        "service:" + id
    }

    var body: some View {
        let words = KitReadWords.page(
            empty: sidecarText("connections_none"),
            failed: sidecarText("connections_failed")
        )
        KitWindowList(
            rows: screen.rows,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() }
        ) { connection in
            KitRow(
                title: connection.label,
                supporting: KitRules.facts([
                    connection.serviceName == connection.label ? nil : connection.serviceName,
                    connection.accountName,
                ]),
                end: end(connection),
                isSelected: connection.id == besideId,
                action: { openConnection(connection) }
            )
        } head: {
            // what is open beside the list says it there
            KitOutcome(besideId == nil ? ConnectedServicesWords.notice(screen) : nil)
            if screen.ending == nil, let url = URL(string: screen.pageUrl), !screen.pageUrl.isEmpty {
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("connections_provider_page"), end: .go(), action: { openURL(url) })
                    }
                }
            }
            RemovedAccessSection(screen: screen, onOpen: openRemoved, onRetry: { controller?.refresh() })
            // connecting comes first where there is nothing connected
            if screen.shown.body == .content || screen.shown.body == .empty {
                services
            }
            KitRead(shown: screen.shown, words: words, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("settings_connected_services"))
    }

    private var services: some View {
        KitSection(title: sidecarText("connections_connect_title")) {
            if !screen.canConnect {
                KitNote(text: sidecarText("connections_no_browser"))
            } else {
                KitRead(
                    shown: screen.servicesShown,
                    words: .page(
                        empty: sidecarText("connections_no_services"),
                        failed: sidecarText("connections_services_failed")
                    ),
                    isInCard: true,
                    onRetry: { controller?.refresh() }
                ) {
                    KitRows(rows: screen.services) { service in
                        KitRow(
                            title: service.name,
                            supporting: service.summary.isEmpty ? nil : service.summary,
                            end: .go(),
                            isSelected: Self.detailId(ofService: service.id) == besideId,
                            action: { openService(service) }
                        )
                    }
                }
            }
        }
    }

    private func end(_ connection: ConnectedServicesScreen.Connection) -> KitEnd {
        if screen.actKey == connection.id {
            return .busy
        }
        switch connection.stateId {
        case SdkSidecarConnectionActive: return .go()
        case SdkSidecarConnectionElsewhere: return .chip(sidecarText("connections_elsewhere"))
        case SdkSidecarConnectionSuspended: return .chip(sidecarText("connections_suspended"), .caution)
        default: return .chip(sidecarText("connections_rejected"), .caution)
        }
    }
}

/// One connection: what an agent may do with it, and ending it.
private struct ConnectionPage: View {
    let screen: ConnectedServicesScreen
    let connection: ConnectedServicesScreen.Connection
    let controller: ConnectedServicesController?

    private var isIdle: Bool { screen.actId.isEmpty && controller != nil }

    var body: some View {
        KitScreen(title: connection.label) {
            KitOutcome(ConnectedServicesWords.notice(screen))
            ConnectedSignIn(screen: screen, controller: controller)
            KitPageNote(state)
            KitSection {
                KitGroup { KitFacts(facts: facts) }
            }
            if !connection.features.isEmpty {
                KitSection(title: sidecarText("connections_features")) {
                    KitRows(rows: connection.features) { feature in
                        KitRow(title: feature.words, end: end(feature), isWhole: true)
                    }
                }
            }
        }
        .kitFoot { foot }
        .sidecarSheet(
            screen.ending,
            id: \.key,
            onClose: { controller?.keepConnection() }
        ) { ending in
            SidecarQuestion(
                title: sidecarText("connections_disconnect_title", sidecarName(ending.label)),
                message: ConnectedServicesWords.ending(ending),
                confirm: KitAction(
                    label: ending.isNotRevoked
                        ? sidecarText("connections_remove_anyway")
                        : String(localized: "Disconnect"),
                    isDanger: true,
                    isEnabled: ending.version != 0 && !ending.isFailed
                ) { controller?.disconnect(ending) },
                isBusy: screen.actId == SdkSidecarConnectionActDisconnect || (ending.version == 0 && !ending.isFailed),
                onCancel: { controller?.keepConnection() }
            )
        }
    }

    @ViewBuilder
    private var foot: some View {
        let disconnect = KitAction(label: String(localized: "Disconnect"), isDanger: true, isEnabled: isIdle) {
            controller?.askDisconnect(connection)
        }
        if !screen.disclosureId.isEmpty {
            SignInAnswers(controller: controller)
        } else if let signIn, screen.canConnect {
            KitButtonPair(secondary: disconnect, primary: signIn, isBusy: screen.actKey == connection.id)
        } else {
            KitButton(action: disconnect, weight: .secondary, isFullWidth: true)
        }
    }

    private var signIn: KitAction? {
        switch connection.stateId {
        case SdkSidecarConnectionRejected:
            return KitAction(label: String(localized: "Reconnect"), isEnabled: isIdle) { controller?.reconnect(connection) }
        case SdkSidecarConnectionElsewhere:
            return KitAction(label: sidecarText("connections_use_here"), isEnabled: isIdle) { controller?.useHere(connection) }
        default:
            return nil
        }
    }

    private var state: String? {
        switch connection.stateId {
        case SdkSidecarConnectionRejected: return sidecarText("connections_rejected_detail")
        case SdkSidecarConnectionSuspended: return sidecarText("connections_suspended_detail")
        case SdkSidecarConnectionElsewhere: return sidecarText("connections_elsewhere_detail")
        default: return nil
        }
    }

    private var facts: [KitFact] {
        var facts = [KitFact(label: sidecarText("connections_service"), value: connection.serviceName)]
        if !connection.accountName.isEmpty {
            facts.append(KitFact(label: String(localized: "Account"), value: sidecarAddress(connection.accountName)))
        }
        if let at = connection.connectedAt {
            facts.append(KitFact(label: String(localized: "Connected"), value: sidecarWhen(at)))
        }
        if connection.isDirect {
            facts.append(KitFact(label: String(localized: "Network"), value: sidecarText("connections_direct")))
        }
        return facts
    }

    private func end(_ feature: ConnectedServicesScreen.Feature) -> KitEnd {
        if feature.canAdd && screen.canConnect {
            return .act(KitAction(label: sidecarText("add"), isEnabled: isIdle) {
                controller?.addFeature(feature, to: connection)
            })
        }
        return .value(feature.isOn ? String(localized: "On") : String(localized: "Off"))
    }
}

/// A service to connect: what an agent may do with it is the person's choice,
/// none at first.
private struct ConnectServicePage: View {
    let screen: ConnectedServicesScreen
    let service: ConnectedServicesScreen.Service
    let controller: ConnectedServicesController?

    var body: some View {
        let isConnecting = screen.actId == SdkSidecarConnectionActConnect
        KitScreen(title: service.name) {
            KitOutcome(ConnectedServicesWords.notice(screen))
            ConnectedSignIn(screen: screen, controller: controller)
            KitPageNote(service.summary)
            KitSection(title: sidecarText("connections_features")) {
                KitRows(rows: service.features) { feature in
                    KitRow(
                        title: feature.words,
                        end: .toggle(isOn: feature.isOn) { controller?.setFeature(feature, isOn: $0) },
                        isEnabled: !isConnecting && controller != nil,
                        isWhole: true
                    )
                }
            }
        }
        .kitFoot {
            if screen.disclosureId.isEmpty {
                KitButton(
                    action: KitAction(
                        label: String(localized: "Connect"),
                        isEnabled: service.features.contains { $0.isOn } && controller != nil
                    ) { controller?.connect(service) },
                    weight: .primary,
                    isFullWidth: true,
                    isBusy: isConnecting
                )
            } else {
                SignInAnswers(controller: controller)
            }
        }
    }
}

/// What the service sees is read before the browser opens, and where the
/// person's own browser has the page, that it waits for them there.
struct ConnectedSignIn: View {
    let screen: ConnectedServicesScreen
    let controller: ConnectedServicesController?

    @State private var isReadingDisclosures = false

    var body: some View {
        // a sheet and not a pushed page, which would end the sign-in that waits
        Group {
            if !screen.disclosureId.isEmpty {
                KitSection {
                    KitAttention(
                        title: sidecarText("connections_read_first"),
                        message: sidecarText("connections_read_first_body"),
                        actions: [KitAction(label: sidecarText("settings_auto_approval_review")) {
                            isReadingDisclosures = true
                        }]
                    )
                }
            } else if screen.signInPageId != SdkSidecarSignInPageNone {
                KitSection {
                    KitAttention(
                        title: sidecarText("sign_in_finish_in_browser"),
                        actions: [
                            KitAction(label: String(localized: "Cancel")) { controller?.cancelSignIn() },
                            KitAction(label: sidecarText("sign_in_open_page_again")) { controller?.openSignInPageAgain() },
                        ]
                    )
                }
            }
        }
        .signedInSheet(isPresented: $isReadingDisclosures) {
            DisclosuresSheet()
        }
    }
}

struct SignInAnswers: View {
    let controller: ConnectedServicesController?

    var body: some View {
        KitButtonPair(
            secondary: KitAction(label: String(localized: "Cancel")) { controller?.cancelSignIn() },
            primary: KitAction(label: String(localized: "Continue")) { controller?.continueSignIn() }
        )
    }
}

enum ConnectedServicesWords {
    /// How the last act went; nil for nothing to say.
    static func notice(_ screen: ConnectedServicesScreen) -> String? {
        let name = sidecarName(screen.noticeName)
        switch screen.noticeId {
        case SdkSidecarConnectionNoticeNone: return nil
        case SdkSidecarConnectionNoticeConnected: return sidecarText("connections_connected", name)
        case SdkSidecarConnectionNoticeFeaturesOff: return sidecarText("connections_features_off", name)
        case SdkSidecarConnectionNoticeDisconnected: return sidecarText("connections_disconnected", name)
        case SdkSidecarConnectionNoticeCheck: return sidecarText("connections_check")
        case SdkSidecarConnectionNoticeReplaced: return sidecarText("removed_access_replaced", name)
        case SdkSidecarConnectionNoticeReplacedOldStands: return sidecarText("removed_access_replaced_old_stands", name)
        case SdkSidecarConnectionNoticeReplaceUnfinished:
            // why comes under it, and nothing where the person left the sign-in
            return [
                sidecarText("removed_access_replace_unfinished", name),
                screen.noticeErrorId.isEmpty ? nil : refusal(screen),
            ].compactMap { $0 }.joined(separator: "\n")
        default: return refusal(screen)
        }
    }

    private static func refusal(_ screen: ConnectedServicesScreen) -> String {
        switch screen.noticeErrorId {
        case SdkSidecarConnectionErrorNotRevoked: return sidecarText("removed_access_not_ended")
        case SdkSidecarConnectionErrorReplaced: return sidecarText("sign_in_replaced")
        case SdkSidecarConnectionErrorExpired: return sidecarText("connections_expired")
        case SdkSidecarConnectionErrorMaxCount: return sidecarText("connections_max")
        case SdkSidecarConnectionErrorChanged: return sidecarText("connections_changed")
        case SdkSidecarConnectionErrorNoBrowser: return sidecarText("connections_no_browser")
        default: return screen.noticeText.isEmpty ? sidecarText("connections_refused") : screen.noticeText
        }
    }

    static func ending(_ ending: ConnectedServicesScreen.Ending) -> String {
        if ending.isFailed {
            return sidecarText("connections_ending_failed")
        }
        if ending.isNotRevoked {
            return sidecarText("connections_not_revoked")
        }
        guard !ending.calendarNames.isEmpty else {
            return sidecarText("connections_disconnect_body")
        }
        let names = ending.calendarNames.map(sidecarName).formatted(.list(type: .and))
        return sidecarText("connections_disconnect_body") + " " + sidecarText("connections_calendars_go", names)
    }
}
