//
//  BotAgentAddress.swift
//  URnetwork
//
//  On an agent's page (DESIGN-UI T8): the email address of its own, which the
//  person makes and deletes. A network without mail has no such part.
//

import SwiftUI
import URnetworkSdk

struct BotAgentAddress: View {
    let name: String
    /// the agent has ended
    let isEnded: Bool

    var body: some View {
        SidecarScreen(isPart: true, open: { BotAgentAddressController($0, name: name) }) { screen, controller in
            BotAgentAddressPart(screen: screen, isEnded: isEnded, controller: controller)
        }
        // the address of another one has a controller of its own
        .id(name)
    }
}

private struct BotAgentAddressPart: View {
    let screen: BotAgentAddressScreen?
    let isEnded: Bool
    let controller: BotAgentAddressController?

    @State private var confirmation: KitConfirmation?

    private var said: String? { screen.flatMap { BotAgentAddressWords.task($0.task) } }

    var body: some View {
        // a part of a page has to draw a view at all times
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: 0)
                .accessibilityHidden(true)
            if let screen, BotAgentAddressWords.isDrawn(screen, isEnded: isEnded) {
                KitSection(title: sidecarText("burner_agent_address")) {
                    KitRead(
                        shown: screen.shown,
                        words: .page(
                            empty: sidecarText("burner_unavailable"), failed: sidecarText("burner_unavailable")
                        ),
                        onRetry: { controller?.retry() }
                    ) {
                        VStack(alignment: .leading, spacing: KitSpace.m) {
                            address(screen)
                            if let said {
                                KitNote(text: said, tone: .caution)
                            }
                        }
                    }
                }
            }
        }
        .kitConfirmation($confirmation)
        .kitOnChange(of: said) { said in
            if let said { KitAnnouncement.say(said) }
        }
    }

    @ViewBuilder
    private func address(_ screen: BotAgentAddressScreen) -> some View {
        if screen.stateId == SdkSidecarAgentMailAddressOwn {
            KitGroup {
                KitRow(
                    title: burnerAddress(screen.address), supporting: sidecarText("burner_agent_address_line"),
                    end: .act(KitAction(label: String(localized: "Copy")) { KitCopy.copy(screen.address) }),
                    isWhole: true
                )
            }
            .privacySensitive()
            if screen.canDelete || screen.isRunning(SdkSidecarAgentMailAddressTaskDelete) {
                KitButton(
                    action: delete(screen), weight: .text,
                    isBusy: screen.isRunning(SdkSidecarAgentMailAddressTaskDelete)
                )
            }
        } else if let words = BotAgentAddressWords.none(screen) {
            KitPlainNote(text: words)
            if screen.stateId == SdkSidecarAgentMailAddressNone {
                KitPlainNote(text: sidecarText("burner_agent_address_line"))
            }
            if screen.canCreate || screen.isRunning(SdkSidecarAgentMailAddressTaskCreate) {
                KitButton(
                    action: create(screen), isBusy: screen.isRunning(SdkSidecarAgentMailAddressTaskCreate)
                )
                .privacySensitive()
            }
        }
    }

    private func create(_ screen: BotAgentAddressScreen) -> KitAction {
        let address = burnerAddress(screen.address)
        let label = sidecarText("burner_agent_address_create", address)
        return KitAction(label: label, isEnabled: screen.canCreate && controller != nil) {
            confirmation = KitConfirmation(
                title: sidecarText("burner_agent_address_create_ask", address),
                message: sidecarText("burner_agent_address_line"),
                action: KitAction(label: label) { controller?.create() }
            )
        }
    }

    private func delete(_ screen: BotAgentAddressScreen) -> KitAction {
        let label = sidecarText("burner_agent_address_delete")
        return KitAction(label: label, isDanger: true, isEnabled: screen.canDelete && controller != nil) {
            confirmation = KitConfirmation(
                title: sidecarText("burner_agent_address_delete_ask", burnerAddress(screen.address)),
                message: sidecarText("burner_agent_address_delete_line"),
                action: KitAction(label: label, isDanger: true) { controller?.delete() }
            )
        }
    }
}

enum BotAgentAddressWords {

    /// Nothing stands there until it is known that the network has mail. An
    /// agent that has ended only has an address to delete, never one to make.
    static func isDrawn(_ screen: BotAgentAddressScreen, isEnded: Bool) -> Bool {
        guard screen.shown.body == .content else { return false }
        switch screen.stateId {
        case "", SdkSidecarAgentMailAddressNoMail: return false
        case SdkSidecarAgentMailAddressOwn: return true
        default: return !isEnded
        }
    }

    /// Why the agent has no address of its own, nil where it has one.
    static func none(_ screen: BotAgentAddressScreen) -> String? {
        switch screen.stateId {
        case SdkSidecarAgentMailAddressNone: return sidecarText("burner_agent_address_none")
        case SdkSidecarAgentMailAddressTaken:
            return sidecarText("burner_agent_address_taken", burnerAddress(screen.address))
        case SdkSidecarAgentMailAddressRefused: return sidecarText("burner_agent_address_refused")
        default: return nil
        }
    }

    /// What the last act came to, nil for nothing to say. An answer that never
    /// came isn't a failure: the part says what stands.
    static func task(_ task: BurnerTask) -> String? {
        task.words(unknown: sidecarText("burner_group_write_unknown"), refused: burnerRefusal)
    }
}
