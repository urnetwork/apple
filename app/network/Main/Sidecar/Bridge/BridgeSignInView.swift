//
//  BridgeSignInView.swift
//  URnetwork
//
//  A public name's sign-in (DESIGN-UI BR5): who gets in, whether visitors pay
//  for data, which paths ask, and who is invited, all saved together.
//

import SwiftUI
import URnetworkSdk

struct BridgeSignInView: View {
    let host: String
    let port: Int64

    var body: some View {
        SidecarScreen(pageId: "\(host):\(port)", open: { BridgeSignInController($0, host: host, port: port) }) { screen, controller in
            BridgeSignInPage(host: host, screen: screen ?? BridgeSignInScreen(), controller: controller)
        }
    }
}

private struct BridgeSignInPage: View {
    @Environment(\.openURL) private var openURL

    let host: String
    let screen: BridgeSignInScreen
    let controller: BridgeSignInController?

    /// what the visitor's app receives, told in full in the docs
    private static let claimsUrl = URL(string: "https://ur.io/docs/sign-in-with-urnetwork#visitor-tokens")

    private var isFree: Bool { screen.fixedId.isEmpty && controller != nil }

    var body: some View {
        KitScreen(
            title: sidecarAddress(screen.host.isEmpty ? host : screen.host),
            menu: screen.isEdited
                ? [KitAction(label: String(localized: "Cancel")) { controller?.revert() }]
                : []
        ) {
            KitRead(
                shown: screen.shown,
                words: .page(
                    empty: sidecarText("bridge_no_matching"),
                    failed: sidecarText("bridge_list_unavailable")
                ),
                onRetry: { controller?.refresh() }
            ) {
                KitOutcome(screen.isEditDropped ? sidecarText("team_error_changed") : nil)
                // "off" alone would say that nobody pays any more
                KitPageNote(screen.isEndingCharges ? sidecarText("bridge_visitor_pending") : nil)
                audience
                if screen.isSignInOn {
                    pays
                    routes
                    if screen.audienceId == SdkSidecarBridgeAudienceInvited {
                        invites
                    }
                }
                KitPageNote(screen.canEditRules ? nil : BridgeSignInWords.rules(screen.rulesReasonId))
                if screen.isSignInOn, let url = Self.claimsUrl {
                    KitSection {
                        KitGroup {
                            KitRow(
                                title: String(localized: "Learn more"),
                                supporting: sidecarText("bridge_visitor_token"),
                                end: .go(),
                                isWhole: true,
                                action: { openURL(url) }
                            )
                        }
                    }
                }
            }
        }
        .kitFoot(isShown: screen.hasSave) {
            TeamFoot(
                note: nil,
                action: KitAction(label: String(localized: "Save"), isEnabled: screen.canSave && controller != nil) {
                    controller?.askSave()
                }
            )
        }
        .sidecarSheet(save, id: { "\($0.id)" }, onClose: { save.map { controller?.close($0) } }) { save in
            BridgeSaveSheet(save: save, controller: controller)
        }
        // one that went through at once has nothing left to say
        .kitOnChange(of: doneSaveId) { _ in
            if let save = screen.save, save.stateId == SdkSidecarBridgeStepDone {
                controller?.close(save)
            }
        }
    }

    private var doneSaveId: Int64? {
        screen.save.flatMap { $0.stateId == SdkSidecarBridgeStepDone ? $0.id : nil }
    }

    private var save: BridgeSignInScreen.Save? {
        screen.save.flatMap { $0.stateId == SdkSidecarBridgeStepDone ? nil : $0 }
    }

