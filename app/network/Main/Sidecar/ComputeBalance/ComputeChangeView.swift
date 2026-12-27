//
//  ComputeChangeView.swift
//  URnetwork
//
//  "Change plan" (DESIGN-UI T7): the monthly compute plan, what follows it, and
//  the other plans. A larger one starts today on its own sheet, and here a plan
//  is chosen from the next renewal, or that is taken back, by a question.
//

import SwiftUI
import URnetworkSdk

struct ComputeChangeView: View {
    @Environment(\.computePlans) private var plans

    var body: some View {
        if let plans {
            ComputeChangeFollowing(plans: plans)
        } else {
            KitScreen(title: sidecarText("compute_change_title")) {}
        }
    }
}

private struct ComputeChangeFollowing: View {
    @ObservedObject var plans: ComputePlans

    @State private var isOnScreen = false

    private struct Visit: Equatable {
        let controllerId: ObjectIdentifier?
        let isOpen: Bool
        let isOnScreen: Bool
    }

    var body: some View {
        let controller = plans.controller
        let screen = plans.screen
        let change = screen?.change ?? .init()
        let page = ComputeChangePage(change, acts: controller)
        KitScreen(title: sidecarText("compute_change_title")) {
            KitSection {
                // what an earlier visit read isn't how it stands
                KitRead(
                    shown: change.isOpen ? screen?.shown ?? .loading : .loading,
                    words: .init(empty: "", failed: sidecarText("compute_balance_unread")),
                    skeletonCount: 3, isInCard: true, onRetry: { controller?.refresh() }
                ) {
                    standing(page, hasFailed: screen?.manageStateId == SdkSidecarComputeActionFailed)
                }
            }
            if change.isOpen, screen?.shown.body == .content {
                if let signIn = page.signIn {
                    KitPageNote(signIn)
                }
                ForEach(page.rows) { row in
                    KitSection { ComputeChangeRowCard(row: row) }
                }
            }
        }
        .sidecarSheet(
            ComputeChangeQuestion(change.ask, acts: controller),
            // with its state: one that was put away as it was sent shows again
            // with what came of it
            id: { _ in change.ask.kindId + " " + change.ask.stateId },
            onClose: { controller?.askChange("") }
        ) {
            ComputeChangeSheet(question: $0)
        }
        .onAppear { isOnScreen = true }
        .onDisappear {
            isOnScreen = false
            ComputeChangeVisit.left(acts: controller)
        }
        .task(id: Visit(
            controllerId: controller.map(ObjectIdentifier.init), isOpen: change.isOpen, isOnScreen: isOnScreen
        )) {
            if isOnScreen {
                ComputeChangeVisit.shown(change, acts: controller)
            }
        }
    }

    /// How it stands, and where it is changed.
    private func standing(_ page: ComputeChangePage, hasFailed: Bool) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if let state = page.state {
                ComputeNotice(text: state, isFailed: false)
                    .kitOnChange(of: state) { KitAnnouncement.say($0) }
            }
            if let place = page.place {
                KitPlainNote(text: place)
            }
            if let manage = page.manage {
                KitButton(action: manage)
            }
            if hasFailed {
                KitOutcome(sidecarText("compute_manage_failed"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One plan, with what can be done about it.
private struct ComputeChangeRowCard: View {
    let row: ComputeChangePage.Row

    var body: some View {
        KitGroup {
            KitRow(title: row.name, supporting: row.line, end: row.mark.map { .value($0) } ?? .none, isWhole: true)
            if row.now != nil || row.atRenewal != nil || row.reason != nil {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    if let now = row.now {
                        KitButton(action: now, isFullWidth: true)
                        if let note = row.nowNote {
                            KitPlainNote(text: note)
                        }
                    }
                    if let atRenewal = row.atRenewal {
                        KitButton(action: atRenewal, isFullWidth: true)
                    }
                    if let reason = row.reason {
                        KitPlainNote(text: reason)
                    }
                }
                .padding(.horizontal, KitSpace.edge)
                .padding(.vertical, KitSpace.m)
            }
        }
    }
}

private struct ComputeChangeSheet: View {
    let question: ComputeChangeQuestion

    var body: some View {
        KitSheet(heading: question.title) {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.l) {
                    if let failed = question.failed {
                        ComputeNotice(text: failed, isFailed: true)
                    }
                    KitPlainText(text: question.line)
                    if let note = question.note {
                        KitPlainNote(text: note)
                    }
                }
            }
        } foot: {
            if let send = question.send {
                ComputeQuestionButtons(cancel: question.close, send: send, isSending: question.isSending)
            } else {
                KitButton(action: question.close, isFullWidth: true)
            }
        }
        .interactiveDismissDisabled(question.isSending)
        .onAppear {
            // it came with the answer, in the place of the question
            if question.send == nil || question.failed != nil {
                KitAnnouncement.say(question.failed ?? question.line)
            }
        }
    }
}
