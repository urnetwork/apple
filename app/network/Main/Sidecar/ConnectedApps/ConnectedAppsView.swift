//
//  ConnectedAppsView.swift
//  URnetwork
//
//  Account > Connected apps (DESIGN-UI A5): the sites the person signed in to
//  with URnetwork, those the data balance pays for first, and taking a payment
//  or a sign-in back.
//

import SwiftUI
import URnetworkSdk

struct ConnectedAppsView: View {
    let open: SidecarAccountOpen

    var body: some View {
        SidecarDetailScreen(
            on: .signIn(ConnectedAppsController.init),
            detailId: { $0.site?.id },
            onCloseDetail: { $0.closeSite() }
        ) { screen, controller in
            ConnectedAppsList(screen: screen ?? ConnectedAppsScreen(), controller: controller, open: open)
                // what the person typed is of one controller
                .id(controller.map { ObjectIdentifier($0) })
        } detail: { screen, controller in
            if let site = screen.site {
                ConnectedSitePage(site: site, change: screen.change, controller: controller)
            }
        }
    }
}

private struct ConnectedAppsList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: ConnectedAppsScreen
    let controller: ConnectedAppsController?
    let open: SidecarAccountOpen

    @State private var query = ""

    var body: some View {
        let words = KitReadWords.page(
            empty: sidecarText("connected_apps_empty"),
            failed: sidecarText("connected_apps_failed"),
            unavailable: ConnectedAppsWords.unavailable(screen.shown.errorId)
        )
        KitWindowList(
            rows: screen.rows,
            newest: .first,
            failed: words.failed,
            group: { ConnectedAppsWords.section($0.sectionId) },
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { site in
            KitRow(
                title: sidecarAddress(site.address),
                supporting: KitRules.facts([ConnectedAppsWords.signedIn(site), site.deviceName]),
                end: .go(),
                isSelected: site.id == besideId,
                action: { controller?.open(site) }
            )
        } head: {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("applications_title"),
                        supporting: sidecarText("applications_line"),
                        end: .go(),
                        isWhole: true,
                        action: { open(.connectedApps(.applications)) }
                    )
                }
            }
            if screen.hasSearch {
                KitSection {
                    KitSearch(text: $query, label: sidecarText("connected_apps_search"))
                }
            }
            KitRead(shown: screen.shown, words: words, skeletonCount: 4, onRetry: { controller?.refresh() }) {
                if screen.rows.rows.isEmpty, !screen.query.isEmpty {
                    KitPageNote(sidecarText("amp_none_found", screen.query))
                }
            }
            .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("account_connected_apps"))
        .onChange(of: query) { controller?.search($0) }
        // a site that was forgotten takes its page with it
        .onChange(of: screen.isSiteGone) { isGone in
            if isGone {
                controller?.closeSite()
            }
        }
    }
}

/// One site: what it may charge and what it used, and taking back either its
/// payment or its sign-in.
private struct ConnectedSitePage: View {
    let site: ConnectedAppsScreen.Site
    let change: ConnectedAppsScreen.Change?
    let controller: ConnectedAppsController?

    /// One that was done after the person left its page is still there, and
    /// stands in nobody's way.
    private var isIdle: Bool { openChange == nil && controller != nil }

    var body: some View {
        KitScreen(title: sidecarAddress(site.address)) {
            KitSection {
                KitGroup {
                    KitRow(
                        title: ConnectedAppsWords.signedIn(site) ?? sidecarText("connected_apps_sign_in_only"),
                        supporting: site.deviceName.isEmpty ? nil : site.deviceName,
                        isWhole: true
                    )
                    if let payment = ConnectedAppsWords.payment(site) {
                        KitRow(title: sidecarText("connected_apps_paying"), supporting: payment, isWhole: true)
                    }
                }
            }
            if site.canRevoke || site.canForget {
                KitSection {
                    KitGroup {
                        if site.canRevoke {
                            KitRow(
                                title: sidecarText("connected_apps_revoke"),
                                supporting: sidecarText("connected_apps_revoke_effect"),
                                isEnabled: isIdle,
                                isWhole: true,
                                action: { controller?.askRevoke() }
                            )
                        }
                        if site.canForget {
                            KitRow(
                                title: sidecarText("connected_apps_forget"),
                                supporting: sidecarText("connected_apps_forget_effect"),
                                isEnabled: isIdle,
                                isWhole: true,
                                action: { controller?.askForget() }
                            )
                        }
                    }
                }
            }
        }
        .sidecarSheet(
            openChange,
            // one that could not be confirmed is said, also over a question
            // the person put away while it was being sent
            id: { "\($0.id) \($0.stateId == SdkSidecarConnectedAppsUnconfirmed)" },
            onClose: {
                if let change {
                    controller?.close(change)
                }
            }
        ) { change in
            ConnectedAppsQuestion(change: change, controller: controller)
        }
        .onChange(of: change?.stateId) { stateId in
            if stateId == SdkSidecarConnectedAppsDone, let change {
                controller?.close(change)
            }
        }
    }

