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
    /// no row's key
    private static let reviewId = " review"

    var body: some View {
        SidecarDetailScreen(
            open: AutoApprovalsController.init,
            detailId: { screen, key in screen.review == nil ? screen.row(key)?.id : Self.reviewId },
            onCloseDetail: { $0.cancelReview() }
        ) { screen, controller, open in
            AutoApprovalsPage(screen: screen ?? AutoApprovalsScreen(), controller: controller, open: open)
        } detail: { screen, key, controller in
            if let review = screen.review {
                AutoApprovalReviewPage(review: review, isSaving: screen.isSaving, controller: controller)
            } else if let row = screen.row(key) {
                AutoApprovalPage(row: row, noticeId: screen.noticeId, controller: controller)
            }
        }
    }
}

private struct AutoApprovalsPage: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: AutoApprovalsScreen
    let controller: AutoApprovalsController?
    let open: (String?) -> Void

    var body: some View {
        let history = KitReadWords.page(
            empty: sidecarText("auto_approvals_none_decided"),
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
                title: AutoApprovalsWords.title(row),
                supporting: AutoApprovalsWords.line(row),
                end: .go(),
                isSelected: besideId == row.id,
                isWhole: true,
                action: { open(row.id) }
            )
        } head: {
            head(history: history)
        }
        .kitPage(title: sidecarText("settings_auto_approval_title"))
    }

    @ViewBuilder
    private func head(history: KitReadWords) -> some View {
        KitOutcome(AutoApprovalsWords.notice(screen.noticeId))
        AutoApprovalsCheck(check: screen.check, controller: controller)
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
                if screen.isOthersOnly {
                    KitNote(text: sidecarText("auto_approvals_check_other_devices"))
                        .padding(.top, KitSpace.gap(.tight))
                }
                if screen.networkRefuses {
                    KitNote(text: sidecarText("auto_approvals_network_refuses"))
                        .padding(.top, KitSpace.gap(.tight))
                }
            }
        }
        // one failure is said once
        if screen.shown.body == .content {
            KitSection(title: sidecarText("auto_approvals_decided")) {
                ForEach(AutoApprovalsWords.today(screen), id: \.self) { line in
                    KitNote(text: line)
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
}

extension AutoApprovalsScreen {
    func row(_ key: String?) -> Row? {
        rows.rows.first { $0.id == key }
    }

    /// The check can't run here, and Automatic holds for the other devices.
    var isOthersOnly: Bool {
        let shownId = changingToId.isEmpty ? modeId : changingToId
        return check.stateId == SdkSidecarSafetyCheckNone && shownId == SdkSidecarAutoApprovalAuto
    }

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
