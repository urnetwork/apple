//
//  StorageEnclaveNotice.swift
//  URnetwork
//
//  That the network's storage is closed in its enclave, or soon will be, with
//  the one button that helps: over Bot's sessions, on top of the storage and
//  under what the page of a move says.
//

import SwiftUI
import URnetworkSdk

struct StorageEnclaveNotice: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let line: StorageEnclaveLine
    let controller: StorageEnclaveController?
    /// false on a page that has the button already
    var offersUnlock = true
    /// the computer's page among the person's cloud machines, by its key
    let onMachine: (String) -> Void
    /// nil on the page of the move itself
    var onMove: (() -> Void)?

    /// The one button that this page draws.
    private var act: StorageEnclaveLine.Act? {
        switch line.act {
        case .unlock where !offersUnlock: return nil
        case .move where onMove == nil: return nil
        default: return line.act
        }
    }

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
                    if act != nil || !line.machineKey.isEmpty {
                        acts
                    }
                }
            }
        }
    }

    private var acts: some View {
        KitFlow(gap: KitSpace.s) {
            if let act {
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
        case .move: onMove?()
        }
    }
}

enum StorageEnclaveWords {
    /// Nil where nothing is to be said, for a state that this build doesn't
    /// know, and where the sentence names a cloud that this device doesn't.
    static func line(_ line: StorageEnclaveLine) -> String? { sentence(line.stateId, line) }

    private static func sentence(_ stateId: String, _ line: StorageEnclaveLine) -> String? {
        if stateId == SdkSidecarStorageEnclaveLockedElsewhere {
            return sidecarText("enclave_reopen_locked_elsewhere")
        }
        guard !line.cloudId.isEmpty else { return nil }
        let cloud = CloudWords.name(line.cloudId)
        switch stateId {
        case SdkSidecarStorageEnclaveLocked: return sidecarText("enclave_reopen_locked", cloud)
        case SdkSidecarStorageEnclaveOpening: return sidecarText("enclave_reopen_opening", cloud)
        case SdkSidecarStorageEnclaveReady: return sidecarText("enclave_reopen_ready", cloud)
        case SdkSidecarStorageEnclaveSilent: return sidecarText("enclave_reopen_silent", cloud)
        case SdkSidecarStorageEnclaveEnding:
            return line.endsAt.map { sidecarText("enclave_reopen_ending", cloud, StorageWords.day($0)) }
        case SdkSidecarStorageEnclaveMoveOut:
            return line.endsAt.map { sidecarText("enclave_reopen_move_out", cloud, StorageWords.day($0)) }
        case SdkSidecarStorageEnclaveEnded:
            return line.endsAt.map { sidecarText("enclave_reopen_ended", cloud, StorageWords.day($0)) }
        default: return nil
        }
    }

    /// That it has to be moved out too, why the last try didn't open it, and
    /// that a sign-in waits in the browser.
    static func details(_ line: StorageEnclaveLine) -> [String] {
        [
            line.alsoMoveOut ? sentence(SdkSidecarStorageEnclaveMoveOut, line) : nil,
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
