//
//  StorageEnclaveNotice.swift
//  URnetwork
//
//  That the network's storage is closed in its enclave, or soon will be, with
//  the one button that helps: over Bot's sessions and on top of the storage.
//

import SwiftUI
import URnetworkSdk

struct StorageEnclaveNotice: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let line: StorageEnclaveLine
    let controller: StorageEnclaveController?
    /// the computer's page among the person's cloud machines, by its key
    let onMachine: (String) -> Void
    let onMove: () -> Void

    var body: some View {
        if let title = StorageEnclaveWords.line(line) {
            let details = StorageEnclaveWords.details(line)
            KitSection {
                KitAttentionCard(title: title, request: AnyHashable([title] + details)) {
                    ForEach(details, id: \.self) { detail in
                        Text(verbatim: detail)
                            .font(themeManager.currentTheme.kitDetailFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                    }
                    if line.isOpening {
                        ProgressView()
                            .controlSize(.small)
                            // the line says it
                            .accessibilityHidden(true)
                    }
                } acts: {
                    if line.act != nil || !line.machineKey.isEmpty {
                        acts
                    }
                }
            }
        }
    }

    private var acts: some View {
        KitFlow(gap: KitSpace.s) {
            if let act = line.act {
                KitButton(
                    action: KitAction(label: StorageEnclaveWords.act(act, line), isEnabled: controller != nil) {
                        press(act)
                    },
                    isBusy: line.isUnlocking
                )
            }
            if !line.machineKey.isEmpty {
                KitButton(
                    action: KitAction(label: sidecarText("cloud_machines_title")) { onMachine(line.machineKey) },
                    weight: .text
                )
            }
        }
    }

    private func press(_ act: StorageEnclaveLine.Act) {
        switch act {
        case .unlock, .update: controller?.unlock()
        case .signIn: controller?.signIn()
        case .cancelSignIn: controller?.cancelSignIn()
        case .move: onMove()
        }
    }
}

enum StorageEnclaveWords {
    /// Nil where nothing is to be said, for a state that this build doesn't
    /// know, and where the sentence names a cloud that this device doesn't.
    static func line(_ line: StorageEnclaveLine) -> String? {
        if line.stateId == SdkSidecarStorageEnclaveLockedElsewhere {
            return sidecarText("enclave_reopen_locked_elsewhere")
        }
        guard !line.cloudId.isEmpty else { return nil }
        let cloud = CloudWords.name(line.cloudId)
        switch line.stateId {
        case SdkSidecarStorageEnclaveLocked: return sidecarText("enclave_reopen_locked", cloud)
        case SdkSidecarStorageEnclaveOpening: return sidecarText("enclave_reopen_opening", cloud)
        case SdkSidecarStorageEnclaveReady: return sidecarText("enclave_reopen_ready", cloud)
        case SdkSidecarStorageEnclaveSilent: return sidecarText("enclave_reopen_silent", cloud)
        case SdkSidecarStorageEnclaveEnding:
            return line.endsAt.map { sidecarText("enclave_reopen_ending", cloud, StorageWords.day($0)) }
        case SdkSidecarStorageEnclaveMoveOut:
            return line.endsAt.map { sidecarText("enclave_reopen_move_out", cloud, StorageWords.day($0)) }
        default: return nil
        }
    }

    /// Why the last try didn't open it, and that a sign-in waits in the
    /// browser.
    static func details(_ line: StorageEnclaveLine) -> [String] {
        [
            line.errorId.isEmpty ? nil : error(line.errorId, cloudId: line.cloudId),
            line.isSigningIn ? sidecarText("sign_in_finish_in_browser") : nil,
        ].compactMap { $0 }
    }

    /// Never the words that came with it.
    static func error(_ errorId: String, cloudId: String) -> String {
        switch errorId {
        case SdkSidecarStorageEnclaveErrorOlder: return sidecarText("enclave_reopen_error_older")
        case SdkSidecarStorageEnclaveErrorOther: return sidecarText("enclave_reopen_error_other")
        case SdkSidecarStorageEnclaveErrorSigner: return sidecarText("enclave_reopen_error_signer")
        case SdkSidecarStorageEnclaveErrorMoved: return sidecarText("enclave_reopen_error_moved")
        case SdkSidecarStorageEnclaveErrorDone, SdkSidecarStorageEnclaveErrorLate:
            return sidecarText("enclave_reopen_error_again")
        case SdkSidecarCloudErrorEvidence: return sidecarText("enclave_reopen_error_evidence")
        default: return CloudWords.error(errorId, text: "", cloudId: cloudId)
        }
    }

    static func act(_ act: StorageEnclaveLine.Act, _ line: StorageEnclaveLine) -> String {
        switch act {
        case .unlock: return sidecarText("enclave_reopen_unlock")
        case .update: return sidecarText("enclave_reopen_update")
        case .signIn: return sidecarText("enclave_reopen_sign_in", CloudWords.name(line.cloudId))
        case .cancelSignIn: return String(localized: "Cancel")
        case .move: return sidecarText("storage_move_title")
        }
    }
}
