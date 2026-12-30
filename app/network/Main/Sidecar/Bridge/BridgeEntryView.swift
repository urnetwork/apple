//
//  BridgeEntryView.swift
//  URnetwork
//
//  One endpoint, and for a blocked one the rule that would open it and whom
//  else it lets in (DESIGN-UI BR4).
//

import SwiftUI
import URnetworkSdk

struct BridgeEntryPage: View {
    let screen: BridgeScreen
    let entry: BridgeScreen.Entry
    let controller: BridgeController?
    /// shares it with another network
    let onShare: () -> Void
    /// gives its port a public name
    let onPublicName: () -> Void

    @State private var isSignInOpen = false
    @State private var isLabeling = false
    /// why the person needs the access, which those who decide read
    @State private var reason = ""

    /// the port on this device behind it, which the person may name and hide
    private var port: BridgeScreen.Local.Port? {
        guard let local = screen.local, local.deviceId == entry.deviceId else { return nil }
        return local.ports.first { $0.port == entry.port && $0.protoId == entry.protoId && !$0.isHidden }
    }

    /// the rule this person may add, or that is being added
    private var addable: BridgeScreen.Rule? {
        screen.rule.flatMap { $0.canAdd || $0.isAdding ? $0 : nil }
    }

    /// the access the person can ask for now, or is asking for
    private var askable: BridgeScreen.Access? {
        screen.access.flatMap { ($0.canAsk || $0.isSending) && addable == nil ? $0 : nil }
    }

    var body: some View {
        KitScreen(title: BridgeWords.name(of: entry)) {
            KitSection(note: entry.isAddressUncertain ? sidecarText("bridge_address_uncertain") : nil) {
                KitGroup { KitFacts(facts: BridgeWords.details(of: entry)) }
            }
            if entry.canSignIn {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("bridge_visitor_sign_in"),
                            end: .go(BridgeSignInWords.audience(entry.audienceId)),
                            action: { isSignInOpen = true }
                        )
                    }
                }
            }
            if let port {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("bridge_port_label"),
                            end: .go(port.label.isEmpty ? nil : port.label),
                            action: { isLabeling = true }
                        )
                        KitRow(
                            title: sidecarText("bridge_visible"),
                            end: .toggle(isOn: true) { isVisible in
                                if !isVisible {
                                    controller?.set(port, isHidden: true)
                                }
                            },
                            isEnabled: controller != nil
                        )
                    }
                }
            }
            if entry.canPublishName {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("publish_name_give"), end: .go(), isWhole: true, action: onPublicName
                        )
                    }
                }
            }
            if let rule = screen.rule {
                // what to do instead stands under it, where there is one
                BridgeRuleSection(
                    entry: entry, rule: rule, isAsking: screen.access != nil, controller: controller
                )
            }
            if let access = screen.access {
                BridgeAccessSection(access: access, reason: $reason, controller: controller)
            }
            KitSection {
                KitGroup {
                    KitRow(title: sidecarText("netshare_share_this"), end: .go(), isWhole: true, action: onShare)
                }
            }
            KitRequestEnd()
        }
        .kitFoot(
            isShown: entry.canCopy || entry.canOpen || addable != nil || askable != nil,
            request: addable.map(asked) ?? askable.map(askedAccess)
        ) {
            foot
        }
        .kitOnChange(of: entry.id) { _ in reason = "" }
        .navigationDestination(isPresented: $isSignInOpen) {
            BridgeSignInView(host: entry.name, port: entry.port)
                .environment(\.kitIsBesideList, false)
        }
        .signedInSheet(isPresented: $isLabeling) {
            if let port {
                BridgeLabelSheet(port: port, controller: controller) { isLabeling = false }
            }
        }
    }

    /// What adding the rule agrees to: what it opens, and to whom.
    private func asked(of rule: BridgeScreen.Rule) -> AnyHashable {
        AnyHashable([
            entry.id, rule.id, rule.text,
            String(rule.ownCount), String(rule.memberCount), String(rule.taggedCount),
        ])
    }

    /// What asking agrees to: who reads it, and for how long.
    private func askedAccess(of access: BridgeScreen.Access) -> AnyHashable {
        AnyHashable(
            [entry.id, String(access.forMillis)] + BridgeAccessWords.deciders(access).map(\.title)
                + BridgeAccessWords.notes(access)
        )
    }

    @ViewBuilder
    private var foot: some View {
        let isIdle = !screen.isUsing && controller != nil
        let copy = KitAction(label: String(localized: "Copy"), isEnabled: isIdle) { controller?.copy(entry) }
        if let rule = addable {
            let add = KitAction(label: sidecarText("bridge_rule_add"), isEnabled: controller != nil, needsAll: true) {
                controller?.add(rule)
            }
            if entry.canCopy {
                KitButtonPair(secondary: copy, primary: add, isBusy: rule.isAdding)
            } else {
                KitButton(action: add, weight: .primary, isFullWidth: true, isBusy: rule.isAdding)
            }
        } else if let access = askable {
            let ask = KitAction(
                label: sidecarText("bridge_access_ask"), isEnabled: access.canAsk && controller != nil,
                needsAll: true
            ) { controller?.askAccess(reason: reason) }
            if entry.canCopy {
                KitButtonPair(secondary: copy, primary: ask, isBusy: access.isSending)
            } else {
                KitButton(action: ask, weight: .primary, isFullWidth: true, isBusy: access.isSending)
            }
        } else if entry.canOpen {
            let open = KitAction(label: String(localized: "Open"), isEnabled: isIdle) { controller?.openLink(of: entry) }
            if entry.canCopy {
                KitButtonPair(secondary: copy, primary: open)
            } else {
                KitButton(action: open, weight: .primary, isFullWidth: true)
            }
        } else {
            KitButton(action: copy, weight: .primary, isFullWidth: true)
        }
    }
}

