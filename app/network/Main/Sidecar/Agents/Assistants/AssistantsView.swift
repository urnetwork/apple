//
//  AssistantsView.swift
//  URnetwork
//
//  Settings › Agents › Assistants (C15): a computer of the person's on for
//  Claude, ChatGPT and other assistants, its address, and every assistant that
//  is let in, each with Remove. A Mac's app serves them by itself while it
//  runs. A phone lets them in and removes them, and serves none. Each turns on
//  a cloud computer of the person's like any device of theirs.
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
                AssistantsStatus(
                    title: sidecarText("assistants_here"), here: screen.here, isInApp: AssistantsWords.isInApp,
                    actId: screen.actId,
                    isReady: controller != nil, openApprovals: openApprovals, onConnect: { controller?.connect() },
                    onTurnOn: { controller?.askTurnOn() }, onTurnOff: { controller?.askTurnOff() }
                )
                computers
                clouds
                assistants
            }
            .padding(.top, KitSpace.gap(.block))
        }
        .sidecarSheet(review, id: \.id, onClose: { controller?.cancelReview() }) { review in
            AssistantsQuestion(review: review, controller: controller)
        }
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

    // MARK: the cloud computers

    @ViewBuilder
    private var clouds: some View {
        if screen.isCloudsUnread {
            KitSection(title: sidecarText("assistants_clouds")) {
                KitNote(text: sidecarText("assistants_clouds_unread"))
            }
        } else if !screen.clouds.isEmpty {
            ForEach(screen.clouds) { cloud in
                AssistantsStatus(
                    title: cloud.id == screen.clouds.first?.id ? sidecarText("assistants_clouds") : nil,
                    name: AssistantsWords.computer(cloud.name), here: cloud.status, actId: cloud.actId,
                    isReady: controller != nil, openApprovals: openApprovals,
                    onConnect: { controller?.connect(cloud) }, onTurnOn: { controller?.askTurnOn(cloud) },
                    onTurnOff: { controller?.askTurnOff(cloud) }
                )
            }
            KitPageNote(sidecarText("assistants_clouds_note"))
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

/// How one computer stands: whether it serves assistants, its address, and its
/// switch.
private struct AssistantsStatus: View {
    let title: String?
    /// the computer's, over what is said of it; nil for this one
    var name: String?
    let here: AssistantsScreen.Here
    /// this app is what serves them
    var isInApp = false
    /// what runs for the switch, an SdkSidecarAssistantsAct*, "" for nothing
    let actId: String
    let isReady: Bool
    /// the requests that wait for an answer
    let openApprovals: () -> Void
    let onConnect: () -> Void
    let onTurnOn: () -> Void
    let onTurnOff: () -> Void

    var body: some View {
        KitSection(title: title) {
            KitGroup {
                if let name {
                    KitRow(title: name, isWhole: true)
                }
                if here.stateId == SdkSidecarAssistantsAsked {
                    KitRow(title: AssistantsWords.here(here, isInApp: isInApp), end: .go(), isWhole: true, action: openApprovals)
                } else {
                    KitCardText(text: AssistantsWords.here(here, isInApp: isInApp))
                }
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
                note: AssistantsWords.awake(isInApp: isInApp)
            ) {
                KitGroup { KitCardText(text: here.address, isCode: true) }
            }
        }
        if !buttons.isEmpty {
            KitSection {
                KitFlow(gap: KitSpace.s) {
                    ForEach(buttons, id: \.actId) { button in
                        KitButton(
                            action: KitAction(
                                label: button.label, isEnabled: isReady && actId.isEmpty, run: button.run
                            ),
                            weight: button.weight, isBusy: actId == button.actId
                        )
                    }
                }
            }
        }
    }

    private struct Act {
        /// an SdkSidecarAssistantsAct*
        let actId: String
        let label: String
        let weight: KitWeight
        let run: () -> Void
    }

    /// Those that can be pressed, and the one that runs.
    private var buttons: [Act] {
        [
            here.canConnect || actId == SdkSidecarAssistantsActConnect
                ? Act(
                    actId: SdkSidecarAssistantsActConnect, label: sidecarText("assistants_connect"), weight: .primary,
                    run: onConnect
                ) : nil,
            here.canTurnOn || actId == SdkSidecarAssistantsActTurnOn
                ? Act(
                    actId: SdkSidecarAssistantsActTurnOn, label: sidecarText("assistants_turn_on"), weight: .primary,
                    run: onTurnOn
                ) : nil,
            here.canTurnOff || actId == SdkSidecarAssistantsActTurnOff
                ? Act(
                    actId: SdkSidecarAssistantsActTurnOff, label: sidecarText("assistants_turn_off"),
                    weight: .secondary, run: onTurnOff
                ) : nil,
        ].compactMap { $0 }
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
