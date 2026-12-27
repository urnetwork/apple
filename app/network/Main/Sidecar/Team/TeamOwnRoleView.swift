//
//  TeamOwnRoleView.swift
//  URnetwork
//
//  Making or changing a role of the Team's own (DESIGN-UI TM5): its name, who
//  and what can have it, and its addresses. It has no save of its own: it waits
//  in the draft that the access rules have too.
//

import SwiftUI
import URnetworkSdk

struct TeamOwnRoleView: View {
    /// "" for a new one
    let roleKey: String

    var body: some View {
        SidecarDetailScreen(
            open: { [roleKey] in TeamOwnRoleController($0, roleKey: roleKey) },
            detailId: { $0.change == nil ? nil : TeamRulesDetail.review },
            canClose: { $0.change?.stateId != SdkSidecarTeamRulesStepSaving },
            onCloseDetail: { $0.closeOpen() }
        ) { screen, controller in
            TeamOwnRoleForm(screen: screen ?? TeamOwnRoleScreen(), controller: controller)
        } detail: { screen, controller in
            if let change = screen.change {
                // the rules it names are on their own page
                TeamRulesReviewPage(change: change, ruleTitle: { _ in nil }, drafting: controller)
            }
        }
    }
}

private struct TeamOwnRoleForm: View {
    let screen: TeamOwnRoleScreen
    let controller: TeamOwnRoleController?

    /// as it is typed: the sdk's comes without the spaces at its ends
    @State private var name = ""
    @State private var isSizing = false

    private var canEdit: Bool { screen.editReasonId.isEmpty && controller != nil }

    private var title: String {
        guard let role = screen.role, !role.isNew, !role.name.isEmpty else { return sidecarText("team_own_role_new") }
        return sidecarName(role.name)
    }

    var body: some View {
        KitScreen(title: title) {
            KitRead(
                shown: screen.shown, words: TeamRolesWords.read(screen.shown), skeletonCount: 4,
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                if let role = screen.role {
                    form(role)
                } else if screen.turnOn == nil {
                    KitSection { KitPlainText(text: sidecarText("team_role_gone")) }
                }
            }
        }
        .teamRulesDraft(screen.draft, isBusy: screen.change != nil, drafting: controller)
        .privacySensitive()
        .teamOwnRolesTurnOn(screen, controller: controller)
        .onAppear { take(screen.role?.id) }
        .kitOnChange(of: screen.role?.id, perform: take)
        .kitOnChange(of: screen.discardCount) { _ in name = screen.role?.name ?? "" }
        .onChange(of: name) { name in
            if name != screen.role?.name {
                controller?.name(name)
            }
        }
        .sidecarSheet(isSizing ? screen.role : nil, id: { $0.id }, onClose: { isSizing = false }) { role in
            TeamOwnRoleAddresses(role: role, onCancel: { isSizing = false }) { size in
                isSizing = false
                controller?.keep(addresses: size)
            }
        }
    }

    /// The name of the role that is open now; what is typed after that stays.
    private func take(_ id: String?) {
        if let role = screen.role, role.id == id, name.isEmpty {
            name = role.name
        }
    }

    @ViewBuilder
    private func form(_ role: TeamOwnRoleScreen.Role) -> some View {
        KitPageNote(TeamGroupWords.reason(screen.editReasonId))
        KitSection {
            TeamField(
                label: String(localized: "Name"), text: $name, kind: .words,
                // an empty name is said only once there was one
                error: role.name.isEmpty ? nil : TeamOwnRoleWords.error(role.nameErrorId),
                isEnabled: canEdit
            )
        }
        TeamFollowsGroup(role: title, group: role.followsGroup)
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("team_own_role_people"),
                    supporting: role.isForDevices ? nil : sidecarText("team_own_role_for_one"),
                    end: .toggle(isOn: role.isForPeople) { controller?.open(toPeople: $0) },
                    // a role is for one of the two at least
                    isEnabled: canEdit && (!role.isForPeople || role.isForDevices),
                    isWhole: true
                )
                KitRow(
                    title: sidecarText("team_own_role_devices"),
                    supporting: role.isForPeople ? nil : sidecarText("team_own_role_for_one"),
                    end: .toggle(isOn: role.isForDevices) { controller?.open(toDevices: $0) },
                    isEnabled: canEdit && (!role.isForDevices || role.isForPeople),
                    isWhole: true
                )
            }
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("team_roles_range"),
                    supporting: TeamOwnRoleWords.addresses(role.rangeSize),
                    end: .go(),
                    isEnabled: canEdit,
                    action: { isSizing = true }
                )
            }
        }
        KitPageNote(sidecarText("team_own_role_shared"))
    }
}

