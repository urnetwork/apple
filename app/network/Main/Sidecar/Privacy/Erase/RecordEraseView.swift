//
//  RecordEraseView.swift
//  URnetwork
//
//  Settings > Privacy > Erase from the record (owner decision 1614): a session,
//  a message or an entry is found, the page says what goes and what stays, and
//  the red button under all of it is the one yes. There is no second question.
//

import SwiftUI
import URnetworkSdk

struct RecordEraseView: View {
    let target: RecordEraseTarget

    var body: some View {
        SidecarScreen(open: { [target] in RecordEraseController($0, target: target) }) { screen, controller in
            RecordErasePage(target: target, screen: screen ?? Self.before(target), controller: controller)
                // what was typed is one person's
                .id(controller.map { ObjectIdentifier($0) })
        }
    }

    /// Until the first read: a page that was opened with a session counts, and
    /// shows no search.
    private static func before(_ target: RecordEraseTarget) -> RecordEraseScreen {
        RecordEraseScreen(
            stepId: target == .find ? SdkSidecarRecordEraseStepFind : SdkSidecarRecordEraseStepPlanning
        )
    }
}

private struct RecordErasePage: View {
    let target: RecordEraseTarget
    let screen: RecordEraseScreen
    let controller: RecordEraseController?

    @State private var query = ""

    private var canGoBack: Bool { screen.canGoBack(from: target) }

    var body: some View {
        KitScreen(title: RecordEraseWords.title(screen)) {
            if screen.stepId == SdkSidecarRecordEraseStepFind {
                find
            } else if let plan = screen.plan, isReviewed {
                RecordEraseReview(plan: plan, asked: screen.asked, isCounting: isCounting, controller: controller)
            } else if let activity = RecordEraseWords.activity(screen.stepId) {
                RecordEraseActivity(text: activity)
            } else {
                outcome
            }
        }
        // Back goes to the search until the page began without it
        .navigationBarBackButtonHidden(canGoBack)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                if canGoBack {
                    Button {
                        controller?.back()
                    } label: {
                        Label("Back", systemImage: "chevron.backward")
                    }
                }
            }
        }
        .onChange(of: query) { controller?.setQuery($0) }
        .kitOnChange(of: screen.stepId) { stepId in
            let lines = RecordEraseWords.activity(stepId).map { [$0] } ?? RecordEraseWords.outcome(screen)
            if !lines.isEmpty { KitAnnouncement.say(lines.joined(separator: " ")) }
        }
    }

    private var isCounting: Bool { screen.stepId == SdkSidecarRecordEraseStepPlanning }
    private var isReviewed: Bool { isCounting || screen.stepId == SdkSidecarRecordEraseStepReview }

    // MARK: finding

    @ViewBuilder
    private var find: some View {
        KitPageNote(sidecarText("record_erase_line"))
        KitSection {
            HStack(spacing: KitSpace.s) {
                KitSearch(text: $query, label: sidecarText("record_erase_search"))
                if screen.searchId == SdkSidecarSessionSearchRunning {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityHidden(true)
                }
            }
        }
        if let search = RecordEraseWords.search(screen.searchId) {
            KitStaleLine(text: search.text, onRetry: search.canRetry ? { controller?.searchAgain() } : nil)
        }
        // an entry's ID finds it where no session is listed
        if screen.shown.body == .content || !screen.rows.isEmpty {
            found
        } else {
            KitRead(
                shown: screen.shown,
                words: .init(
                    empty: RecordEraseWords.nothing(screen) ?? sidecarText("record_erase_empty"),
                    failed: sidecarText("record_erase_error_failed"),
                    unavailable: RecordEraseWords.error(screen.shown.errorId)
                ),
                onRetry: { controller?.refresh() }
            ) {}
        }
    }

    @ViewBuilder
    private var found: some View {
        if screen.shown.stale != .none {
            KitStaleLine(
                text: KitReadWords.stale(screen.shown), onRetry: screen.shown.canRetry ? { controller?.refresh() } : nil
            )
        }
        if let nothing = RecordEraseWords.nothing(screen) {
            KitMessage(text: nothing)
        } else {
            KitSection {
                KitRows(rows: screen.rows) { row in
                    KitRow(
                        title: RecordEraseWords.title(row), supporting: RecordEraseWords.facts(row), end: .go(),
                        action: { controller?.choose(row) }
                    )
                }
            }
        }
        KitPageNote(screen.moreCount == 0 ? nil : sidecarText("record_erase_more", screen.moreCount))
    }

    // MARK: what came of it

    @ViewBuilder
    private var outcome: some View {
        ForEach(RecordEraseWords.outcome(screen), id: \.self) { KitPageNote($0) }
        if screen.stepId == SdkSidecarRecordEraseStepDone, screen.plan?.canTakeTeam == true {
            KitSection {
                KitButton(action: KitAction(label: sidecarText("record_erase_take_team")) { controller?.takeTeam() })
            }
        }
        if screen.canRetry {
            KitSection {
                KitButton(
                    action: KitAction(
                        label: screen.stepId == SdkSidecarRecordEraseStepUnsure
                            ? sidecarText("waiting_look_again") : String(localized: "Retry")
                    ) { controller?.retry() }
                )
            }
        }
    }
}

