//
//  BotRunDetails.swift
//  URnetwork
//
//  A run whole (DESIGN-UI T1, T33): its harness's strength, what it
//  understood, the passes that ended with their checks (T29), what was cut and
//  can come back, and the devices it works on. What the run goes by is shown
//  whole, never cut to a row's one line.
//

import SwiftUI
import URnetworkSdk

struct BotRunDetails: View {
    let session: BotRunScreen.Session
    /// of this session, nil while there is none
    let deadline: BotDeadlineScreen?
    let controller: BotDeadlineController?

    var body: some View {
        KitSheet(heading: session.name.isEmpty ? sidecarText("bot_run_new_session") : session.name) {
            if let strength {
                KitSection {
                    KitGroup {
                        KitRow(title: strength, supporting: sidecarText("bot_harness_strength_explanation"))
                    }
                }
            }
            if session.isTainted {
                KitPageNote(sidecarText("private_outside"))
            }
            if let deadline, let card = deadline.card {
                KitSection {
                    KitGroup {
                        KitRow(title: BotDeadlineWords.due(card), isWhole: true)
                    }
                }
                if let intent = card.intent {
                    BotIntentParts(intent: intent)
                }
                passes(card)
                steps(card)
                cuts(card)
                hosts(card)
                if !deadline.failedActId.isEmpty {
                    BotNotTaken(reasonId: deadline.failedReasonId.isEmpty ? "failed" : deadline.failedReasonId)
                        .padding(.top, KitSpace.gap(.block))
                }
            }
        } foot: {}
    }

    private var strength: String? {
        switch session.strengthId {
        case "strong": return sidecarText("bot_harness_strong")
        case "weak": return sidecarText("bot_harness_weak")
        default: return nil
        }
    }

    private var canAct: Bool { deadline?.actId == "" && controller != nil }

    @ViewBuilder
    private func passes(_ card: BotDeadlineScreen.Card) -> some View {
        if !card.passes.isEmpty {
            KitSection {
                KitGroup {
                    ForEach(Array(card.passes.enumerated()), id: \.offset) { _, pass in
                        KitRow(
                            title: BotDeadlineWords.pass(pass.kindId),
                            supporting: KitRules.facts([pass.checks, pass.detail, pass.review]),
                            end: pass.at.map { .value(BotRunWords.clock($0)) } ?? .none
                        )
                    }
                }
            }
        }
    }

    /// The plan's later steps in their order, which the person sets by moving
    /// one up.
    @ViewBuilder
    private func steps(_ card: BotDeadlineScreen.Card) -> some View {
        if !card.movable.isEmpty {
            KitSection(title: sidecarText("programs_plan_steps")) {
                KitGroup {
                    ForEach(Array(card.movable.enumerated()), id: \.element.id) { index, step in
                        KitRow(
                            title: step.title,
                            supporting: 0 < step.minutes ? BotRunWords.wait(minutes: step.minutes) : nil,
                            end: index == 0 ? .none : .act(
                                KitAction(label: sidecarText("bot_deadline_move_up"), isEnabled: canAct) {
                                    controller?.moveStep(card, step.id, before: card.movable[index - 1].id)
                                }
                            ),
                            isWhole: true
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cuts(_ card: BotDeadlineScreen.Card) -> some View {
        if !card.cuts.isEmpty {
            KitSection(title: sidecarText("bot_deadline_later")) {
                KitGroup {
                    ForEach(card.cuts) { cut in
                        KitRow(
                            title: cut.title,
                            supporting: cut.why.isEmpty ? nil : cut.why,
                            end: !cut.canMoveBack ? .none : .act(
                                KitAction(label: sidecarText("bot_deadline_move_back"), isEnabled: canAct) {
                                    controller?.moveBack(card, cut.id)
                                }
                            ),
                            isWhole: true
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func hosts(_ card: BotDeadlineScreen.Card) -> some View {
        if !card.hosts.isEmpty {
            KitSection(title: card.cpuPercent < 0
                ? nil : sidecarText("bot_deadline_cpu", card.cpuPercent, card.hosts.count)) {
                KitGroup {
                    ForEach(card.hosts) { host in
                        KitRow(
                            title: host.name.isEmpty ? host.id : host.name,
                            supporting: KitRules.facts([
                                sidecarText("bot_deadline_processor", host.cpuPercent),
                                host.memoryBytes <= 0 ? nil : sidecarText(
                                    "bot_deadline_memory", sidecarSize(host.memoryUsedBytes), sidecarSize(host.memoryBytes)
                                ),
                                host.diskBytes <= 0 ? nil : sidecarText(
                                    "bot_deadline_storage", sidecarSize(host.diskUsedBytes), sidecarSize(host.diskBytes)
                                ),
                            ])
                        )
                    }
                }
            }
        }
    }
}

/// What the run understood (T33), said before it starts and kept in reach
/// while it works.
struct BotIntentParts: View {
    let intent: BotDeadlineScreen.Intent

    var body: some View {
        KitSection(title: sidecarText("plan_understood")) {
            if !intent.goal.isEmpty {
                KitGroup {
                    KitCardText(text: intent.goal, isLarge: true)
                }
            }
        }
        part(sidecarText("plan_request"), intent.asks.isEmpty ? [.init(text: intent.ask)] : intent.asks)
        part(sidecarText("plan_done_when"), [.init(text: intent.done)])
        part(sidecarText("bot_deadline_first"), intent.firstPass)
        if 0 < intent.firstPassMinutes {
            KitNote(text: sidecarText("bot_deadline_estimate", BotRunWords.wait(minutes: intent.firstPassMinutes)))
                .padding(.top, KitSpace.gap(.tight))
        }
        part(sidecarText("bot_deadline_later"), intent.later)
        part(sidecarText("plan_offer"), intent.offers)
        part(sidecarText("plan_assumption"), intent.unclear)
    }

    @ViewBuilder
    private func part(_ title: String, _ lines: [BotDeadlineScreen.Line]) -> some View {
        let shown = lines.filter { !BotFold.trimmed($0.text).isEmpty }
        if !shown.isEmpty {
            KitSection(title: title) {
                KitGroup {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, line in
                        KitRow(title: line.text, supporting: line.detail.isEmpty ? nil : line.detail, isWhole: true)
                    }
                }
            }
        }
    }
}