    @ViewBuilder
    private var audience: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("bridge_visitor_sign_in"),
                    supporting: BridgeSignInWords.fixed(screen.fixedId),
                    end: .toggle(isOn: screen.isSignInOn) { controller?.set(isSignInOn: $0) },
                    isEnabled: isFree,
                    isWhole: true
                )
            }
        }
        KitSection {
            KitChoice(
                label: sidecarText("bridge_visitor_sign_in"),
                options: options(
                    screen.isSignInOn ? BridgeSignInWords.signInAudiences : BridgeSignInWords.openAudiences,
                    BridgeSignInWords.audience
                ),
                selected: screen.audienceId,
                onSelect: { controller?.set(audienceId: $0) }
            )
        }
    }

    private var pays: some View {
        KitSection(title: sidecarText("bridge_visitor_pays")) {
            KitChoice(
                label: sidecarText("bridge_visitor_pays"),
                options: options(BridgeSignInWords.pays, BridgeSignInWords.pay),
                selected: screen.visitorsPayId,
                onSelect: { controller?.set(visitorsPayId: $0) }
            )
        }
    }

    @ViewBuilder
    private var routes: some View {
        KitSection(title: sidecarText("bridge_visitor_routes")) {
            if !screen.routes.isEmpty {
                KitGroup {
                    ForEach(screen.routes) { route in
                        KitRow(
                            title: sidecarAddress(route.id),
                            supporting: BridgeSignInWords.route(route.modeId),
                            end: screen.canEditRules ? .menu(acts(on: route), label: route.id) : .none
                        )
                    }
                }
            }
        }
        if screen.canEditRules {
            BridgeAddField(
                label: sidecarText("bridge_visitor_path"),
                error: BridgeSignInWords.field(screen.routeErrorId),
                heldCount: screen.routes.count,
                onAdd: { controller?.addRoute($0) }
            )
        }
    }

    @ViewBuilder
    private var invites: some View {
        KitSection(title: sidecarText("bridge_visitor_invited")) {
            if !screen.invites.isEmpty {
                KitGroup {
                    ForEach(screen.invites, id: \.self) { email in
                        KitRow(
                            title: sidecarAddress(email),
                            end: screen.canEditRules
                                ? .act(KitAction(label: String(localized: "Remove"), isDanger: true) {
                                    controller?.removeInvite(email)
                                })
                                : .none,
                            isWhole: true
                        )
                        .privacySensitive()
                    }
                }
            }
        }
        if screen.canEditRules {
            BridgeAddField(
                label: String(localized: "Email"),
                error: BridgeSignInWords.field(screen.inviteErrorId),
                heldCount: screen.invites.count,
                onAdd: { controller?.addInvites($0) }
            )
        }
    }

    private func acts(on route: BridgeSignInScreen.Route) -> [KitAction] {
        let modes = BridgeSignInWords.routeModes
            .filter { $0 != route.modeId }
            .map { modeId in
                KitAction(label: BridgeSignInWords.route(modeId) ?? "") { controller?.set(route, modeId: modeId) }
            }
        guard !route.isFixed else { return modes }
        return modes + [KitAction(label: String(localized: "Remove"), isDanger: true) { controller?.remove(route) }]
    }

    private func options(_ ids: [String], _ words: (String) -> String?) -> [KitOption<String>] {
        ids.map { KitOption(id: $0, label: words($0) ?? "", isEnabled: isFree) }
    }
}

/// A field for one more: what was typed stays until it was taken.
private struct BridgeAddField: View {
    let label: String
    let error: String?
    let heldCount: Int
    let onAdd: (String) -> Void

    @State private var text = ""

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                TeamField(label: label, text: $text, kind: .address, error: error, onSubmit: add)
                KitButton(action: KitAction(label: sidecarText("add"), isEnabled: !isEmpty, run: add))
            }
        }
        .kitOnChange(of: heldCount) { _ in text = "" }
    }

    private func add() {
        if !isEmpty {
            onAdd(text)
        }
    }
}

/// The save, asked first with each part of it, and then what became of each
/// when it isn't done at once.
private struct BridgeSaveSheet: View {
    let save: BridgeSignInScreen.Save
    let controller: BridgeSignInController?

    private var isAsked: Bool { save.stateId == SdkSidecarBridgeStepConfirm }

    private var canSaveAgain: Bool {
        isAsked || save.stateId == SdkSidecarBridgeSaveApproval || save.stateId == SdkSidecarBridgeSaveCharges
    }

    var body: some View {
        KitSheet(
            heading: sidecarText("bridge_visitor_sign_in"),
            request: AnyHashable([message] + save.parts.map(\.id))
        ) {
            KitSection {
                KitPlainText(text: message)
            }
            KitSection(note: save.approvalId.isEmpty
                ? nil
                : sidecarText("bridge_visitor_approval_command", sidecarAddress(save.approvalId))) {
                KitGroup {
                    ForEach(save.parts) { part in
                        // while it is asked, the parts are what it would change
                        KitRow(
                            title: BridgeSignInWords.part(part.id),
                            end: isAsked ? .none : BridgeSignInWords.end(of: part)
                        )
                    }
                }
            }
        } foot: {
            if canSaveAgain || save.isWorking {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !save.isWorking) {
                        controller?.close(save)
                    },
                    primary: KitAction(
                        label: String(localized: "Save"), isDanger: save.endsCharges, needsAll: true
                    ) { controller?.confirm(save) },
                    isBusy: save.isWorking
                )
            } else {
                TeamDone { controller?.close(save) }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(save.isWorking)
    }