private struct RecordEraseActivity: View {
    let text: String

    var body: some View {
        KitSection {
            HStack(spacing: KitSpace.s) {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
                KitPlainText(text: text)
            }
            .padding(.horizontal, KitSpace.edge)
        }
    }
}

/// What goes and what stays, whole and in this order, then the button: nobody
/// opens a "more" to learn what isn't erased.
private struct RecordEraseReview: View {
    let plan: RecordEraseScreen.Plan
    /// what the button says yes to, nil for no button
    let asked: RecordEraseScreen.Plan?
    /// the plan is the last one, and another is being counted
    let isCounting: Bool
    let controller: RecordEraseController?

    private static let faintOpacity = 0.5

    var body: some View {
        KitPageNote(RecordEraseWords.about(plan))
        KitPageNote(plan.isTeam ? sidecarText("record_erase_team_line") : nil)
        KitPageNote(plan.subjectId == SdkSidecarRecordEraseMessage ? sidecarText("record_erase_message_whole") : nil)
        choices
        if isCounting {
            RecordEraseActivity(text: sidecarText("record_erase_counting"))
        }
        counted
            .opacity(isCounting ? Self.faintOpacity : 1)
        if !isCounting {
            others
            if let asked {
                KitPageNote(sidecarText("record_erase_undone"))
                KitSection {
                    KitButton(
                        action: KitAction(label: sidecarText("record_erase_yes"), isDanger: true) {
                            controller?.erase(asked)
                        },
                        weight: .primary,
                        isFullWidth: true
                    )
                }
            }
        }
    }

    /// In use while it is counted: each only counts anew.
    @ViewBuilder
    private var choices: some View {
        if plan.canChooseScope {
            KitSection(title: sidecarText("record_erase_scope")) {
                KitGroup {
                    ForEach(RecordEraseWords.scopeIds, id: \.self) { id in
                        KitRow(
                            title: RecordEraseWords.scope(id), end: .choice(isChosen: id == plan.scopeId), isWhole: true,
                            action: { controller?.choose(scopeId: id) }
                        )
                    }
                }
            }
        }
        if plan.helperCount != 0 {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("record_erase_helpers", plan.helperCount),
                        end: .toggle(isOn: plan.isWithHelpers, onChange: { controller?.setHelpers($0) }), isWhole: true
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var counted: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !plan.goes.isEmpty {
                KitSection(title: sidecarText("record_erase_goes")) {
                    lines(plan.goes.map(RecordEraseWords.goes))
                }
            }
            ForEach(RecordEraseWords.among(plan), id: \.self) { KitPageNote($0) }
            let stays = plan.stays.compactMap(RecordEraseWords.stays)
            if !stays.isEmpty {
                KitSection(title: sidecarText("record_erase_stays")) { lines(stays) }
            }
        }
    }

    private func lines(_ lines: [String]) -> some View {
        KitGroup {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in KitRow(title: line, isWhole: true) }
        }
    }

    /// More that could go. Each opens its own count.
    @ViewBuilder
    private var others: some View {
        let actions = [
            plan.canTakeSession
                ? KitAction(label: sidecarText("record_erase_take_session")) { controller?.takeSession() } : nil,
            plan.canTakeTeam ? KitAction(label: sidecarText("record_erase_take_team")) { controller?.takeTeam() } : nil,
        ].compactMap { $0 }
        if !actions.isEmpty {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    ForEach(actions) { KitButton(action: $0) }
                }
            }
        }
    }
}
