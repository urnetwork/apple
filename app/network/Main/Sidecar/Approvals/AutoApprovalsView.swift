//
//  AutoApprovalsView.swift
//  URnetwork
//
//  Settings > Automatic approvals: whether this device's check may approve for
//  the person, and what it approved.
//

import SwiftUI
import URnetworkSdk

struct AutoApprovalsView: View {
    var body: some View {
        SidecarDetailScreen(
            open: AutoApprovalsController.init,
            detailId: { $0.review == nil ? nil : "review" },
            onCloseDetail: { $0.cancelReview() }
        ) { screen, controller in
            AutoApprovalsPage(screen: screen ?? AutoApprovalsScreen(), controller: controller)
        } detail: { screen, controller in
            if let review = screen.review {
                AutoApprovalReviewPage(review: review, isSaving: screen.isSaving, controller: controller)
            }
        }
    }
}

private struct AutoApprovalsPage: View {
    let screen: AutoApprovalsScreen
    let controller: AutoApprovalsController?

    var body: some View {
        let history = KitReadWords.page(
            empty: sidecarText("auto_approvals_none"),
            failed: sidecarText("auto_approvals_history_failed")
        )
        KitWindowList(
            rows: screen.rows,
            newest: .first,
            failed: history.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() }
        ) { row in
            KitRow(
                title: PendingApprovalWords.title(kindId: SdkSidecarApprovalKindRequest, actionId: row.actionId),
                supporting: KitRules.facts([
                    PendingApprovalWords.unnamedAct(kindId: SdkSidecarApprovalKindRequest, actionId: row.actionId),
                    row.at.map { sidecarWhen($0) },
                    row.deviceName,
                    row.reviewText,
                ]),
                isWhole: true
            )
        } head: {
            head(history: history)
        }
        .kitPage(title: sidecarText("settings_auto_approval_title"))
    }

    @ViewBuilder
    private func head(history: KitReadWords) -> some View {
        KitOutcome(notice)
        KitSection {
            KitRead(
                shown: screen.shown,
                words: .page(empty: "", failed: sidecarText("auto_approvals_failed")),
                skeletonCount: 2,
                onRetry: { controller?.refresh() }
            ) {
                KitChoice(
                    label: sidecarText("settings_auto_approval_title"),
                    options: screen.choices,
                    // the choice moves with the tap, before its change is saved
                    selected: screen.changingToId.isEmpty ? screen.modeId : screen.changingToId,
                    onSelect: { controller?.choose($0) }
                )
                if screen.networkRefuses {
                    KitNote(text: sidecarText("auto_approvals_network_refuses"))
                        .padding(.top, KitSpace.gap(.tight))
                }
            }
        }
        // one failure is said once
        if screen.shown.body == .content {
            KitSection(title: sidecarText("auto_approvals_history")) {
                if let today = screen.todayCount, 0 < today {
                    KitNote(text: sidecarText("auto_approvals_today", Int(today)))
                        .padding(.bottom, KitSpace.gap(.tight))
                }
                KitRead(
                    shown: screen.historyShown,
                    words: history,
                    isInCard: true,
                    onRetry: { controller?.refresh() }
                ) {
                    if !screen.isHistoryComplete {
                        KitNote(text: sidecarText("auto_approvals_history_partial"))
                            .padding(.bottom, KitSpace.gap(.tight))
                    }
                }
            }
        }
    }

    private var notice: String? {
        switch screen.noticeId {
        case SdkSidecarAutoApprovalsNoticeChanged: return sidecarText("settings_auto_approval_review_changed")
        case SdkSidecarAutoApprovalsNoticeCheck: return sidecarText("settings_auto_approval_check_result")
        default: return nil
        }
    }
}

extension AutoApprovalsScreen {
    /// Each with what it means, so they are rows: Ask can show as chosen while
    /// Automatic is kept without its disclosure, and a press on it then saves it.
    var choices: [KitOption<String>] {
        [
            KitOption(
                id: SdkSidecarAutoApprovalAsk,
                label: sidecarText("settings_auto_approval_ask"),
                detail: sidecarText("auto_approvals_ask_detail"),
                isEnabled: canChange
            ),
            KitOption(
                id: SdkSidecarAutoApprovalAuto,
                label: sidecarText("auto"),
                detail: isAutoOffered
                    ? sidecarText("auto_approvals_auto_detail")
                    : sidecarText("auto_approvals_not_offered"),
                isEnabled: canChange && isAutoOffered
            ),
        ]
    }
}

/// The change to Automatic: its disclosure whole, over the button that turns
/// it on.
private struct AutoApprovalReviewPage: View {
    let review: AutoApprovalsScreen.Review
    let isSaving: Bool
    let controller: AutoApprovalsController?

    @State private var isReadingDisclosures = false

    var body: some View {
        KitScreen(title: sidecarText("auto_approvals_turn_on")) {
            if !review.canSave {
                KitPageNote(sidecarText("auto_approvals_read_first"))
            }
            if let disclosure = review.disclosure {
                DisclosureSections(text: disclosure)
            }
            KitRequestEnd()
        }
        .kitFoot(request: review.canSave ? review.disclosure?.asked : nil) {
            KitButton(
                action: review.canSave
                    ? KitAction(label: sidecarText("compute_auto_renew_turn_on"), needsAll: true) {
                        controller?.save(review)
                    }
                    : KitAction(label: sidecarText("settings_auto_approval_review")) { isReadingDisclosures = true },
                weight: .primary, isFullWidth: true, isBusy: isSaving
            )
        }
        // back from it the choice is made again, as the review was of what was
        // read before
        .signedInSheet(isPresented: $isReadingDisclosures, onDismiss: {
            controller?.cancelReview()
            controller?.refresh()
        }) {
            DisclosuresSheet()
        }
    }
}
