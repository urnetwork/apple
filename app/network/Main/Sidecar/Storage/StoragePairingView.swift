//
//  StoragePairingView.swift
//  URnetwork
//
//  Storage > Paired devices (DESIGN-UI ST18): the devices this one pairs with
//  while each keeps its own storage.
//

import SwiftUI
import URnetworkSdk

struct StoragePairingView: View {
    var body: some View {
        SidecarDetailScreen(
            open: StoragePairingController.init,
            detailId: { $0.number?.key },
            onCloseDetail: { $0.closeNumber() }
        ) { screen, controller in
            StoragePairingList(screen: screen ?? StoragePairingScreen(), controller: controller)
        } detail: { screen, controller in
            if let number = screen.number {
                PairingNumberPage(
                    number: number, isConfirming: screen.actingKey == number.key, controller: controller
                )
            }
        }
    }
}

private struct StoragePairingList: View {
    let screen: StoragePairingScreen
    let controller: StoragePairingController?

    @State private var confirmation: KitConfirmation?

    var body: some View {
        let pairs = screen.canPair != false
        let words = KitReadWords.page(empty: sidecarText("storage_pair_none"), failed: sidecarText("storage_unread"))
        KitWindowList(
            rows: pairs ? screen.rows : SidecarRows(),
            newest: .first,
            failed: words.failed,
            group: { Self.groupName($0.groupId) },
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() }
        ) { device in
            KitRow(
                title: PairingWords.name(device.name),
                supporting: KitRules.facts([PairingWords.state(device), device.since.map { sidecarWhen($0) }]),
                end: end(device)
            )
        } head: {
            StorageNotice(id: screen.noticeId, text: screen.noticeText) { controller?.dismissNotice() }
            KitPageNote(pairs ? sidecarText("storage_pair_intro") : PairingWords.reason(screen.reasonId))
            KitOutcome(screen.isOpen ? sidecarText("storage_pair_open") : nil)
            if pairs {
                KitRead(shown: screen.shown, words: words, onRetry: { controller?.refresh() }) {}
                    .padding(.top, KitSpace.gap(.block))
            }
        }
        .kitPage(
            title: sidecarText("storage_pair_title"),
            primary: screen.canPair == true && !screen.isOpen
                ? KitAction(label: sidecarText("storage_pair_start")) { controller?.openPairing() }
                : nil,
            isBusy: screen.isOpening
        )
        .kitConfirmation($confirmation)
    }

    private static func groupName(_ id: String) -> String {
        switch id {
        case SdkSidecarPairingGroupWaiting: return sidecarText("bot_work_waiting")
        case SdkSidecarPairingGroupPaired: return sidecarText("storage_pair_paired")
        case SdkSidecarPairingGroupCandidate: return sidecarText("storage_pair_nearby")
        case SdkSidecarPairingGroupEnded: return sidecarText("storage_pair_ended")
        default: return id
        }
    }

    private func end(_ device: StoragePairingScreen.Device) -> KitEnd {
        if device.id == screen.actingKey {
            return .busy
        }
        switch device.actionId {
        case SdkSidecarPairingActionOffer:
            return .act(KitAction(label: sidecarText("storage_pair_act")) { controller?.offer(device) })
        case SdkSidecarPairingActionCompare:
            return .act(KitAction(label: sidecarText("storage_pair_compare")) { controller?.compare(device) })
        case SdkSidecarPairingActionUnpair:
            let unpair = KitAction(label: sidecarText("storage_pair_unpair"), isDanger: true) { controller?.unpair(device) }
            return .act(KitAction(label: unpair.label, isDanger: true) {
                confirmation = KitConfirmation(
                    title: sidecarText("storage_pair_unpair_title", sidecarName(PairingWords.name(device.name))),
                    message: sidecarText("storage_pair_unpair_body"),
                    action: unpair
                )
            })
        default:
            return .none
        }
    }
}

/// The number both devices show. Only the person can say that they are the
/// same.
private struct PairingNumberPage: View {
    let number: StoragePairingScreen.Number
    let isConfirming: Bool
    let controller: StoragePairingController?

    var body: some View {
        KitScreen(title: sidecarText("storage_pair_compare")) {
            KitPageNote(sidecarText("storage_pair_check", sidecarName(PairingWords.name(number.deviceName))))
            KitSection {
                KitCode(text: number.text)
            }
        }
        .kitFoot {
            KitButtonPair(
                secondary: KitAction(
                    label: sidecarText("storage_pair_mismatch"), isEnabled: !isConfirming && controller != nil
                ) { controller?.confirm(number, matches: false) },
                primary: KitAction(label: sidecarText("storage_pair_match"), isEnabled: controller != nil) {
                    controller?.confirm(number, matches: true)
                },
                isBusy: isConfirming
            )
        }
    }
}

private enum PairingWords {
    static func name(_ name: String) -> String {
        name.isEmpty ? sidecarText("remote_harnesses_unnamed") : name
    }

    static func reason(_ id: String) -> String {
        switch id {
        case SdkSidecarPairingReasonIndexer: return sidecarText("storage_pair_replaced")
        case SdkSidecarPairingReasonHosted: return sidecarText("storage_hosted_line")
        default: return sidecarText("storage_unread")
        }
    }

    static func state(_ device: StoragePairingScreen.Device) -> String? {
        if device.isEndingWaiting {
            return sidecarText("storage_pair_wait")
        }
        if device.stateId == "incoming" {
            return sidecarText("storage_pair_asks")
        }
        if device.groupId == SdkSidecarPairingGroupWaiting && device.actionId.isEmpty {
            return sidecarText("storage_pair_wait")
        }
        return device.receivesMail ? sidecarText("storage_pair_mail") : nil
    }
}
