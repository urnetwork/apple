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

    /// Of a device that isn't in its network yet, too, where the person can do
    /// something about it from here: ask to be let in, or buy the Team plan.
    private var opened: SidecarPageOpen<TeamController> {
        host.state.waitsForAdmin || host.state.comesBeforeSetUp
            ? .opened(TeamController.init) : .sidecar(TeamController.init)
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

    /// No device started the network yet: the Team plan can be bought before
    /// that, and for a Team it has to be.
    var comesBeforeSetUp: Bool {
        if case .setUp = self {
            return true
        }
        return isTeamUnpaid
    }
}

private struct TeamPage: View {
    @EnvironmentObject private var host: SidecarHost
    @Environment(\.sidecarEnter) private var enter
    @Environment(\.openURL) private var openURL

    let screen: TeamScreen
    let controller: TeamController?
    let open: SidecarAccountOpen

    @State private var isLeaving = false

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
                if screen.canLeave || screen.canDelete {
                    KitSection {
                        KitGroup {
                            if screen.canLeave {
                                KitRow(
                                    title: sidecarText("team_leave_action"),
                                    supporting: TeamWords.reason(screen.leaveReasonId),
                                    isEnabled: screen.leaveReasonId.isEmpty && controller != nil,
                                    action: { isLeaving = true }
                                )
                            }
                            if screen.canDelete {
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
        }
        .kitFoot(isShown: screen.canAdd) {
            TeamFoot(
                note: TeamWords.reason(screen.addReasonId),
                action: KitAction(
                    label: sidecarText("team_add"), isEnabled: screen.addReasonId.isEmpty
                ) { open(.team(.add)) }
            )
        }
        .sidecarSheet(
            screen.charges?.asked, id: { "\($0.id)" },
            onClose: { screen.charges?.asked.map { controller?.closeCharges($0) } }
        ) { change in
            SidecarQuestion(
                title: sidecarText("team_charges_off_title"),
                message: sidecarText("team_charges_off_effect"),
                confirm: KitAction(label: sidecarText("turn_off"), isDanger: true) {
                    controller?.confirmCharges(change)
                },
                onCancel: { controller?.closeCharges(change) }
            )
        }
        .sidecarSheet(
            screen.ownKeys?.asked, id: { "\($0.id)" },
            onClose: { screen.ownKeys?.asked.map { controller?.closeOwnKeys($0) } }
        ) { change in
            SidecarQuestion(
                title: sidecarText("team_own_keys_off_title"),
                message: sidecarText("team_own_keys_off_effect"),
                confirm: KitAction(label: sidecarText("turn_off"), isDanger: true) {
                    controller?.confirmOwnKeys(change)
                },
                onCancel: { controller?.closeOwnKeys(change) }
            )
        }
        .sidecarSheet(
            screen.deletion, id: { "\($0.id)" }, onClose: { screen.deletion.map { controller?.close($0) } }
        ) { deletion in
            TeamDeletionSheet(deletion: deletion, controller: controller)
        }
        .signedInSheet(isPresented: $isLeaving) {
            TeamLeaveSheet { isLeaving = false }
        }
    }

    @ViewBuilder
    private var network: some View {
        switch screen.accountId {
        case SdkSidecarTeamAccountPersonal:
            // the plan's page says what a Team adds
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
        TeamAdminsNotice(standingId: screen.adminsStandingId)
        ForEach(screen.shownWaits) { waits in
            let page = Self.page(of: waits, standingId: screen.adminsStandingId)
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
                                TeamSwitchRow(
                                    title: sidecarText("team_charges"), lines: TeamSwitchWords.charges(charges),
                                    setting: charges, isEnabled: controller != nil
                                ) { controller?.setCharges(isAllowed: $0) }
                            }
                        } else if row.id == SdkSidecarTeamRowOwnKeys {
                            if let ownKeys = screen.ownKeys {
                                TeamSwitchRow(
                                    title: sidecarText("team_own_keys"), lines: TeamSwitchWords.ownKeys(ownKeys),
                                    setting: ownKeys, isEnabled: controller != nil
                                ) { controller?.setOwnKeys(isAllowed: $0) }
                            }
                        } else if row.id == SdkSidecarTeamRowBilling, row.isEnabled, row.reasonId.isEmpty,
                                  let page = TeamRowPage(row.id) {
                            TeamBillingRow(title: page.title) { go(to: page) }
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
    private static func page(
        of waits: TeamScreen.Waits, standingId: String
    ) -> (title: String, message: String?, route: TeamRoute) {
        switch waits.id {
        case SdkSidecarTeamAttentionRemovals:
            return (sidecarText("team_removals_owed"), TeamWords.removalOwed(standingId), .people)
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

/// Too few admins are left to change the Team's admins, whether or not a removal
/// waits for a signature. Nobody can repair that, so nothing is offered.
struct TeamAdminsNotice: View {
    let standingId: String

    var body: some View {
        if standingId == SdkSidecarTeamAdminsShort {
            KitNote(text: sidecarText("team_admins_short"), tone: .caution)
                .padding(.top, KitSpace.gap(.block))
        }
    }
}

/// Something that the Team allows its people. The sdk says who may change it:
/// for anyone else the row shows it, and who can.
private struct TeamSwitchRow: View {
    let title: String
    let lines: [String]
    let setting: TeamScreen.Switch
    let isEnabled: Bool
    let set: (Bool) -> Void

    var body: some View {
        KitRow(
            title: title, supporting: lines.joined(separator: "\n"), end: end, isEnabled: isEnabled, isWhole: true
        )
    }

    private var end: KitEnd {
        switch setting.reasonId {
        case "":
            return .toggle(isOn: setting.isAllowed, onChange: set)
        case SdkSidecarTeamNotBusy:
            return .busy
        case SdkSidecarTeamNotUnread:
            // it couldn't be read: neither on nor off
            return .none
        default:
            return .value(setting.isAllowed ? String(localized: "On") : String(localized: "Off"))
        }
    }
}

extension TeamScreen.Switch {
    /// Turning it off, while that waits for the person.
    var asked: Change? {
        change.flatMap { $0.stateId == SdkSidecarTeamStepConfirm ? $0 : nil }
    }
}

/// What each switch is for, and how it stands.
enum TeamSwitchWords {
    static func charges(_ setting: TeamScreen.Switch) -> [String] {
        let isDone = setting.change?.stateId == SdkSidecarTeamStepDone
        return [
            sidecarText("team_charges_about"),
            isDone && setting.change?.refusal == nil
                ? sidecarText("team_charges_off_done") : now(setting, who: sidecarText("team_charges_who")),
        ].compactMap { $0 }
    }

    static func ownKeys(_ setting: TeamScreen.Switch) -> [String] {
        let isRead = setting.reasonId != SdkSidecarTeamNotUnread
        return [
            sidecarText("team_own_keys_about"),
            setting.isAllowed && setting.isPartly && isRead ? sidecarText("team_own_keys_some") : nil,
            setting.reasonId == SdkSidecarTeamNotHere && setting.change?.refusal == nil
                ? sidecarText("team_own_keys_elsewhere") : now(setting, who: sidecarText("team_own_keys_who")),
        ].compactMap { $0 }
    }

    /// Why the last change failed, else why it can't be changed now.
    private static func now(_ setting: TeamScreen.Switch, who: String) -> String? {
        if let refusal = setting.change?.refusal {
            return refusal.words
        }
        switch setting.reasonId {
        case SdkSidecarTeamNotRole: return who
        // the row's end says that a change is on its way
        case SdkSidecarTeamNotBusy: return nil
        default: return TeamWords.reason(setting.reasonId)
        }
    }
}
