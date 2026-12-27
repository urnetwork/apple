//
//  TeamDomainsView.swift
//  URnetwork
//
//  A network's own domains, a Team's or a person's (DESIGN-UI TM9): each with
//  whether the network holds it, and a domain's records to copy, its mail and its
//  removal. Who may change them the controller says.
//

import SwiftUI
import URnetworkSdk

struct TeamDomainsView: View {
    var body: some View {
        SidecarDetailScreen(
            open: TeamDomainsController.init,
            // one that is no longer listed was removed, here or by someone else
            detailId: { screen, domain in domain.flatMap { id in screen.domains.contains { $0.id == id } ? id : nil } }
        ) { held, controller, openDomain in
            let screen = held ?? TeamDomainsScreen()
            TeamDomainsList(screen: screen, controller: controller, openDomain: { openDomain($0.id) })
        } detail: { screen, id, controller in
            if let domain = screen.domains.first(where: { $0.id == id }) {
                TeamDomainPage(screen: screen, domain: domain, controller: controller)
            }
        }
    }
}

private struct TeamDomainsList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: TeamDomainsScreen
    let controller: TeamDomainsController?
    let openDomain: (TeamDomainsScreen.Domain) -> Void

    var body: some View {
        KitScreen(title: sidecarText("team_custom_domain")) {
            KitRead(
                shown: screen.shown,
                words: TeamWords.read(screen.shown, empty: sidecarText("compute_breakdown_empty")),
                skeletonCount: 2,
                onRetry: { controller?.refresh() }
            ) {
                KitSection {
                    KitGroup {
                        ForEach(screen.domains) { domain in
                            KitRow(
                                title: sidecarAddress(domain.id),
                                supporting: TeamDomainWords.state(domain),
                                end: .go(),
                                isSelected: domain.id == besideId,
                                action: { openDomain(domain) }
                            )
                        }
                    }
                }
                KitPageNote(screen.isWhole ? nil : sidecarText("team_domains_verified_only"))
            }
        }
        .kitFoot(isShown: screen.version != 0 && screen.changeReasonId != SdkSidecarTeamNotRole) {
            TeamFoot(
                note: TeamWords.reason(screen.changeReasonId),
                action: KitAction(
                    label: sidecarText("team_domain_add"),
                    isEnabled: screen.canChange && !screen.isFull && controller != nil
                ) { controller?.openAdd() }
            )
        }
        .sidecarSheet(screen.form, id: { "\($0.id)" }, onClose: { screen.form.map { controller?.close($0) } }) { form in
            TeamDomainSheet(form: form, controller: controller)
        }
    }
}

/// One domain: whether the network holds it, its records to copy, and its mail.
private struct TeamDomainPage: View {
    let screen: TeamDomainsScreen
    let domain: TeamDomainsScreen.Domain
    let controller: TeamDomainsController?

    @State private var isMailOpen = false

    private var check: TeamDomainsScreen.Act? {
        screen.check?.domain == domain.id ? screen.check : nil
    }

    var body: some View {
        KitScreen(
            title: sidecarAddress(domain.id),
            menu: screen.canChange
                ? [KitAction(label: String(localized: "Remove"), isDanger: true) { controller?.askRemoval(domain) }]
                : []
        ) {
            KitSection {
                KitGroup {
                    KitRow(
                        title: TeamDomainWords.state(domain),
                        supporting: check?.refusal?.words
                            ?? domain.checkedAt.map { sidecarText("burner_records_checked", sidecarWhen($0)) },
                        end: end,
                        isWhole: true
                    )
                }
            }
            if !domain.mailWayIds.isEmpty {
                KitSection(title: sidecarText("team_mail_way"), note: TeamDomainWords.zoneSet(domain)) {
                    KitChoice(
                        label: sidecarText("team_mail_way"),
                        options: TeamDomainWords.mailWays(domain),
                        selected: domain.mailWayId,
                        onSelect: { controller?.set(domain, mailWayId: $0) }
                    )
                }
            }
            if !domain.records.isEmpty {
                KitSection {
                    KitGroup {
                        ForEach(domain.records) { record in
                            KitRow(
                                title: TeamDomainWords.use(record.useId),
                                supporting: sidecarAddress(record.type + " " + record.name),
                                end: .act(KitAction(label: String(localized: "Copy")) { KitCopy.copy(record.value) }),
                                isWhole: true
                            )
                        }
                    }
                }
            }
            KitPageNote(domain.isRecordsUnread ? sidecarText("team_domain_records_unread") : nil)
            // the domain's mail is Burner's page, for the role that may change
            // a domain (TM10, TM11)
            if screen.canChange, domain.stateId == SdkSidecarTeamDomainVerified {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("burner_records_title"),
                            end: .go(),
                            action: { isMailOpen = true }
                        )
                    }
                }
            }
        }
        .navigationDestination(isPresented: $isMailOpen) {
            RecordsDomainView(domain: domain.id)
                .environment(\.kitIsBesideList, false)
        }
        .sidecarSheet(removal, id: { "\($0.id)" }, onClose: { removal.map { controller?.close($0) } }) { removal in
            SidecarQuestion(
                title: sidecarText("models_remove_title", sidecarAddress(removal.domain)),
                message: removal.stateId == SdkSidecarTeamStepFailed
                    ? removal.refusal?.words ?? sidecarText("storage_act_refused")
                    : sidecarText("team_domain_remove_effect"),
                confirm: KitAction(
                    label: String(localized: "Remove"),
                    isDanger: true,
                    isEnabled: removal.stateId == SdkSidecarTeamStepConfirm
                ) { controller?.confirm(removal) },
                isBusy: removal.isSending,
                onCancel: { controller?.close(removal) }
            )
            .interactiveDismissDisabled(removal.isSending)
        }
    }

    /// Once it is done there is nothing left to ask.
    private var removal: TeamDomainsScreen.Act? {
        guard let removal = screen.removal, removal.domain == domain.id,
              removal.stateId != SdkSidecarTeamStepDone else { return nil }
        return removal
    }

    private var end: KitEnd {
        if check?.isSending == true {
            return .busy
        }
        guard screen.canChange else { return .none }
        return .act(KitAction(label: sidecarText("burner_records_check")) { controller?.check(domain) })
    }
}

