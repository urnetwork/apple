//
//  LastingApprovalsView.swift
//  URnetwork
//
//  Settings > Lasting approvals (owner decision 1277): everything the person
//  allowed for longer than one time, and taking it back.
//

import SwiftUI
import URnetworkSdk

struct LastingApprovalsView: View {
    var body: some View {
        SidecarDetailScreen(
            open: LastingApprovalsController.init,
            detailId: { $0.selected?.id },
            onCloseDetail: { $0.closeApproval() }
        ) { screen, controller in
            LastingApprovalsList(screen: screen ?? LastingApprovalsScreen(), controller: controller)
                // what the person typed is of one controller
                .id(controller.map { ObjectIdentifier($0) })
        } detail: { screen, controller in
            if let approval = screen.selected {
                LastingApprovalPage(approval: approval, review: screen.review, controller: controller)
            }
        }
    }
}

private struct LastingApprovalsList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: LastingApprovalsScreen
    let controller: LastingApprovalsController?

    @State private var query = ""

    /// The open approval's own page says what came of its Take back.
    private var notice: LastingApprovalsScreen.Notice? {
        screen.notice.flatMap { notice in
            notice.approval != nil && notice.approval?.id == screen.selected?.id ? nil : notice
        }
    }

    var body: some View {
        KitScreen(title: sidecarText("approvals_lasting_title")) {
            KitPageNote(sidecarText("approvals_lasting_note"))
            if let notice {
                let words = [
                    notice.approval.map(LastingApprovalsWords.what),
                    LastingApprovalsWords.outcome(notice.outcomeId, of: notice.approval),
                ].compactMap { $0 }.joined(separator: "\n")
                KitSection {
                    KitMessage(
                        text: words,
                        action: KitAction(label: String(localized: "Got it")) { controller?.dismissNotice() },
                        isInCard: true
                    )
                    .onAppear { KitAnnouncement.say(words) }
                }
            }
            if screen.isSomeUnread {
                KitSection {
                    KitMessage(
                        text: sidecarText("approvals_lasting_some_unread"),
                        action: KitAction(label: String(localized: "Retry")) { controller?.refresh() },
                        isInCard: true
                    )
                }
            }
            if screen.isLarge {
                KitSection {
                    KitSearch(text: $query, label: sidecarText("approvals_lasting_search"))
                }
                KitSection {
                    KitFilters(
                        options: screen.groups.map { group in
                            KitOption(
                                id: group.id,
                                label: LastingApprovalsWords.group(group.id) + " " + group.count.formatted()
                            )
                        },
                        selected: [screen.filterId],
                        onToggle: { controller?.filter($0 == screen.filterId ? "" : $0) }
                    )
                }
            }
            KitRead(
                shown: screen.shown,
                words: .page(
                    empty: sidecarText("approvals_lasting_empty"), failed: sidecarText("approvals_failed")
                ),
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                standing
            }
            // also where nothing stands any more
            ended
        }
        .onChange(of: query) { controller?.search($0) }
        // one that ended, here or on another device, takes its page with it
        .onChange(of: screen.isSelectedGone) { isGone in
            if isGone {
                controller?.closeApproval()
            }
        }
    }

    @ViewBuilder
    private var standing: some View {
        if screen.isGrouped {
            KitFolds(
                groups: screen.groups.map { group in
                    KitFoldGroup(
                        id: group.id,
                        title: LastingApprovalsWords.group(group.id),
                        rows: screen.approvals.filter { $0.groupId == group.id }
                    )
                },
                totalCount: Int(screen.count),
                selectedId: besideId,
                content: row
            )
        } else {
            if screen.matchCount == 0, !screen.query.isEmpty {
                KitPageNote(sidecarText("search_none_found", sidecarName(screen.query)))
            }
            if !screen.approvals.isEmpty {
                KitSection {
                    KitRows(rows: screen.approvals, content: row)
                }
            }
        }
        if screen.hasMore {
            more { controller?.loadMore() }
        }
        if screen.isCut {
            KitPageNote(sidecarText("approvals_lasting_cut"))
        }
    }

    @ViewBuilder
    private var ended: some View {
        if !screen.ended.isEmpty {
            KitSection(title: sidecarText("approvals_lasting_ended")) {
                KitRows(rows: screen.ended) { ended in
                    KitRow(
                        title: LastingApprovalsWords.title(ended.approval),
                        supporting: LastingApprovalsWords.ended(ended),
                        titleLines: 2
                    )
                }
            }
            if screen.hasMoreEnded {
                more { controller?.loadMoreEnded() }
            }
        }
    }

    private func more(_ run: @escaping () -> Void) -> some View {
        KitButton(action: KitAction(label: sidecarText("bot_run_show_more"), run: run), weight: .text)
    }

    private func row(_ approval: LastingApprovalsScreen.Approval) -> some View {
        KitRow(
            title: LastingApprovalsWords.title(approval),
            supporting: LastingApprovalsWords.facts(approval),
            end: approval.isTakingBack ? .busy : .go(),
            isSelected: approval.id == besideId,
            titleLines: 2,
            action: { controller?.open(approval) }
        )
    }
}

