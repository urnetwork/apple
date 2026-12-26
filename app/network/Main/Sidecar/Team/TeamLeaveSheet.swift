//
//  TeamLeaveSheet.swift
//  URnetwork
//
//  Asks once before the person leaves the Team: what ends, what stays, and an
//  unsaved payout key offered a way out first. The sdk's controller and the
//  server check again as it sends.
//

import SwiftUI
import URnetworkSdk

struct TeamLeaveSheet: View {
    let onClose: () -> Void

    var body: some View {
        SidecarScreen(open: TeamLeaveController.init) { screen, controller in
            TeamLeavePage(screen: screen ?? TeamLeaveScreen(), controller: controller, onClose: onClose)
        }
    }
}

private struct TeamLeavePage: View {
    @EnvironmentObject private var deviceManager: DeviceManager
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject private var snackbarManager: UrSnackbarManager
    @Environment(\.sidecarSignIn) private var signIn

    let screen: TeamLeaveScreen
    let controller: TeamLeaveController?
    let onClose: () -> Void

    @State private var isKeyUnsaved = false
    @State private var confirmation: KitConfirmation?

    private var isConfirming: Bool {
        screen.stateId == SdkSidecarTeamStepConfirm || screen.isSending
    }

    var body: some View {
        KitSheet(heading: TeamLeaveWords.title(screen), request: isConfirming ? AnyHashable(screen.id) : nil) {
            if screen.stateId == SdkSidecarTeamStepChecking {
                KitSkeleton(count: 3)
                    .padding(.top, KitSpace.gap(.block))
            }
            if isConfirming {
                KitSection {
                    ForEach(TeamLeaveWords.effects(screen), id: \.self) { KitPlainText(text: $0) }
                }
                if isKeyUnsaved {
                    KitSection {
                        KitAttention(
                            title: sidecarText("team_leave_key_warning"),
                            actions: [
                                KitAction(label: String(localized: "Back up first"), isEnabled: !screen.isSending) {
                                    onClose()
                                    deepLinkRouter.openEarningsKeyScreen()
                                },
                            ]
                        )
                    }
                }
            }
            if let error = TeamLeaveWords.error(screen) {
                KitSection {
                    KitMessage(text: error, isInCard: true)
                        .onAppear { KitAnnouncement.say(error) }
                }
            }
        } foot: {
            foot
        }
        .kitConfirmation($confirmation)
        .privacySensitive()
        .interactiveDismissDisabled(screen.isSending)
        .kitOnChange(of: screen.networkId) { readKey(of: $0) }
        .onAppear { readKey(of: screen.networkId) }
    }

    @ViewBuilder
    private var foot: some View {
        switch screen.stateId {
        case SdkSidecarTeamStepConfirm, SdkSidecarTeamStepSending, SdkSidecarTeamStepDone:
            KitButtonPair(
                secondary: KitAction(
                    label: String(localized: "Cancel"), isEnabled: !screen.isSending, run: onClose
                ),
                primary: KitAction(
                    label: sidecarText("team_leave_action"),
                    isDanger: true,
                    isEnabled: screen.canConfirm && controller != nil,
                    needsAll: true,
                    run: send
                ),
                isBusy: screen.isSending
            )
        case SdkSidecarTeamStepFailed:
            KitButtonPair(secondary: close, primary: again)
        case SdkSidecarTeamStepUnknown:
            KitButtonPair(
                secondary: close,
                primary: KitAction(label: sidecarText("team_leave_check_again")) { controller?.retry() }
            )
        default:
            KitButton(action: close, isFullWidth: true)
        }
    }

    private var close: KitAction {
        KitAction(label: String(localized: "Close"), run: onClose)
    }

    /// After an old sign-in, the new one comes first.
    private var again: KitAction {
        if screen.errorId == SdkSidecarTeamErrorSignInAgain, let signIn {
            return KitAction(label: String(localized: "Sign in")) { confirmation = signIn.again }
        }
        return KitAction(label: String(localized: "Try again")) { controller?.retry() }
    }

    /// The keychain is read off the main actor.
    private func readKey(of networkId: String) {
        guard !networkId.isEmpty else { return }
        readOnDeviceWorkQueue(BittensorLocalKeyStore.queue, {
            BittensorLocalKeyStore.shared.needsBackup(networkId: networkId)
        }) { isKeyUnsaved = $0 }
    }

    /// Leaving also ends the sign-in on this device, whether or not this page
    /// still shows, but never another one made since. Nothing that the device
    /// keeps of the Team is erased.
    private func send() {
        let deviceManager = deviceManager
        let snackbarManager = snackbarManager
        let signIn = deviceManager.deletingSignIn
        let words = sidecarText("team_left", sidecarName(screen.networkName))
        controller?.confirm(screen) { networkId in
            DispatchQueue.main.async {
                guard signIn.isOf(networkId), deviceManager.leaveTeam(signIn) else { return }
                snackbarManager.showSnackbar(message: words)
            }
        }
    }
}

enum TeamLeaveWords {
    static func title(_ screen: TeamLeaveScreen) -> String {
        screen.networkName.isEmpty
            ? sidecarText("team_leave_action") : sidecarText("team_leave_title", sidecarName(screen.networkName))
    }

    /// What ends and what stays. That keys changed, that data was erased or
    /// that files on this device are gone is not so, and never said.
    static func effects(_ screen: TeamLeaveScreen) -> [String] {
        [
            sidecarText("team_leave_access"),
            sidecarText("team_leave_keeps"),
            sidecarText("team_leave_keys_change"),
            sidecarText("team_leave_return"),
            screen.isSigner ? sidecarText("team_leave_signs") : nil,
            0 < screen.waitingCount ? sidecarText("team_leave_waiting", screen.waitingCount) : nil,
        ].compactMap { $0 }
    }

    /// Why it can't be done, or wasn't; nil for no error.
    static func error(_ screen: TeamLeaveScreen) -> String? {
        if screen.stateId == SdkSidecarTeamStepUnknown {
            return sidecarText("team_leave_error_unknown")
        }
        switch screen.errorId {
        case "": return screen.stateId == SdkSidecarTeamStepFailed ? sidecarText("team_leave_error_failed") : nil
        case SdkSidecarTeamErrorLastOwner: return sidecarText("team_leave_error_last_owner")
        case SdkSidecarTeamErrorAdminsUnsigned: return sidecarText("team_leave_error_admins_unsigned")
        case SdkSidecarTeamErrorTooFewAdmins: return sidecarText("team_leave_error_too_few_admins")
        case SdkSidecarTeamErrorChanged: return sidecarText("team_leave_error_changed")
        case SdkSidecarTeamErrorOffline: return sidecarText("team_leave_error_offline")
        case SdkSidecarTeamErrorSignInAgain: return String(localized: "Sign in again, then try once more.")
        case SdkSidecarTeamErrorUnknown: return sidecarText("team_leave_error_unknown")
        default: return sidecarText("team_leave_error_failed")
        }
    }
}
