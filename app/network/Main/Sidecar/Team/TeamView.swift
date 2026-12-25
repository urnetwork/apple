//
//  TeamView.swift
//  URnetwork
//
//  The Team (DESIGN-UI TM1): what waits for the person, the pages their role
//  has, who pays at other people's sites, and its deletion. In a network of the
//  person's own, what a Team is (A4).
//

import SwiftUI
import URnetworkSdk

struct TeamView: View {
    @EnvironmentObject private var host: SidecarHost

    let open: SidecarAccountOpen

    /// Of a device that an admin lets in, too: its person is in the Team, and
    /// asks from here.
    private var opened: SidecarPageOpen<TeamController> {
        host.state.waitsForAdmin ? .opened(TeamController.init) : .sidecar(TeamController.init)
    }

    var body: some View {
        SidecarScreen(on: opened) { screen, controller in
            TeamPage(screen: screen ?? TeamScreen(), controller: controller, open: open)
        }
    }
}

private extension SidecarHostState {
    /// The network runs, and this device is in it once an admin lets it in.
    var waitsForAdmin: Bool {
        if case .waiting(let by, _) = self {
            return by == SidecarEntryName.byAdmin
        }
        return false
    }
}

private struct TeamPage: View {
    @EnvironmentObject private var host: SidecarHost
    @Environment(\.sidecarEnter) private var enter
    @Environment(\.openURL) private var openURL

    let screen: TeamScreen
    let controller: TeamController?
    let open: SidecarAccountOpen

    private static let servicesUrl = URL(string: "https://ur.io/services")

