//
//  ApprovalKeySection.swift
//  URnetwork
//
//  Settings > Privacy: the key with which this device approves what the
//  network records (DESIGN.md 16.6), and the person's keys on their other
//  devices. A Mac without a Secure Enclave has no such part.
//

import SwiftUI
import URnetworkSdk

struct ApprovalKeySection: View {
    var body: some View {
        SidecarScreen(isPart: true, open: ApprovalKeyController.init) { screen, controller in
            ApprovalKeyCards(screen: screen ?? ApprovalKeyScreen(), controller: controller)
        }
    }
}

private struct ApprovalKeyCards: View {
    let screen: ApprovalKeyScreen
    let controller: ApprovalKeyController?

    @Environment(\.sidecarEnter) private var enter
    @Environment(\.isSidecarEntryShown) private var isEntryShown
    @State private var confirmation: KitConfirmation?

    var body: some View {
        KitSection(title: sidecarText("approval_key_title"), note: note) {
            KitRead(
                shown: screen.shown,
                words: KitReadWords(empty: "", failed: sidecarText("sidecar_state_unavailable")),
                skeletonCount: 1,
                isInCard: true,
                onRetry: { controller?.refresh() }
            ) {
                card
            }
        }
        KitOutcome(outcome)
        if !screen.others.isEmpty {
            KitSection(title: sidecarText("other_device_title")) {
                KitRows(rows: screen.others) { other in
                    KitRow(
                        title: other.deviceName.isEmpty ? sidecarText("approval_key_title") : other.deviceName,
                        supporting: other.expiresAt.map { sidecarText("approval_key_until", sidecarWhen($0)) },
                        end: end(other)
                    )
                }
            }
        }
        // the alert's own place, which takes no room
        Color.clear
            .frame(height: 0)
            .accessibilityHidden(true)
            .kitConfirmation($confirmation)
            // back from the recovery code's page, which may have made one
            .kitOnChange(of: isEntryShown) { isShown in
                if !isShown { controller?.refresh() }
            }
    }

    private var isIdle: Bool { screen.changingId.isEmpty && controller != nil }

    /// This device's key and the one thing to do with it, or what is in its way.
    @ViewBuilder
    private var card: some View {
        let isBusy = !screen.changingId.isEmpty && screen.changingKey.isEmpty
        switch screen.stateId {
        case SdkSidecarPresenceKeyOk:
            KitGroup { KitRow(title: sidecarText("other_device_live"), end: isBusy ? .busy : .act(removal(of: nil))) }
        case SdkSidecarPresenceKeyNone where screen.asksRecoveryCode:
            VStack(alignment: .leading, spacing: KitSpace.m) {
                KitPlainText(text: sidecarText("approval_key_code_first"))
                KitButton(
                    action: KitAction(label: sidecarText("approval_key_make_code"), isEnabled: enter != nil && isIdle) {
                        enter?(.setUp)
                    },
                    weight: .primary, isFullWidth: true
                )
                KitButton(
                    action: KitAction(
                        label: sidecarText("approval_key_without_code"), isEnabled: screen.canAdd && isIdle
                    ) { askToAdd { controller?.addWithoutRecoveryCode() } },
                    weight: .text, isBusy: isBusy
                )
            }
        case SdkSidecarPresenceKeyNone:
            KitGroup {
                KitRow(
                    title: sidecarText("private_add_key"),
                    end: isBusy ? .busy : .act(KitAction(
                        label: sidecarText("add"), isEnabled: screen.canAdd && isIdle
                    ) { askToAdd { controller?.add() } })
                )
            }
        case SdkSidecarPresenceKeyAdding:
            KitMessage(text: sidecarText("approval_key_adding"), isInCard: true)
        case SdkSidecarPresenceKeyRemoving:
            KitMessage(text: sidecarText("approval_key_removing"), isInCard: true)
        case "":
            // a change was signed, and its reading is on its way
            KitSkeleton(count: 1)
        default:
            KitMessage(
                text: PresenceWords.text(screen.stateId) ?? sidecarText("approval_key_failed"),
                action: screen.stateId == SdkSidecarPresenceKeyLost
                    ? nil
                    : KitAction(label: String(localized: "Retry"), isEnabled: isIdle) { controller?.refresh() },
                isInCard: true
            )
        }
    }

    private var note: String? {
        switch screen.stateId {
        case SdkSidecarPresenceKeyOk: return screen.expiresAt.map { sidecarText("approval_key_until", sidecarWhen($0)) }
        case SdkSidecarPresenceKeyNone:
            return [ApprovalKeyWords.use, ApprovalKeyWords.end].compactMap { $0 }.joined(separator: "\n")
        default: return nil
        }
    }

    private var outcome: String? {
        switch screen.outcomeId {
        case SdkSidecarPresenceKeyOutcomeNotConfirmed:
            return PresenceWords.text(screen.outcomePresenceId) ?? sidecarText("approval_key_refused")
        case SdkSidecarPresenceKeyOutcomeRefused: return sidecarText("approval_outcome_refused")
        // the card says the rest
        default: return nil
        }
    }

    private func end(_ other: ApprovalKeyScreen.Other) -> KitEnd {
        if screen.changingKey == other.id {
            return .busy
        }
        return screen.canRemove ? .act(removal(of: other)) : .none
    }

    private func askToAdd(_ add: @escaping () -> Void) {
        confirmation = KitConfirmation(
            title: sidecarText("private_add_key"),
            message: ApprovalKeyWords.end ?? ApprovalKeyWords.use,
            action: KitAction(label: sidecarText("add"), run: add)
        )
    }

    private func removal(of other: ApprovalKeyScreen.Other?) -> KitAction {
        KitAction(label: sidecarText("approval_event_remove"), isDanger: true, isEnabled: screen.canRemove && isIdle) {
            confirmation = KitConfirmation(
                title: sidecarText("approval_key_remove"),
                message: KitRules.facts([other?.deviceName, sidecarText("approval_key_remove_body")]) ?? "",
                action: KitAction(label: sidecarText("approval_event_remove"), isDanger: true) {
                    controller?.remove(other)
                }
            )
        }
    }
}

private enum ApprovalKeyWords {
    /// What a key here is for, and how the device checks the person.
    static var use: String {
        #if os(macOS)
        return sidecarText("approval_key_none_computer")
        #else
        return sidecarText("approval_key_none")
        #endif
    }

    /// What takes the key away; nil on a Mac, whose key outlives a change of
    /// the password.
    static var end: String? {
        #if os(macOS)
        return nil
        #else
        return sidecarText("approval_key_passcode") + "\n" + sidecarText("approval_key_only_device")
        #endif
    }
}
