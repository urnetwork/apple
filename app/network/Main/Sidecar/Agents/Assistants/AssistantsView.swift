//
//  AssistantsView.swift
//  URnetwork
//
//  Settings › Agents › Assistants (C15): a computer of the person's on for
//  Claude, ChatGPT and other assistants, its address, and every assistant that
//  is let in, each with Remove. A phone lets them in and removes them, and
//  serves none itself.
//

import SwiftUI
import URnetworkSdk

struct AssistantsView: View {
    /// the requests that wait for an answer
    let openApprovals: () -> Void

    var body: some View {
        SidecarDetailScreen(
            open: AssistantsController.init,
            detailId: { screen, key in screen.assistants.first { $0.id == key }?.id },
            content: { screen, controller, open in
                AssistantsPage(
                    screen: screen ?? AssistantsScreen(), controller: controller, openApprovals: openApprovals,
                    open: open
                )
            },
            detail: { screen, key, controller in
                if let assistant = screen.assistants.first(where: { $0.id == key }) {
                    AssistantPage(assistant: assistant, review: screen.review, controller: controller)
                }
            }
        )
    }
}

private struct AssistantsPage: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: AssistantsScreen
    let controller: AssistantsController?
    let openApprovals: () -> Void
    let open: (String?) -> Void

    private var isIdle: Bool { screen.actId.isEmpty && controller != nil }

    /// The one that asks about an assistant whose own page shows is there.
    private var review: AssistantsScreen.Review? {
        screen.review.flatMap { $0.assistant != nil && $0.assistant?.id == besideId ? nil : $0 }
    }

    var body: some View {
        KitScreen(title: sidecarText("assistants_title")) {
            KitPageNote(sidecarText("assistants_note"))
            if let notice = screen.notice {
                let words = AssistantsWords.notice(notice)
                KitSection {
                    KitMessage(
                        text: words,
                        action: KitAction(label: String(localized: "Got it")) { controller?.dismissNotice() },
                        isInCard: true
                    )
                    .onAppear { KitAnnouncement.say(words) }
                }
            }
            KitRead(
                shown: screen.shown,
                words: .page(
                    empty: sidecarText("assistants_empty"), failed: sidecarText("something_went_wrong")
                ),
                onRetry: { controller?.refresh() }
            ) {
                here
                computers
                assistants
            }
            .padding(.top, KitSpace.gap(.block))
        }
        .sidecarSheet(review, id: \.id, onClose: { controller?.cancelReview() }) { review in
            AssistantsQuestion(review: review, controller: controller)
        }
    }

    // MARK: this computer

    @ViewBuilder
    private var here: some View {
        let here = screen.here
        KitSection(title: sidecarText("assistants_here")) {
            KitGroup {
                KitCardText(text: AssistantsWords.here(here))
                if 0 < here.waitingCount {
                    KitRow(
                        title: sidecarText("assistants_waiting", Int(here.waitingCount)), end: .go(), isWhole: true,
                        action: openApprovals
                    )
                }
            }
        }
        if !here.address.isEmpty {
            KitSection(
                title: sidecarText("assistants_address"),
                action: KitAction(label: String(localized: "Copy")) { KitCopy.copy(here.address) },
                note: sidecarText("assistants_awake")
            ) {
                KitGroup { KitCardText(text: here.address, isCode: true) }
            }
        }
        if here.canConnect || here.canTurnOff || here.canTurnOn {
            KitSection {
                KitFlow(gap: KitSpace.s) {
                    if here.canConnect {
                        button("assistants_connect", SdkSidecarAssistantsActConnect, .primary) { controller?.connect() }
                    }
                    if here.canTurnOn {
                        button("assistants_turn_on", SdkSidecarAssistantsActTurnOn, .primary) { controller?.askTurnOn() }
                    }
                    if here.canTurnOff {
                        button("assistants_turn_off", SdkSidecarAssistantsActTurnOff, .secondary) {
                            controller?.askTurnOff()
                        }
                    }
                }
            }
        }
    }

    private func button(
        _ wordsId: String, _ actId: String, _ weight: KitWeight, run: @escaping () -> Void
    ) -> some View {
        KitButton(
            action: KitAction(label: sidecarText(wordsId), isEnabled: isIdle, run: run), weight: weight,
            isBusy: screen.actId == actId
        )
    }

    // MARK: the other computers

    @ViewBuilder
    private var computers: some View {
        if screen.isComputersUnread {
            KitSection(title: sidecarText("assistants_computers")) {
                KitNote(text: sidecarText("assistants_computers_unread"))
            }
        } else if !screen.computers.isEmpty {
            KitSection(title: sidecarText("assistants_computers"), note: sidecarText("assistants_awake")) {
                KitRows(rows: screen.computers) { computer in
                    KitRow(
                        title: AssistantsWords.computer(computer.name),
                        supporting: computer.address.isEmpty ? nil : sidecarAddress(computer.address),
                        end: computer.address.isEmpty
                            ? .none
                            : .act(KitAction(label: String(localized: "Copy")) { KitCopy.copy(computer.address) }),
                        isWhole: true
                    )
                }
            }
        }
    }

    // MARK: those that are let in

    private var assistants: some View {
        KitSection(title: sidecarText("assistants_list")) {
            if screen.isAssistantsUnread {
                KitNote(text: sidecarText("assistants_list_unread"))
            } else if screen.assistants.isEmpty {
                KitNote(text: sidecarText("assistants_empty"))
            } else {
                KitRows(rows: screen.assistants) { assistant in
                    KitRow(
                        title: sidecarName(assistant.name),
                        supporting: AssistantsWords.facts(assistant),
                        end: assistant.isTakingBack ? .busy : .go(),
                        isSelected: assistant.id == besideId,
                        titleLines: 2,
                        action: { open(assistant.id) }
                    )
                }
            }
        }
    }
}