    /// What is asked, sent or not confirmed. One that is done needs no word:
    /// the page shows what it did.
    private var openChange: ConnectedAppsScreen.Change? {
        change?.stateId == SdkSidecarConnectedAppsDone ? nil : change
    }
}

private struct ConnectedAppsQuestion: View {
    let change: ConnectedAppsScreen.Change
    let controller: ConnectedAppsController?

    var body: some View {
        if change.stateId == SdkSidecarConnectedAppsUnconfirmed {
            KitSheet(heading: sidecarAddress(change.address)) {
                KitSection {
                    KitPlainText(text: sidecarText("connected_apps_unconfirmed"))
                }
            } foot: {
                KitButton(
                    action: KitAction(label: String(localized: "Done")) { controller?.close(change) },
                    weight: .primary,
                    isFullWidth: true
                )
            }
            .presentationDetents([.medium, .large])
        } else {
            SidecarQuestion(
                title: sidecarAddress(change.address),
                message: sidecarText(
                    change.isRevoke ? "connected_apps_revoke_effect" : "connected_apps_forget_effect"
                ),
                confirm: KitAction(
                    label: sidecarText(change.isRevoke ? "connected_apps_revoke" : "connected_apps_forget"),
                    isDanger: true
                ) { controller?.confirm(change) },
                isBusy: change.stateId == SdkSidecarConnectedAppsWorking,
                onCancel: { controller?.close(change) }
            )
            .interactiveDismissDisabled(change.stateId == SdkSidecarConnectedAppsWorking)
        }
    }
}

private enum ConnectedAppsWords {
    static func section(_ id: String) -> String {
        id == SdkSidecarConnectedAppsPaying
            ? sidecarText("connected_apps_paying")
            : sidecarText("connected_apps_sign_in_only")
    }

    /// Why the sites aren't shown, nil where the page's own words say it.
    static func unavailable(_ errorId: String) -> String? {
        switch errorId {
        case SdkSidecarConnectedAppsWrongNetwork: return sidecarText("connected_apps_wrong_network")
        case SdkSidecarConnectedAppsSignedOut: return sidecarText("team_standing")
        default: return nil
        }
    }

    /// The day, as in Sessions: these words are translated for a date, and
    /// some languages can't take "1 hr. ago" in its place.
    static func signedIn(_ site: ConnectedAppsScreen.Site) -> String? {
        site.signedInAt.map { at in
            let day = at.formatted(date: .abbreviated, time: .omitted)
            return String(localized: "Signed in \(day)")
        }
    }

    /// What the site may charge and what it used, which a person decides on;
    /// nil for one that never charged.
    static func payment(_ site: ConnectedAppsScreen.Site) -> String? {
        if site.isRefreshing {
            return sidecarText("connected_apps_charge_refreshing")
        }
        let lines = [
            site.isPaying ? sidecarText("connected_apps_charge_choice") : nil,
            site.usage.flatMap(used),
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// The month is a Gregorian one, also for a person whose calendar is
    /// another: it is the one that was counted.
    private static func used(_ usage: ConnectedAppsScreen.Site.Usage) -> String? {
        let calendar = Calendar(identifier: .gregorian)
        guard let start = calendar.date(from: DateComponents(year: usage.year, month: usage.month)) else { return nil }
        let month = start.formatted(Date.FormatStyle(calendar: calendar).year().month(.wide))
        return sidecarText("connected_apps_month_usage", sidecarSize(usage.byteCount), month)
    }
}
