//
//  SupportSheets.swift
//  URnetwork
//
//  What opens over the conversation: support's notice (DESIGN-UI S3), what the
//  person's agents may do here, and the erasure of their own record.
//

import SwiftUI
import URnetworkSdk

/// The notice whole: who reads what is sent, what could be exposed and what
/// stays private. Until the person has said that they understand it, it asks;
/// later it only shows. It closes by itself once they have.
struct SupportNoticeSheet: View {
    let text: DisclosureText
    let isBusy: Bool
    /// an SdkSidecarSupportNoticeError*
    let errorId: String
    let controller: SupportController?
    let onClose: () -> Void

    /// which of its editions the person sees
    private var edition: String { "\(text.textVersion) \(text.textRevision) \(text.locale)" }

    var body: some View {
        KitSheet(
            heading: text.isAcknowledged ? sidecarText("support_urnetwork") : sidecarText("support_first_title"),
            request: text.isAcknowledged ? nil : text.asked
        ) {
            KitOutcome(error)
            DisclosureSections(text: text)
        } foot: {
            if text.isAcknowledged {
                KitButton(action: KitAction(label: String(localized: "Close"), run: onClose), isFullWidth: true)
            } else {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Not now"), run: onClose),
                    primary: KitAction(
                        label: sidecarText("support_understand"), isEnabled: controller != nil, needsAll: true
                    ) { controller?.acknowledge(text) },
                    isBusy: isBusy
                )
            }
        }
        .onAppear { controller?.openedNotice(text) }
        .kitOnChange(of: edition) { _ in controller?.openedNotice(text) }
        .onChange(of: text.isAcknowledged) { isAcknowledged in
            if isAcknowledged {
                onClose()
            }
        }
    }

    private var error: String? {
        switch errorId {
        case "", SdkSidecarSupportNoticeErrorNone: return nil
        case SdkSidecarSupportNoticeErrorChanged: return sidecarText("support_notice_changed")
        default: return sidecarText("support_not_saved")
        }
    }
}

/// What the person's agents may do here (DESIGN-COMPUTE 28.6): the person's
/// own act in the app, which the notice says that they can take.
struct SupportAgentsSheet: View {
    let agents: SupportScreen.Agents
    let hasFailed: Bool
    let controller: SupportController?
    let onClose: () -> Void

    var body: some View {
        let policy = sidecarText("support_agents_policy")
        KitSheet(heading: sidecarText("support_agents")) {
            KitOutcome(hasFailed ? sidecarText("support_not_saved") : nil)
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("support_agents_write"),
                        supporting: agents.isWriteOff ? policy : nil,
                        end: .toggle(isOn: agents.mayWrite) {
                            controller?.setAgents(mayWrite: $0, mayAttach: agents.mayAttach)
                        },
                        isEnabled: !agents.isBusy && !agents.isWriteOff,
                        isWhole: true
                    )
                    KitRow(
                        title: sidecarText("support_agents_logs"),
                        supporting: agents.isAttachOff ? policy : nil,
                        end: .toggle(isOn: agents.mayAttach) {
                            controller?.setAgents(mayWrite: agents.mayWrite, mayAttach: $0)
                        },
                        isEnabled: !agents.isBusy && agents.mayWrite && !agents.isWriteOff && !agents.isAttachOff,
                        isWhole: true
                    )
                }
            }
            SupportAutomaticSection()
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Close"), run: onClose), isFullWidth: true)
        }
        .presentationDetents([.medium, .large])
    }
}

/// After a delete, the person's own record of the item: another question, how
/// it goes, and what a team keeps.
struct SupportErasureSheet: View {
    let erasure: SupportScreen.Erasure
    let controller: SupportController?

    var body: some View {
        let isOffered = erasure.stateId == SdkSidecarSupportErasureOffered
        let hasFailed = erasure.stateId == SdkSidecarSupportErasureFailed
        KitSheet(heading: sidecarText("support_erase_title")) {
            KitSection {
                KitPlainText(text: line)
            }
            KitPageNote(erasure.waits ? sidecarText("support_record_waiting") : nil)
            KitPageNote(0 < erasure.unreadCount ? sidecarText("support_record_unread") : nil)
            KitPageNote(erasure.isKeptByTeam ? sidecarText("support_erase_team") : nil)
        } foot: {
            if isOffered || hasFailed {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Not now")) { controller?.closeErasure() },
                    primary: KitAction(
                        label: hasFailed ? String(localized: "Retry") : sidecarText("support_erase"), isDanger: true
                    ) { controller?.eraseRecord(of: erasure) }
                )
            } else {
                KitButton(
                    action: KitAction(label: String(localized: "Close")) { controller?.closeErasure() }, isFullWidth: true
                )
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var line: String {
        switch erasure.stateId {
        case SdkSidecarSupportErasureOffered: return sidecarText("support_erase_text", erasure.entry)
        case SdkSidecarSupportErasureRuns: return sidecarText("support_erase_runs", erasure.entry)
        case SdkSidecarSupportErasureDone: return sidecarText("support_erase_done", erasure.entry)
        default: return sidecarText("support_erase_failed", erasure.entry)
        }
    }
}
