//
//  BotImportView.swift
//  URnetwork
//
//  Adds a program from a file (DESIGN-UI T17). The file is chosen, copied to
//  where the core can read it, and shown whole before anything is added; what
//  is added is not trusted, and nothing of it starts.
//

import SwiftUI
import UniformTypeIdentifiers
import URnetworkSdk

struct BotImportView: View {
    /// the program that was added
    let onAdded: (_ programId: String) -> Void
    /// the skill that was imported
    let onImported: (_ importId: String) -> Void

    @State private var isChoosing = false
    /// the picker opened by itself once: the person can close it
    @State private var hasAsked = false
    @StateObject private var held = BotProgramFileHolder()
    @State private var isCopying = false
    /// the document that was picked can't be read
    @State private var hasFailed = false

    var body: some View {
        Group {
            if let file = held.file {
                SidecarScreen(open: { BotImportController($0, path: file.path) }) { screen, controller in
                    if let screen, !screen.packSha256.isEmpty {
                        // a skill or a pack of them: the skills' own page reads it
                        BotSkillGetView(of: .file(path: file.path, sha256: screen.packSha256), onOpen: onImported)
                    } else {
                        BotImportPage(
                            screen: screen ?? BotImportScreen(), controller: controller,
                            onChoose: { isChoosing = true }, onAdded: onAdded
                        )
                    }
                }
                // another file is another review
                .id(file.path)
            } else {
                start
            }
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.data]) { chosen in
            if case .success(let document) = chosen {
                take(document)
            }
        }
        .onAppear {
            if !hasAsked {
                hasAsked = true
                isChoosing = true
            }
        }
    }

    private var start: some View {
        KitScreen(title: sidecarText("programs_import")) {
            KitPageNote(sidecarText("programs_import_notice"))
            if isCopying {
                KitSection { KitSkeleton(count: 3) }
            } else if hasFailed {
                KitSection { KitMessage(text: sidecarText("programs_import_unreadable"), isInCard: true) }
            }
        }
        .kitFoot {
            KitButton(
                action: KitAction(label: sidecarText("programs_import_file"), isEnabled: !isCopying) {
                    isChoosing = true
                },
                weight: .primary, isFullWidth: true
            )
        }
    }

    private func take(_ document: URL) {
        held.file = nil
        isCopying = true
        hasFailed = false
        let page = held
        Task { @MainActor in
            let copy = await BotProgramFile.copy(of: document)
            isCopying = false
            hasFailed = copy == nil
            page.file = copy
        }
    }
}

private struct BotImportPage: View {
    private struct Picking {
        let file: BotImportScreen.File
        let agent: BotImportScreen.Agent
    }

    @State private var pickingName: String?

    let screen: BotImportScreen
    let controller: BotImportController?
    let onChoose: () -> Void
    let onAdded: (_ programId: String) -> Void

    var body: some View {
        KitScreen(title: sidecarText("programs_import")) {
            if let file = screen.file {
                KitPageNote(sidecarText("programs_import_notice"))
                BotImportFile(file: file, isActing: screen.review.isActing) { pickingName = $0 }
            } else if screen.review.isReviewing || screen.review.problemId.isEmpty {
                KitSection { KitSkeleton(count: 5) }
            } else {
                KitSection { unread }
            }
            KitRequestEnd()
        }
        .kitFoot(isShown: screen.file != nil, request: screen.review.asked) {
            BotReviewFoot(
                review: screen.review,
                act: sidecarText("programs_add"),
                onReview: { controller?.review() },
                onAct: { controller?.add($0) }
            )
        }
        .sidecarSheet(picking, id: \.agent.id, onClose: { pickingName = nil }) { picking in
            BotPickSheet(
                title: picking.agent.name, choices: picking.file.models, selected: picking.agent.chosenModel,
                words: { $0 }
            ) {
                controller?.setModel(screen.review, agent: picking.agent.name, $0)
                pickingName = nil
            }
        }
        .onChange(of: screen.programId) { programId in
            if !programId.isEmpty {
                onAdded(programId)
            }
        }
    }

    private var picking: Picking? {
        guard let pickingName, let file = screen.file,
              let agent = file.agents.first(where: { $0.name == pickingName && $0.needsModel }) else { return nil }
        return Picking(file: file, agent: agent)
    }