/// One approval: what the person allowed, where, when and until when, and Take
/// back.
private struct LastingApprovalPage: View {
    let approval: LastingApprovalsScreen.Approval
    let review: LastingApprovalsScreen.Review?
    let controller: LastingApprovalsController?

    private var lines: [String] {
        [
            LastingApprovalsWords.setting(approval),
            LastingApprovalsWords.device(approval),
            LastingApprovalsWords.approved(approval),
            LastingApprovalsWords.uses(approval),
            LastingApprovalsWords.end(approval),
            approval.hasCloudComputers ? sidecarText("approvals_lasting_cloud") : nil,
        ].compactMap { $0 }
    }

    private var facts: [KitFact] {
        var facts = AssistantsWords.access(approval)
        // the device that has the access, where the line above names the one
        // it goes to
        if !approval.deviceName.isEmpty, !approval.targetDeviceName.isEmpty {
            facts.append(KitFact(label: sidecarText("approval_field_device"), value: sidecarName(approval.deviceName)))
        }
        if !approval.agentName.isEmpty {
            facts.append(KitFact(label: sidecarText("approval_field_agent"), value: sidecarName(approval.agentName)))
        }
        return facts
    }

    private var outcome: String? {
        approval.outcomeId.isEmpty ? nil : LastingApprovalsWords.outcome(approval.outcomeId, of: approval)
    }

    /// Why there is no Take back, unless what came of the last one says it.
    private var blocked: String? {
        guard !approval.canTakeBack, !approval.isTakingBack, !approval.blockedId.isEmpty else { return nil }
        let words = LastingApprovalsWords.blocked(approval)
        return words == outcome ? nil : words
    }

    var body: some View {
        KitScreen(title: LastingApprovalsWords.title(approval)) {
            KitSection {
                KitGroup {
                    if let name = LastingApprovalsWords.name(approval) ?? LastingApprovalsWords.unnamedAct(approval) {
                        KitRow(title: name, supporting: LastingApprovalsWords.host(approval), isWhole: true)
                    }
                    ForEach(lines, id: \.self) { line in
                        KitRow(title: line, isWhole: true)
                    }
                    if !facts.isEmpty {
                        KitFacts(facts: facts)
                    }
                }
            }
            if approval.isTainted {
                KitNote(text: sidecarText("approval_note_request_read_outside"), tone: .caution)
                    .padding(.top, KitSpace.s)
            }
            if let outcome {
                KitSection {
                    KitMessage(text: outcome, isInCard: true)
                        .onAppear { KitAnnouncement.say(outcome) }
                }
            }
            if approval.canTakeBack || approval.isTakingBack {
                KitSection {
                    KitButton(
                        action: KitAction(
                            label: sidecarText("approvals_lasting_take_back"), isDanger: true,
                            isEnabled: !approval.isTakingBack && controller != nil
                        ) { controller?.askTakeBack(approval) },
                        isBusy: approval.isTakingBack
                    )
                }
            }
            KitPageNote(blocked)
        }
        .sidecarSheet(review, id: \.id, onClose: { controller?.cancelReview() }) { review in
            LastingApprovalQuestion(review: review, controller: controller)
        }
    }
}

struct LastingApprovalQuestion: View {
    let review: LastingApprovalsScreen.Review
    let controller: LastingApprovalsController?

    var body: some View {
        SidecarQuestion(
            title: LastingApprovalsWords.ask(review.approval),
            message: LastingApprovalsWords.what(review.approval) + "\n"
                + LastingApprovalsWords.consequence(review.approval),
            confirm: KitAction(label: sidecarText("approvals_lasting_take_back"), isDanger: true) {
                controller?.confirm(review)
            },
            onCancel: { controller?.cancelReview() }
        )
    }
}