/// The one rule that would open it, and how many devices of whom it lets in.
/// Adding it is at the foot.
private struct BridgeRuleSection: View {
    let entry: BridgeScreen.Entry
    let rule: BridgeScreen.Rule
    /// the page offers to request access instead
    var isAsking = false
    let controller: BridgeController?

    private var hasNone: Bool { rule.id.isEmpty || !rule.unplannedId.isEmpty }

    var body: some View {
        KitSection(title: sidecarText("bridge_rule_title")) {
            KitRead(
                shown: rule.shown,
                words: .page(empty: sidecarText("bridge_rule_none"), failed: sidecarText("bridge_rule_unread")),
                skeletonCount: 1,
                isInCard: true,
                onRetry: { controller?.retryRule() }
            ) {
                KitGroup {
                    if hasNone {
                        let fix = rule.fix.isEmpty ? entry.rule : rule.fix
                        KitRow(
                            title: sidecarText("bridge_rule_none"),
                            supporting: fix.isEmpty ? nil : sidecarAddress(fix),
                            isWhole: true
                        )
                    } else {
                        KitCardText(text: rule.text, isExact: true)
                        KitFacts(facts: [
                            KitFact(label: sidecarText("bridge_own_device"), value: rule.ownCount.formatted()),
                            KitFact(label: sidecarText("bridge_member_device"), value: rule.memberCount.formatted()),
                            KitFact(label: sidecarText("bridge_tagged_device"), value: rule.taggedCount.formatted()),
                        ])
                    }
                }
            }
        }
        KitPageNote(refused)
        KitOutcome(outcome)
    }

    /// Why this person can't add it, nil where they can.
    private var refused: String? {
        guard !isAsking, rule.stepId.isEmpty, rule.shown.body == .content, !rule.id.isEmpty, !rule.canAdd else { return nil }
        return sidecarText(entry.canAskAccess ? "bridge_request_unavailable" : "team_reason_role")
    }