    private var unread: some View {
        let isRefused = screen.review.problemId == SdkSidecarReviewProblemRefused
        return KitMessage(
            text: isRefused
                ? sidecarText("programs_import_unreadable") : BotReviewWords.problem(
                    screen.review.problemId, deviceName: screen.review.problemDeviceName
                ) ?? "",
            action: isRefused
                ? KitAction(label: sidecarText("programs_import_file"), run: onChoose)
                : screen.review.isNotYet
                    ? nil : KitAction(label: String(localized: "Retry")) { controller?.review() },
            isInCard: true
        )
    }
}

/// All of what the file holds, in its own words.
private struct BotImportFile: View {
    let file: BotImportScreen.File
    let isActing: Bool
    let onPick: (_ agent: String) -> Void

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: file.name,
                    supporting: KitRules.facts([sidecarText("bot_run_untrusted_text"), file.about]),
                    isWhole: true
                )
                if !file.templateOrigin.isEmpty {
                    KitRow(
                        title: sidecarText("programs_template_name"), end: .value(file.templateOrigin), isWhole: true
                    )
                }
                // neither comes along: said here, not found out later
                if let trigger = file.trigger {
                    KitRow(
                        title: sidecarText("programs_schedule"), supporting: trigger.isEmpty ? nil : trigger,
                        end: .value(String(localized: "Off")), isWhole: true
                    )
                }
                if let byteCount = file.historyByteCount {
                    KitRow(
                        title: String(localized: "History"),
                        supporting: byteCount == 0 ? nil : sidecarSize(byteCount),
                        end: .value(sidecarText("programs_stays_in_file")), isWhole: true
                    )
                }
                // whole and in code, to be compared
                VStack(alignment: .leading, spacing: 0) {
                    KitRow(title: sidecarText("programs_file_digest"))
                    KitCardText(text: file.sha256, isCode: true)
                }
            }
        }
        ForEach(file.agents) { agent in
            KitSection(title: agent.id == file.agents.first?.id ? sidecarText("bot_agents_title") : nil) {
                KitGroup { rows(agent) }
            }
        }
    }

    /// What the core says of one agent, the model it needs, what it may use,
    /// and what it may spend.
    @ViewBuilder
    private func rows(_ agent: BotImportScreen.Agent) -> some View {
        KitRow(
            title: agent.name,
            supporting: KitRules.facts([agent.role, agent.profile, agent.checkText]),
            end: agent.needsModel ? .none : .value(agent.model),
            isWhole: true
        )
        if agent.needsModel {
            KitCardText(
                text: agent.needsPlan
                    ? sidecarText("programs_model_on_plan", sidecarName(agent.model))
                    : sidecarText("programs_model_refused", sidecarName(agent.model)),
                isLarge: true
            )
            KitRow(
                title: sidecarText("programs_choose_model"),
                end: .go(agent.chosenModel.isEmpty ? nil : agent.chosenModel),
                isEnabled: !isActing
            ) { onPick(agent.name) }
        }
        KitRow(
            title: sidecarText("programs_tools"),
            supporting: KitRules.facts([
                agent.hasProfileTools ? sidecarText("programs_profile_tools") : nil,
                agent.tools.isEmpty ? String(localized: "None") : BotScheduleWords.list(agent.tools),
            ])
        )
        if !agent.droppedTools.isEmpty {
            KitRow(
                title: sidecarText("programs_dropped_tools"), supporting: BotScheduleWords.list(agent.droppedTools)
            )
        }
        if let budget = agent.budget {
            KitRow(
                title: sidecarText("programs_budget"),
                supporting: KitRules.facts([
                    BotImportWords.budget(budget),
                    agent.isBudgetLowered ? agent.fileBudget.map {
                        sidecarText("programs_budget_lowered", BotImportWords.budget($0))
                    } : nil,
                ])
            )
        }
    }
}

enum BotImportWords {
    /// "Run $0.50 · Month $4": a kind with no limit is left out.
    static func budget(_ budget: BotImportScreen.Budget) -> String {
        KitRules.facts([
            limit(sidecarText("bot_wait_holds_run"), budget.runNanoUsd),
            limit(sidecarText("programs_day"), budget.dayNanoUsd),
            limit(sidecarText("programs_month"), budget.monthNanoUsd),
        ]) ?? String(localized: "None")
    }

    private static func limit(_ title: String, _ nanoUsd: Int64) -> String? {
        nanoUsd == 0 ? nil : [title, KitMoney.text(nanoUsd: nanoUsd, form: .exact)].joined(separator: " ")
    }
}
