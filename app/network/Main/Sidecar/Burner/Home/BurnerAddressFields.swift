//
//  BurnerAddressFields.swift
//  URnetwork
//
//  A form that makes an address: the person's first (B2) and a new inbox's
//  (B9). The controller checks the name, says what became of it, and lets
//  Create be pressed.
//

import SwiftUI
import URnetworkSdk

/// What a form that makes an address asks for.
struct BurnerAddressActions {
    let edit: (String) -> Void
    let checkAgain: () -> Void
    let create: () -> Void
}

/// The name before the @ with the network's domain after it, what is known of
/// it, and what the last try to make it came to. An address runs left to right
/// in every language.
struct BurnerAddressField: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let form: BurnerAddressForm
    let actions: BurnerAddressActions

    @State private var text = ""
    /// the last name the controller has: one it set itself isn't sent back
    @State private var known = ""

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            HStack(alignment: .bottom, spacing: KitSpace.s) {
                BurnerField(
                    label: sidecarText("burner_address_label"),
                    text: $text,
                    prompt: sidecarText("burner_name_hint"),
                    kind: .address,
                    isEnabled: !form.isCreating,
                    onSubmit: {
                        if form.canCreate {
                            actions.create()
                        }
                    }
                )
                if !form.suffix.isEmpty {
                    Text(verbatim: form.suffix)
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(minHeight: KitSpace.target)
                        .layoutPriority(-1)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            checkLine
            result
        }
        .onAppear(perform: fill)
        .kitOnChange(of: form.fillNumber) { _ in
            fill()
        }
        .onChange(of: text) { typed in
            let name = SdkSidecarMailNameOf(typed)
            guard name == typed else {
                // it comes here again with the name as it may be written
                text = name
                return
            }
            guard name != known else { return }
            known = name
            actions.edit(name)
        }
    }

    // the form's own text, a suggestion or none after it was used; what the
    // person types stays theirs
    private func fill() {
        known = form.text
        text = form.text
    }

    // its room is always there, so the button under it stays where it is
    private var checkLine: some View {
        HStack(spacing: KitSpace.s) {
            if let check = BurnerAddressWords.check(form.check) {
                BurnerLine(text: check.words, tone: check.tone)
                if form.check == SdkSidecarAddressCheckFailed {
                    KitButton(action: KitAction(label: String(localized: "Retry"), run: actions.checkAgain), weight: .text)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: KitSpace.icon, alignment: .leading)
        .onChange(of: form.check) { check in
            if check != SdkSidecarAddressCheckChecking, let check = BurnerAddressWords.check(check) {
                KitAnnouncement.say(check.words)
            }
        }
    }

    @ViewBuilder
    private var result: some View {
        if let result = BurnerAddressWords.result(form) {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                BurnerLine(text: result.words, tone: result.tone)
                if form.result == SdkSidecarAddressResultWaiting {
                    // the approval makes no address by itself
                    BurnerLine(text: sidecarText("burner_waiting_address_line"))
                }
            }
            .accessibilityElement(children: .combine)
            .onAppear { KitAnnouncement.say(result.words) }
            if form.result == SdkSidecarAddressResultWaiting {
                BurnerToApprovals()
            }
        }
    }
}

/// Under words that something waits for approval: the page where this device
/// decides it, or says which one does.
struct BurnerToApprovals: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    var body: some View {
        KitButton(
            action: KitAction(label: sidecarText("settings_pending_approvals")) {
                deepLinkRouter.open(.place(.account([.sidecar(.approvals(.pending))])))
            },
            weight: .text
        )
    }
}

extension BurnerAddressForm {
    /// The form's button. After the approval the same address is asked for
    /// again.
    func create(_ label: String, _ actions: BurnerAddressActions) -> KitAction {
        KitAction(
            label: result == SdkSidecarAddressResultWaiting ? String(localized: "Retry") : label,
            isEnabled: canCreate,
            run: actions.create
        )
    }
}

/// The person's choice for this device, off until they make it: an address
/// that waits for their approval is made as they give it, and a message goes
/// out.
struct BurnerSendWhenApprovedRow: View {
    let isOn: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        KitRow(
            title: sidecarText("burner_send_when_approved"),
            supporting: sidecarText("burner_send_when_approved_address"),
            end: .toggle(isOn: isOn, onChange: onChange)
        )
    }
}

enum BurnerAddressWords {
    /// What is known of the name typed, nil for nothing.
    static func check(_ check: String) -> (words: String, tone: KitTone)? {
        switch check {
        case SdkSidecarAddressCheckNone:
            return nil
        case SdkSidecarAddressCheckChecking:
            return (sidecarText("burner_check_checking"), .neutral)
        case SdkSidecarAddressCheckAvailable:
            return (sidecarText("available"), .good)
        case SdkSidecarAddressCheckTaken:
            return (sidecarText("burner_check_taken"), .danger)
        case SdkSidecarAddressCheckReserved:
            return (sidecarText("burner_check_reserved"), .danger)
        case SdkSidecarAddressCheckInvalid:
            return (sidecarText("burner_check_invalid"), .danger)
        case SdkSidecarAddressCheckFailed:
            return (sidecarText("burner_check_failed"), .caution)
        default:
            return (sidecarText("burner_check_not_available"), .danger)
        }
    }

    static func result(_ form: BurnerAddressForm) -> (words: String, tone: KitTone)? {
        switch form.result {
        case SdkSidecarAddressResultNone:
            return nil
        case SdkSidecarAddressResultWaiting:
            return (String(localized: "Waiting for approval"), .caution)
        case SdkSidecarAddressResultOnApproval:
            return (sidecarText("burner_approval_creates"), .caution)
        case SdkSidecarAddressResultRefused:
            return (refusal(form.resultErrorId), .danger)
        default:
            return (sidecarText("burner_create_unreadable"), .caution)
        }
    }

    /// Why an address wasn't made, by the sdk's id.
    static func refusal(_ errorId: String) -> String {
        switch errorId {
        case "MAIL_INVALID":
            return sidecarText("burner_check_invalid")
        case "MAIL_NO_MAILBOX":
            return sidecarText("burner_create_no_mailbox")
        case "MAIL_UNAVAILABLE":
            return sidecarText("burner_unavailable")
        case SdkSidecarMailErrorNotAllowed:
            return sidecarText("burner_create_not_allowed")
        default:
            // for one that is taken the line under the name says so
            return sidecarText("burner_create_refused")
        }
    }
}