    /// What became of adding it.
    private var outcome: String? {
        switch rule.stepId {
        case SdkSidecarBridgeRuleAdded: return sidecarText("bridge_rule_added")
        case SdkSidecarBridgeRuleChanged: return sidecarText("team_error_changed")
        case SdkSidecarBridgeRuleMayNotEdit: return sidecarText("team_reason_role")
        case SdkSidecarBridgeStepFailed: return BridgeWords.unconfirmed
        default: return nil
        }
    }
}

/// Asking those who decide for access: who they are, always before the
/// button, for how long, and where the request stands. The button is at the
/// page's foot.
private struct BridgeAccessSection: View {
    let access: BridgeScreen.Access
    @Binding var reason: String
    let controller: BridgeController?

    var body: some View {
        KitSection(title: sidecarText("bridge_access_title")) {
            KitRead(
                shown: access.shown,
                words: .page(empty: sidecarText("bridge_rule_none"), failed: sidecarText("bridge_rule_unread")),
                skeletonCount: 2,
                isInCard: true,
                onRetry: { controller?.retryRule() }
            ) {
                if access.stateId.isEmpty {
                    KitSkeleton(count: 2)
                } else if let line = BridgeAccessWords.state(access) {
                    KitMessage(text: line, action: cancel, isInCard: true)
                        .onChange(of: line) { KitAnnouncement.say($0) }
                }
            }
        }
        if access.shown.body == .content {
            deciders
            if access.canAsk || access.isSending {
                asking
            }
        }
        KitOutcome(BridgeAccessWords.step(access))
    }

    private var cancel: KitAction? {
        guard access.canCancel else { return nil }
        return KitAction(label: sidecarText("bridge_access_cancel")) { controller?.cancelAccess() }
    }

    @ViewBuilder
    private var deciders: some View {
        let rows = BridgeAccessWords.deciders(access)
        if !rows.isEmpty {
            KitSection(title: sidecarText("bridge_access_deciders")) {
                KitGroup {
                    ForEach(rows) { row in
                        KitRow(title: row.title, supporting: row.supporting, isWhole: true)
                    }
                }
            }
            ForEach(BridgeAccessWords.notes(access), id: \.self) { KitPageNote($0) }
        }
    }

    @ViewBuilder
    private var asking: some View {
        let times = BridgeAccessWords.times(access)
        if !times.isEmpty {
            KitSection(title: sidecarText("bridge_access_for")) {
                KitChoice(
                    label: sidecarText("bridge_access_for"), options: times, selected: access.hours,
                    onSelect: { controller?.setAccessHours($0) }
                )
            }
        } else if 0 < access.forMillis {
            KitSection {
                KitGroup {
                    KitFacts(facts: [
                        KitFact(
                            label: sidecarText("bridge_access_for"),
                            value: TeamRule.time(TimeInterval(access.forMillis) / 1000)
                        ),
                    ])
                }
            }
        }
        KitSection {
            TeamField(label: sidecarText("bridge_access_reason"), text: $reason, kind: .words)
        }
    }
}

/// What the page says of asking for access.
enum BridgeAccessWords {
    struct Row: Identifiable {
        let id: String
        let title: String
        let supporting: String?
    }

    /// The members by name, the roles any of whose members decide, and how
    /// many more there are.
    static func deciders(_ access: BridgeScreen.Access) -> [Row] {
        let members = access.deciders.map { decider in
            Row(
                id: decider.id,
                title: decider.name.isEmpty
                    ? TeamWords.shortId(decider.id) ?? sidecarText("team_person_no_email")
                    : sidecarAddress(decider.name),
                supporting: KitRules.facts([
                    decider.isMe ? sidecarText("team_people_you") : nil,
                    why(decider.forId),
                ])
            )
        }
        let roles = access.roleIds.map { id in
            Row(id: "role \(id)", title: sidecarText("bridge_access_role", TeamWords.role(id)), supporting: nil)
        }
        let more = access.deciderCount - Int64(access.deciders.count)
        let rest = 0 < more
            ? [Row(id: "more", title: sidecarText("bridge_access_more", more.formatted()), supporting: nil)] : []
        return members + roles + rest
    }