    var body: some View {
        KitScreen(title: sidecarText("account_team")) {
            KitRead(
                shown: screen.shown, words: TeamWords.read(screen.shown), skeletonCount: 6,
                onRetry: { controller?.refresh() }
            ) {
                if screen.canJoin {
                    KitSection {
                        KitGroup {
                            KitRow(title: sidecarText("team_join"), end: .go(), action: { open(.team(.join)) })
                        }
                    }
                }
                network
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("team_network_switch"), end: .go(),
                            action: { open(.team(.networks)) }
                        )
                        if screen.hasServices, let url = Self.servicesUrl {
                            KitRow(title: sidecarText("team_plan_services"), end: .go(), action: { openURL(url) })
                        }
                    }
                }
                if screen.canDelete {
                    KitSection {
                        KitGroup {
                            KitRow(
                                title: sidecarText("team_delete_action"),
                                supporting: TeamWords.reason(screen.deleteReasonId),
                                isEnabled: screen.deleteReasonId.isEmpty && controller != nil,
                                action: { controller?.askDeletion() }
                            )
                        }
                    }
                }
            }
        }
        .kitFoot(isShown: screen.canAdd) {
            TeamFoot(
                note: TeamWords.reason(screen.addReasonId),
                action: KitAction(
                    label: sidecarText("team_add"), isEnabled: screen.addReasonId.isEmpty
                ) { open(.team(.add)) }
            )
        }
        .sidecarSheet(asked, id: { "\($0.id)" }, onClose: { asked.map { controller?.close($0) } }) { change in
            SidecarQuestion(
                title: sidecarText("team_charges_off_title"),
                message: sidecarText("team_charges_off_effect"),
                confirm: KitAction(label: sidecarText("turn_off"), isDanger: true) { controller?.confirm(change) },
                onCancel: { controller?.close(change) }
            )
        }
        .sidecarSheet(
            screen.deletion, id: { "\($0.id)" }, onClose: { screen.deletion.map { controller?.close($0) } }
        ) { deletion in
            TeamDeletionSheet(deletion: deletion, controller: controller)
        }
    }

    /// Turning the charges off, while it waits for the person.
    private var asked: TeamScreen.Charges.Change? {
        screen.charges?.change.flatMap { $0.stateId == SdkSidecarTeamStepConfirm ? $0 : nil }
    }

    @ViewBuilder
    private var network: some View {
        switch screen.accountId {
        case SdkSidecarTeamAccountPersonal:
            KitSection {
                KitPlainText(text: sidecarText("team_create_features"))
            }
            KitSection {
                KitGroup {
                    KitRow(title: sidecarText("team_plan_info"), end: .go(), action: { open(.team(.plan)) })
                }
            }
        case SdkSidecarTeamAccountStanding:
            KitMessage(text: sidecarText("team_standing"))
        case SdkSidecarTeamAccountMember:
            member
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var member: some View {
        // an invited person's first device is let in with their invitation
        if host.state.waitsForAdmin, let enter {
            KitSection {
                KitGroup {
                    KitRow(title: sidecarText("team_ask"), end: .go(), action: { enter(.askTeam) })
                }
            }
        }
        ForEach(screen.shownWaits) { waits in
            let page = Self.page(of: waits)
            KitSection {
                KitAttention(
                    title: KitRules.facts([page.title, waits.count.formatted()]) ?? "",
                    message: page.message,
                    actions: [KitAction(label: sidecarText("other_device_review")) { open(.team(page.route)) }]
                )
            }
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: screen.networkName,
                    supporting: KitRules.facts([
                        TeamWords.role(screen.roleId),
                        TeamWords.tier(screen.tierId),
                        screen.seats.map { sidecarText("team_seats_used", $0.used, $0.paid) },
                    ])
                )
                .privacySensitive()
            }
        }
        ForEach(screen.shownSections) { section in
            KitSection(title: Self.title(of: section)) {
                KitGroup {
                    ForEach(section.rows) { row in
                        if row.id == SdkSidecarTeamRowCharges {
                            if let charges = screen.charges {
                                TeamChargesRow(charges: charges, controller: controller)
                            }
                        } else if let page = TeamRowPage(row.id) {
                            KitRow(
                                title: page.title,
                                supporting: TeamWords.reason(row.reasonId),
                                end: row.isEnabled ? .go(Self.count(of: row)) : .none,
                                isEnabled: row.isEnabled,
                                action: { go(to: page) }
                            )
                        }
                    }
                }
            }
        }
    }

    private func go(to page: TeamRowPage) {
        switch page.opens {
        case .team(let route): open(.team(route))
        case .devices: open.page(.manageDevices)
        }
    }

    /// What waits for the person, and where they do it.
    private static func page(of waits: TeamScreen.Waits) -> (title: String, message: String?, route: TeamRoute) {
        switch waits.id {
        case SdkSidecarTeamAttentionRemovals:
            return (sidecarText("team_removals_owed"), sidecarText("team_removal_owed"), .people)
        case SdkSidecarTeamAttentionChanges:
            // they stand first there
            return (sidecarText("team_sign_owed"), nil, .rules(roleKey: ""))
        default:
            return (String(localized: "Waiting for approval"), nil, .waiting)
        }
    }

    /// The people's section needs none.
    private static func title(of section: TeamScreen.Section) -> String? {
        switch section.id {
        case SdkSidecarTeamSectionAccess: return sidecarText("team_access")
        case SdkSidecarTeamSectionSettings: return String(localized: "Settings")
        default: return nil
        }
    }

    private static func count(of row: TeamScreen.Row) -> String? {
        row.count.map { $0.formatted() + (row.isMore ? "+" : "") }
    }
}

/// Whether the Team pays for its people's data on other people's sites. The
/// server says who may change it: for anyone else the row shows it, and who
/// can.
private struct TeamChargesRow: View {
    let charges: TeamScreen.Charges
    let controller: TeamController?

    var body: some View {
        KitRow(
            title: sidecarText("team_charges"),
            supporting: [sidecarText("team_charges_about"), now].compactMap { $0 }.joined(separator: "\n"),
            end: end,
            isEnabled: controller != nil,
            isWhole: true
        )
    }

    private var end: KitEnd {
        switch charges.reasonId {
        case "":
            return .toggle(isOn: charges.isAllowed) { controller?.setCharges(isAllowed: $0) }
        case SdkSidecarTeamNotBusy:
            return .busy
        case SdkSidecarTeamNotUnread:
            // it couldn't be read: neither on nor off
            return .none
        default:
            return .value(charges.isAllowed ? String(localized: "On") : String(localized: "Off"))
        }
    }

    private var now: String? {
        if let refusal = charges.change?.refusal {
            return refusal.words
        }
        if charges.change?.stateId == SdkSidecarTeamStepDone {
            return sidecarText("team_charges_off_done")
        }
        switch charges.reasonId {
        case SdkSidecarTeamNotRole: return sidecarText("team_charges_who")
        // the row's end says that a change is on its way
        case SdkSidecarTeamNotBusy: return nil
        default: return TeamWords.reason(charges.reasonId)
        }
    }
}