private struct TeamDomainSheet: View {
    let form: TeamDomainsScreen.Form
    let controller: TeamDomainsController?

    @State private var domain: String

    init(form: TeamDomainsScreen.Form, controller: TeamDomainsController?) {
        self.form = form
        self.controller = controller
        _domain = State(initialValue: form.domain)
    }

    var body: some View {
        KitSheet(heading: sidecarText("team_domain_add")) {
            KitSection(note: sidecarText("team_domain_add_note")) {
                TeamField(
                    label: sidecarText("team_custom_domain"),
                    text: $domain,
                    kind: .address,
                    error: TeamWords.field(form.domainErrorId),
                    isEnabled: !form.isSending,
                    onLeave: { controller?.leaveDomain(form) }
                )
            }
            KitPageNote(TeamWords.reason(form.sendReasonId))
            KitOutcome(form.refusal?.words)
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !form.isSending) {
                    controller?.close(form)
                },
                primary: KitAction(label: sidecarText("add"), isEnabled: form.canSend) { controller?.add(form) },
                isBusy: form.isSending
            )
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(form.isSending)
        .onChange(of: domain) { controller?.set(form, domain: $0) }
    }
}

private enum TeamDomainWords {
    static func state(_ domain: TeamDomainsScreen.Domain) -> String {
        switch domain.stateId {
        case SdkSidecarTeamDomainVerified:
            return sidecarText("burner_cleanup_verified")
        case SdkSidecarTeamDomainFailing:
            guard let droppedAt = domain.droppedAt else { return sidecarText("team_domain_missing") }
            return sidecarText("team_domain_failing", sidecarWhen(droppedAt))
        case SdkSidecarTeamDomainMissing:
            return sidecarText("team_domain_missing")
        default:
            return sidecarText("team_people_pending")
        }
    }

    /// How the names that sign the Team's mail can be set.
    static func mailWays(_ domain: TeamDomainsScreen.Domain) -> [KitOption<String>] {
        domain.mailWayIds.compactMap { wayId in
            switch wayId {
            case SdkSidecarTeamMailZone:
                return KitOption(
                    id: wayId, label: sidecarText("team_mail_way_zone"), detail: sidecarText("team_mail_way_zone_note")
                )
            case SdkSidecarTeamMailNames:
                return KitOption(
                    id: wayId, label: sidecarText("team_mail_way_names"),
                    detail: sidecarText("team_mail_way_names_note")
                )
            default: return nil
            }
        }
    }

    static func zoneSet(_ domain: TeamDomainsScreen.Domain) -> String? {
        domain.isZoneSet ? sidecarText("team_mail_zone_set") : nil
    }

    static func use(_ id: String) -> String {
        switch id {
        case SdkSidecarTeamRecordOwnership: return sidecarText("team_record_ownership")
        case SdkSidecarTeamRecordCertificate: return sidecarText("team_record_certificate")
        case SdkSidecarTeamRecordMailZone: return sidecarText("team_mail_way_zone")
        default: return sidecarText("team_record_mail")
        }
    }
}