    private static func why(_ forId: String) -> String? {
        switch forId {
        case SdkSidecarBridgeAccessForOwner: return sidecarText("bridge_access_owner")
        case SdkSidecarBridgeAccessForSponsor: return sidecarText("bridge_access_sponsor")
        default: return nil
        }
    }

    static func notes(_ access: BridgeScreen.Access) -> [String] {
        [
            1 < access.count ? sidecarText("bridge_access_count", access.count.formatted()) : nil,
            access.needsAdminToo ? sidecarText("bridge_access_admin_too") : nil,
        ].compactMap { $0 }
    }

    static func times(_ access: BridgeScreen.Access) -> [KitOption<Int64>] {
        access.hourChoices.compactMap { hours in TeamProjectsWords.hours(hours).map { KitOption(id: hours, label: $0) } }
    }

    /// Where the request stands, nil while nothing is asked.
    static func state(_ access: BridgeScreen.Access, now: Date = Date()) -> String? {
        switch access.stateId {
        case SdkSidecarBridgeAccessWaiting:
            return sidecarText("bridge_access_waiting", sidecarWhen(access.askedAt ?? now, now: now))
        case SdkSidecarBridgeAccessApproved: return sidecarText("bridge_access_approved")
        case SdkSidecarBridgeAccessGranted:
            return access.untilAt.map { sidecarText("bridge_access_granted", TeamProjectsWords.date($0)) }
        case SdkSidecarBridgeAccessRefused:
            return access.againAt.map { sidecarText("bridge_access_refused", TeamProjectsWords.date($0)) }
                ?? sidecarText("bridge_access_refused_plain")
        case SdkSidecarBridgeAccessNoRule: return sidecarText("bridge_access_no_rule")
        default: return nil
        }
    }

    /// What became of asking or taking back.
    static func step(_ access: BridgeScreen.Access) -> String? {
        switch access.stepId {
        case SdkSidecarBridgeAccessChanged: return sidecarText("bridge_access_changed")
        case SdkSidecarBridgeAccessTooMany: return sidecarText("bridge_access_too_many")
        case SdkSidecarBridgeStepFailed: return sidecarText("bridge_access_failed")
        default: return nil
        }
    }
}

/// The person's own name for a port, and the type it is announced as.
private struct BridgeLabelSheet: View {
    let port: BridgeScreen.Local.Port
    let controller: BridgeController?
    let onDone: () -> Void

    @State private var text: String
    @State private var serviceType = ""

    init(port: BridgeScreen.Local.Port, controller: BridgeController?, onDone: @escaping () -> Void) {
        self.port = port
        self.controller = controller
        self.onDone = onDone
        _text = State(initialValue: port.label)
    }

    /// A type names what the label describes, and is one word.
    private var canSave: Bool {
        let type = serviceType.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasText = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return type.isEmpty || (hasText && !type.contains(where: \.isWhitespace))
    }

    var body: some View {
        KitSheet(heading: KitRules.facts([sidecarText("bridge_port_label"), BridgeWords.name(of: port)]) ?? "") {
            KitSection {
                TeamField(label: sidecarText("bridge_port_label"), text: $text, kind: .words)
            }
            KitSection(note: sidecarText("bridge_label_scope")) {
                TeamField(label: sidecarText("bridge_service_type"), text: $serviceType, kind: .address)
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onDone),
                primary: KitAction(label: String(localized: "Save"), isEnabled: canSave && controller != nil) {
                    controller?.label(port, text: text, serviceType: serviceType)
                    onDone()
                }
            )
        }
        .presentationDetents([.medium, .large])
    }
}