/// One assistant: what it calls itself, what it reads, through which computer
/// and until when, and Remove.
private struct AssistantPage: View {
    let assistant: AssistantsScreen.Approval
    let review: AssistantsScreen.Review?
    let controller: AssistantsController?

    private var outcome: String? {
        assistant.outcomeId.isEmpty ? nil : LastingApprovalsWords.outcome(assistant.outcomeId, of: assistant)
    }

    private var blocked: String? {
        guard !assistant.canTakeBack, !assistant.isTakingBack, !assistant.blockedId.isEmpty else { return nil }
        let words = LastingApprovalsWords.blocked(assistant)
        return words == outcome ? nil : words
    }

    var body: some View {
        KitScreen(title: sidecarName(assistant.name)) {
            KitPageNote(sidecarText("assistants_own_name"))
            KitSection {
                KitGroup {
                    KitFacts(facts: AssistantsWords.access(assistant))
                    ForEach(
                        [
                            AssistantsWords.through(assistant), AssistantsWords.until(assistant),
                            LastingApprovalsWords.approved(assistant),
                        ].compactMap { $0 },
                        id: \.self
                    ) { line in
                        KitRow(title: line, isWhole: true)
                    }
                }
            }
            if let outcome {
                KitSection {
                    KitMessage(text: outcome, isInCard: true)
                        .onAppear { KitAnnouncement.say(outcome) }
                }
            }
            if assistant.canTakeBack || assistant.isTakingBack {
                KitSection {
                    KitButton(
                        action: KitAction(
                            label: sidecarText("assistants_remove"), isDanger: true,
                            isEnabled: !assistant.isTakingBack && controller != nil
                        ) { controller?.askRemove(assistant) },
                        isBusy: assistant.isTakingBack
                    )
                }
            }
            KitPageNote(blocked)
        }
        .sidecarSheet(
            review.flatMap { $0.assistant?.id == assistant.id ? $0 : nil }, id: \.id,
            onClose: { controller?.cancelReview() }
        ) { review in
            AssistantsQuestion(review: review, controller: controller)
        }
    }
}

private struct AssistantsQuestion: View {
    let review: AssistantsScreen.Review
    let controller: AssistantsController?

    var body: some View {
        if let asked = AssistantsWords.question(review) {
            SidecarQuestion(
                title: asked.title,
                message: asked.body,
                confirm: KitAction(
                    label: asked.button, isDanger: review.actId != SdkSidecarAssistantsActTurnOn,
                    isEnabled: controller != nil
                ) { controller?.confirm(review) },
                onCancel: { controller?.cancelReview() }
            )
        }
    }
}
