//
//  AutoApprovalsCheck.swift
//  URnetwork
//
//  Settings > Automatic approvals: the check on this device over the choice,
//  and one request that it decided.
//

import SwiftUI
import URnetworkSdk

/// Whether this device can run the check, before anything is turned on.
struct AutoApprovalsCheck: View {
    let check: AutoApprovalsScreen.Check
    let controller: AutoApprovalsController?

    var body: some View {
        if let words = AutoApprovalsWords.check(check) {
            KitSection {
                KitGroup {
                    if check.stateId == SdkSidecarSafetyCheckGetting {
                        KitProgressLines(
                            progress: KitRules.progress(
                                done: check.doneByteCount, failed: 0, total: check.byteCount
                            ),
                            dot: .working, words: words
                        )
                    } else {
                        KitNote(text: words)
                    }
                    if let model = AutoApprovalsWords.model(check) {
                        KitNote(text: model)
                    }
                    if let reason = AutoApprovalsWords.reason(check.reasonId) {
                        KitNote(text: reason)
                    }
                    if let action {
                        KitButton(action: action, weight: .text)
                    }
                }
            }
        }
    }

    private var action: KitAction? {
        if check.canCancel {
            return KitAction(label: String(localized: "Cancel")) { controller?.cancelGetCheck() }
        }
        if check.canGet {
            return KitAction(
                label: check.stateId == SdkSidecarSafetyCheckFailed
                    ? String(localized: "Try again") : sidecarText("auto_approvals_check_get")
            ) { controller?.getCheck() }
        }
        return nil
    }
}

/// One request whole: what the check did, on what grounds, and "This should
/// have been asked".
struct AutoApprovalPage: View {
    let row: AutoApprovalsScreen.Row
    let noticeId: String
    let controller: AutoApprovalsController?

    var body: some View {
        KitScreen(title: sidecarText("settings_auto_approval_title")) {
            KitOutcome(AutoApprovalsWords.notice(noticeId))
            KitSection(title: AutoApprovalsWords.title(row)) {
                KitGroup {
                    KitFacts(facts: AutoApprovalsWords.facts(row))
                    if !row.reviewText.isEmpty {
                        KitNote(text: row.reviewText)
                    }
                }
            }
            if !row.reasons.isEmpty {
                VStack(alignment: .leading, spacing: KitSpace.s) { ApprovalNotes(notes: row.reasons) }
                    .padding(.top, KitSpace.gap(.block))
            }
            if row.isMarked {
                KitPageNote(sidecarText("auto_approvals_marked"))
            } else if row.canMark {
                KitSection(note: sidecarText("auto_approvals_mark_detail")) {
                    KitButton(
                        action: KitAction(label: sidecarText("auto_approvals_mark")) {
                            controller?.markShouldHaveAsked(row)
                        },
                        isFullWidth: true
                    )
                }
            }
        }
    }
}
