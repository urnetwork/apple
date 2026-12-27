//
//  TeamDeletionSheet.swift
//  URnetwork
//
//  Asks once before the Team is deleted: its exact name typed, and an unsaved
//  payout key offered a way out first. The controller checks the name, the role
//  and the sign-in again as it sends.
//

import SwiftUI
import URnetworkSdk

struct TeamDeletionSheet: View {
    @EnvironmentObject private var deviceManager: DeviceManager
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject private var sidecarHost: SidecarHost

    let deletion: TeamScreen.Deletion
    let controller: TeamController?

    @State private var name = ""
    @State private var isKeyUnsaved = false

    private var isFailed: Bool { deletion.stateId == SdkSidecarTeamStepFailed }

    /// Done too: the sign-in ends with it, and this page with the sign-in.
    private var isSending: Bool {
        deletion.stateId == SdkSidecarTeamStepSending || deletion.stateId == SdkSidecarTeamStepDone
    }

    var body: some View {
        KitSheet(heading: sidecarText("team_delete_action"), request: AnyHashable(deletion.id)) {
            KitSection {
                KitPlainText(text: sidecarText("team_delete_effect", sidecarName(deletion.networkName)))
                if !isFailed {
                    KitPlainText(text: sidecarText("team_delete_storage"))
                }
            }
            if !isFailed {
                KitSection {
                    // a copy to keep. Deleting doesn't wait for it
                    KitButton(action: KitAction(label: sidecarText("takeout_before_delete"), isEnabled: !isSending) {
                        controller?.close(deletion)
                        deepLinkRouter.open(.place(.account([.sidecar(.storage(.takeout))])))
                    })
                }
            }
            if isKeyUnsaved {
                KitSection {
                    KitAttention(
                        title: sidecarText("team_delete_key_warning"),
                        actions: [
                            KitAction(label: String(localized: "Back up first"), isEnabled: !isSending) {
                                controller?.close(deletion)
                                deepLinkRouter.openEarningsKeyScreen()
                            },
                        ]
                    )
                }
            }
            if isFailed {
                KitPageNote(sidecarText("team_delete_failed"))
                KitPageNote(deletion.refusal?.message)
            } else {
                KitSection(note: sidecarText("delete_account_type_network_name", sidecarName(deletion.networkName))) {
                    TeamField(
                        label: String(localized: "Network name"),
                        text: $name,
                        kind: .address,
                        isEnabled: deletion.stateId == SdkSidecarTeamStepConfirm
                    )
                }
                .onChange(of: name) { controller?.set(deletion, name: $0) }
            }
        } foot: {
            if isFailed {
                TeamDone { controller?.close(deletion) }
            } else {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !isSending) {
                        controller?.close(deletion)
                    },
                    primary: confirm,
                    isBusy: isSending
                )
            }
        }
        .privacySensitive()
        .interactiveDismissDisabled(isSending)
        .onAppear(perform: readKey)
    }

    private var confirm: KitAction {
        KitAction(
            label: sidecarText("team_delete_action"),
            isDanger: true,
            isEnabled: deletion.canConfirm,
            needsAll: true,
            run: send
        )
    }

    /// The keychain is read off the main actor.
    private func readKey() {
        let networkId = deletion.networkId
        readOnDeviceWorkQueue(BittensorLocalKeyStore.queue, {
            BittensorLocalKeyStore.shared.needsBackup(networkId: networkId)
        }) { isKeyUnsaved = $0 }
    }

    /// The Team's end also ends the sign-in on this device, whether or not this
    /// page still shows, but never another one made since.
    private func send() {
        let deviceManager = deviceManager
        let host = sidecarHost
        let signIn = deviceManager.deletingSignIn
        controller?.confirm(deletion) { networkId in
            DispatchQueue.main.async {
                guard signIn.isOf(networkId) else { return }
                deviceManager.leaveDeletedNetwork(id: networkId, signIn, on: host)
            }
        }
    }
}