    private var message: String {
        switch save.stateId {
        case SdkSidecarBridgeSaveApproval: return String(localized: "Waiting for approval")
        case SdkSidecarBridgeSaveCharges: return sidecarText("bridge_visitor_pending")
        case SdkSidecarBridgeStepChanged: return sidecarText("team_error_changed")
        case SdkSidecarBridgeStepFailed: return sidecarText("connected_apps_unconfirmed")
        default: return sidecarText(save.endsCharges ? "bridge_visitor_cutover" : "bridge_save_effect")
        }
    }
}

enum BridgeSignInWords {
    static let signInAudiences = [
        SdkSidecarBridgeAudienceMembers,
        SdkSidecarBridgeAudienceDevices,
        SdkSidecarBridgeAudienceAccounts,
        SdkSidecarBridgeAudienceInvited,
    ]
    static let openAudiences = [SdkSidecarBridgeAudienceLink, SdkSidecarBridgeAudiencePublic]
    static let pays = [SdkSidecarBridgePayOff, SdkSidecarBridgePayAsk, SdkSidecarBridgePayRequired]
    static let routeModes = [SdkSidecarBridgeRouteRequired, SdkSidecarBridgeRouteOptional, SdkSidecarBridgeRoutePublic]

    static func audience(_ id: String) -> String? {
        switch id {
        case SdkSidecarBridgeAudienceMembers: return sidecarText("bridge_visitor_members")
        case SdkSidecarBridgeAudienceDevices: return sidecarText("bridge_visitor_device")
        case SdkSidecarBridgeAudienceAccounts: return sidecarText("bridge_visitor_accounts")
        case SdkSidecarBridgeAudienceInvited: return sidecarText("bridge_visitor_invited")
        case SdkSidecarBridgeAudienceLink: return sidecarText("bridge_visitor_link")
        case SdkSidecarBridgeAudiencePublic: return sidecarText("bridge_visitor_public")
        default: return nil
        }
    }

    /// Why the paths and the invites aren't this person's to change here.
    static func rules(_ reasonId: String) -> String {
        switch reasonId {
        case SdkSidecarBridgeRulesRole: return sidecarText("team_reason_role")
        default: return sidecarText("bridge_visitor_writer")
        }
    }

    static func pay(_ id: String) -> String? {
        switch id {
        case SdkSidecarBridgePayOff: return String(localized: "Off")
        case SdkSidecarBridgePayAsk: return sidecarText("bridge_visitor_ask")
        case SdkSidecarBridgePayRequired: return sidecarText("bridge_visitor_required")
        default: return nil
        }
    }

    static func route(_ id: String) -> String? {
        switch id {
        case SdkSidecarBridgeRouteRequired: return sidecarText("bridge_visitor_required")
        case SdkSidecarBridgeRouteOptional: return sidecarText("bridge_visitor_optional")
        case SdkSidecarBridgeRoutePublic: return sidecarText("bridge_visitor_public")
        default: return nil
        }
    }

    /// Why who gets in can't be changed on this device; nil where it can.
    static func fixed(_ id: String) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarBridgeFixedNotPublisher: return sidecarText("bridge_visitor_publisher")
        case SdkSidecarBridgeFixedNotGranted: return sidecarText("bridge_visitor_grant")
        case SdkSidecarBridgeFixedExpired: return String(localized: "Expired")
        default: return sidecarText("bridge_publish_unavailable")
        }
    }

    static func field(_ errorId: String) -> String? {
        switch errorId {
        case SdkSidecarBridgeFieldHeld: return sidecarText("bridge_field_held")
        case SdkSidecarBridgeFieldFull: return sidecarText("bridge_field_full")
        case SdkSidecarBridgeFieldInvalid: return sidecarText("bridge_field_invalid")
        default: return nil
        }
    }

    static func part(_ id: String) -> String {
        switch id {
        case SdkSidecarBridgePartInvites: return sidecarText("bridge_visitor_invited")
        case SdkSidecarBridgePartRoutes: return sidecarText("bridge_visitor_routes")
        default: return sidecarText("bridge_visitor_sign_in")
        }
    }

    static func end(of part: BridgeSignInScreen.Save.Part) -> KitEnd {
        switch part.stateId {
        case SdkSidecarBridgeStepDone:
            return .status(.good, sidecarText("bridge_visitor_saved"))
        case SdkSidecarBridgeStepWorking:
            return .busy
        case SdkSidecarBridgeSaveApproval, SdkSidecarBridgeSaveCharges:
            return .status(.waiting, String(localized: "Waiting"))
        default:
            return .status(.idle, sidecarText("bridge_part_unsaved"))
        }
    }
}
