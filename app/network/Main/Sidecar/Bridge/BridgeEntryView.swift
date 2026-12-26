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

    /// the port on this device behind it, which the person may name and hide
    private var port: BridgeScreen.Local.Port? {
        guard let local = screen.local, local.deviceId == entry.deviceId else { return nil }
        return local.ports.first { $0.port == entry.port && $0.protoId == entry.protoId && !$0.isHidden }
    }

    /// the rule this person may add, or that is being added
    private var addable: BridgeScreen.Rule? {
        screen.rule.flatMap { $0.canAdd || $0.isAdding ? $0 : nil }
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
                BridgeRuleSection(entry: entry, rule: rule, controller: controller)
            }
            KitSection {
                KitGroup {
                    KitRow(title: sidecarText("netshare_share_this"), end: .go(), isWhole: true, action: onShare)
                }
            }
            KitRequestEnd()
        }
        .kitFoot(isShown: entry.canCopy || entry.canOpen || addable != nil, request: addable.map(asked)) {
            foot
        }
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
        guard rule.stepId.isEmpty, rule.shown.body == .content, !rule.id.isEmpty, !rule.canAdd else { return nil }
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