/// How many addresses are kept for the role's devices.
private struct TeamOwnRoleAddresses: View {
    let role: TeamOwnRoleScreen.Role
    let onCancel: () -> Void
    let onChoose: (Int64) -> Void

    var body: some View {
        KitSheet(heading: sidecarText("team_roles_range")) {
            KitPageNote(sidecarText("team_own_role_addresses_about"))
            KitSection {
                KitGroup {
                    ForEach(TeamOwnRoleWords.sizes(of: role), id: \.self) { size in
                        KitRow(
                            title: TeamOwnRoleWords.addresses(size),
                            end: .choice(isChosen: size == role.rangeSize),
                            action: { onChoose(size) }
                        )
                    }
                }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Cancel"), run: onCancel), weight: .text)
        }
        .presentationDetents([.medium, .large])
    }
}

extension View {
    /// Asked before the first role of a Team that is older than own roles are.
    func teamOwnRolesTurnOn(_ screen: TeamOwnRoleScreen, controller: TeamOwnRoleController?) -> some View {
        modifier(TeamOwnRolesTurnOn(screen: screen, controller: controller))
    }
}

private struct TeamOwnRolesTurnOn: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    let screen: TeamOwnRoleScreen
    let controller: TeamOwnRoleController?

    /// Once it is on there is nothing to say of it: the page goes on with the
    /// role.
    private var asked: TeamOwnRoleScreen.TurnOn? {
        screen.turnOn.flatMap { $0.stateId == SdkSidecarTeamStepDone ? nil : $0 }
    }

    func body(content: Content) -> some View {
        content.sidecarSheet(asked, id: { "\($0.id)" }, onClose: close) { turnOn in
            TeamOwnRolesTurnOnSheet(turnOn: turnOn, onClose: close) { controller?.confirm(turnOn) }
        }
    }

    private func close() {
        guard let asked, asked.stateId != SdkSidecarTeamStepSending else { return }
        controller?.close(asked)
        // no role was begun, so its page has nothing to show
        if screen.role == nil {
            dismiss()
        }
    }
}

private struct TeamOwnRolesTurnOnSheet: View {
    let turnOn: TeamOwnRoleScreen.TurnOn
    let onClose: () -> Void
    let onConfirm: () -> Void

    private var isSending: Bool { turnOn.stateId == SdkSidecarTeamStepSending }
    private var isFailed: Bool { turnOn.stateId == SdkSidecarTeamStepFailed }
    private var refusal: String { TeamSignatureWords.refusal(turnOn.errorId, presenceId: turnOn.presenceId) }

    var body: some View {
        KitSheet(
            heading: sidecarText("team_own_roles_turn_on"),
            request: TeamOwnRoleWords.asked(turnOn).map { AnyHashable($0) }
        ) {
            if isFailed {
                KitSection { KitPlainText(text: refusal) }
            } else if turnOn.stateId == SdkSidecarTeamStepChecking {
                KitSection { KitSkeleton(count: 2) }
            } else {
                KitSection { KitPlainText(text: sidecarText("team_own_roles_turn_on_about")) }
                if !turnOn.devices.isEmpty {
                    devices
                }
            }
        } foot: {
            if isFailed {
                TeamDone(run: onClose)
            } else {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !isSending, run: onClose),
                    primary: KitAction(
                        label: sidecarText("turn_on"),
                        isEnabled: turnOn.stateId == SdkSidecarTeamStepConfirm,
                        needsAll: true,
                        run: onConfirm
                    ),
                    isBusy: isSending
                )
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(isSending)
        .privacySensitive()
        .kitOnChange(of: isFailed) { isFailed in
            if isFailed {
                KitAnnouncement.say(refusal)
            }
        }
    }

    @ViewBuilder
    private var devices: some View {
        KitSection(title: sidecarText("team_own_roles_turn_on_devices")) {
            KitGroup {
                ForEach(Array(turnOn.devices.enumerated()), id: \.offset) { _, device in
                    KitRow(
                        title: TeamRulesWords.subject(device), supporting: TeamRulesWords.facts(device), isWhole: true
                    )
                }
            }
        }
        KitPageNote(TeamOwnRoleWords.more(turnOn))
        KitPageNote(sidecarText("team_own_roles_turn_on_removals"))
    }
}
