//
//  AgentSettingsView.swift
//  URnetwork
//
//  Settings › Agents (DESIGN-UI T72): what a run takes where nothing else
//  says, then what is read for work left open. A choice is kept at once, with
//  Undo for a while.
//

import SwiftUI
import UniformTypeIdentifiers
import URnetworkSdk

struct AgentSettingsView: View {
    /// opens the person's instructions (T34)
    let openInstructions: () -> Void
    /// opens git outside URnetwork (T78)
    let openGit: () -> Void
    /// opens the folders of this device that agents may use, nil where it has none
    let openFolders: (() -> Void)?

    var body: some View {
        SidecarScreen(open: { AgentSettingsController($0) }) { screen, controller in
            AgentSettingsPage(
                screen: screen ?? AgentSettingsScreen(), controller: controller, openInstructions: openInstructions,
                openGit: openGit, openFolders: openFolders
            )
        }
    }
}

private enum AgentSettingsSheet: String, Identifiable {
    case defaultDeadline, longestDeadline, day, time

    var id: String { rawValue }
}

private struct AgentSettingsPage: View {
    let screen: AgentSettingsScreen
    let controller: AgentSettingsController?
    let openInstructions: () -> Void
    let openGit: () -> Void
    let openFolders: (() -> Void)?

    @State private var sheet: AgentSettingsSheet?
    @State private var isChoosingFolder = false

    private var words: KitReadWords {
        .page(empty: sidecarText("agent_prefs_unavailable"), failed: sidecarText("agent_prefs_unavailable"))
    }

    var body: some View {
        KitScreen(title: sidecarText("bot_harness_title")) {
            notice
            KitRead(shown: screen.shown, words: words, skeletonCount: 5, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                KitSection {
                    KitGroup {
                        instructions
                        KitRow(
                            title: sidecarText("git_title"), supporting: sidecarText("git_row"), end: .go(),
                            action: openGit
                        )
                        if let openFolders {
                            KitRow(title: sidecarText("given_folders_title"), end: .go(), action: openFolders)
                        }
                    }
                }
                defaults
            }
            // while the page isn't known, or can't be, its line stands once
            if screen.shown.body != .skeleton, screen.shown.body != .unavailable {
                digest
                folders
                approvals
            }
        }
        .sidecarSheet(sheet, id: \.id, onClose: { sheet = nil }) { choice($0) }
        .sidecarSheet(screen.review, id: \.revision, onClose: { controller?.cancelReview() }) { review in
            if let asked = AgentSettingsWords.question(review) {
                SidecarQuestion(
                    title: asked.title,
                    message: asked.message,
                    confirm: KitAction(
                        label: asked.button, isDanger: review.kindId != SdkSidecarAgentReviewHedge,
                        isEnabled: controller != nil
                    ) { controller?.confirm(review) },
                    onCancel: { controller?.cancelReview() }
                )
            }
        }
        #if os(macOS)
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { chosen in
            if case .success(let folder) = chosen {
                controller?.add(folder: folder)
            }
        }
        #endif
    }

    /// What the last change came to: why it wasn't kept, or Undo for a while.
    @ViewBuilder
    private var notice: some View {
        if !screen.errorId.isEmpty {
            KitSection {
                KitMessage(
                    text: AgentSettingsWords.error(screen.errorId),
                    action: KitAction(label: String(localized: "Got it")) { controller?.clearError() },
                    isInCard: true
                )
            }
        } else if !screen.undoId.isEmpty {
            KitSection {
                KitMessage(
                    text: sidecarText("agent_prefs_saved"),
                    action: KitAction(label: sidecarText("burner_undo")) { controller?.undo() },
                    isInCard: true
                )
            }
        }
    }

    private var instructions: some View {
        KitRow(
            title: sidecarText("agent_prefs_instructions"),
            supporting: screen.instructionsByteCount == 0
                ? String(localized: "None")
                : screen.instructionsChangedAt.map { sidecarText("agent_prefs_changed") + " " + sidecarWhen($0) },
            end: .go(),
            action: openInstructions
        )
    }

    @ViewBuilder
    private var defaults: some View {
        let isEnabled = screen.canChange && controller != nil
        KitSection(title: sidecarText("agent_prefs_hedge"), note: sidecarText("agent_prefs_hedge_help")) {
            if screen.hedgeId.isEmpty {
                KitNote(text: sidecarText("agent_prefs_update"))
            } else {
                KitChoice(
                    label: sidecarText("agent_prefs_hedge"),
                    options: [
                        KitOption(id: SdkSidecarAgentHedgeAuto, label: sidecarText("auto"), isEnabled: isEnabled),
                        KitOption(id: SdkSidecarAgentHedgeOn, label: String(localized: "On"), isEnabled: isEnabled),
                        KitOption(id: SdkSidecarAgentHedgeOff, label: String(localized: "Off"), isEnabled: isEnabled),
                    ],
                    selected: screen.hedgeId
                ) { controller?.setHedge($0) }
            }
        }
        KitSection(title: sidecarText("agent_prefs_busy"), note: sidecarText("agent_prefs_busy_help")) {
            if screen.whenBusyId.isEmpty {
                KitNote(text: sidecarText("agent_prefs_update"))
            } else {
                KitChoice(
                    label: sidecarText("agent_prefs_busy"),
                    options: [
                        KitOption(id: SdkSidecarAgentWhenBusyAuto, label: sidecarText("auto"), isEnabled: isEnabled),
                        KitOption(
                            id: SdkSidecarAgentWhenBusyNewSession, label: sidecarText("bot_run_new_session"),
                            isEnabled: isEnabled
                        ),
                        KitOption(
                            id: SdkSidecarAgentWhenBusyQueue, label: sidecarText("bot_run_queue"), isEnabled: isEnabled
                        ),
                    ],
                    selected: screen.whenBusyId
                ) { controller?.setWhenBusy($0) }
            }
        }
        if screen.defaultMinutes != 0 {
            KitSection(note: sidecarText("agent_prefs_deadline_help")) {
                KitGroup {
                    KitRow(
                        title: sidecarText("bot_deadline_default"),
                        end: .go(AgentSettingsWords.minutes(screen.defaultMinutes)),
                        isEnabled: isEnabled
                    ) { sheet = .defaultDeadline }
                    KitRow(
                        title: sidecarText("bot_deadline_maximum"),
                        end: .go(AgentSettingsWords.minutes(screen.longestMinutes)),
                        isEnabled: isEnabled,
                        isWhole: true
                    ) { sheet = .longestDeadline }
                    KitRow(
                        title: sidecarText("bot_deadline_notify"),
                        end: .toggle(isOn: screen.isToldOfFirstPass) { controller?.setToldOfFirstPass($0) },
                        isEnabled: isEnabled,
                        isWhole: true
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var digest: some View {
        if screen.digestShown.body == .content {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("agent_prefs_digest"),
                        supporting: sidecarText("agent_prefs_digest_help"),
                        end: .toggle(isOn: screen.digest.isOn) { isOn in
                            var next = screen.digest
                            next.isOn = isOn
                            controller?.setDigest(next)
                            if isOn {
                                // the system asks one time only. Where it shows
                                // none, the Bot does
                                Task { await BotProgramNotice.ask() }
                            }
                        },
                        isWhole: true
                    )
                    if screen.digest.isOn {
                        KitRow(
                            title: sidecarText("agent_prefs_digest_day"),
                            end: .go(AgentSettingsWords.day(screen.digest.day))
                        ) { sheet = .day }
                        KitRow(
                            title: sidecarText("agent_prefs_digest_time"),
                            end: .go(AgentSettingsWords.time(screen.digest))
                        ) { sheet = .time }
                    }
                }
            }
        } else {
            read(screen.digestShown, skeletonCount: 1)
        }
    }

    @ViewBuilder
    private var folders: some View {
        KitSectionTitle(text: sidecarText("agent_prefs_folders"))
            .padding(.top, KitSpace.gap(.section))
        read(screen.foldersShown)
        if screen.foldersShown.body == .content {
            KitRows(rows: screen.folders) { folder in
                KitRow(
                    title: sidecarAddress(folder.path),
                    supporting: AgentSettingsWords.folder(folder),
                    end: .act(KitAction(label: String(localized: "Remove")) { controller?.askRemove(folder) }),
                    isWhole: true
                )
            }
            if screen.hasMoreFolders {
                more(count: screen.folders.count) { controller?.loadMoreFolders() }
            }
        }
        KitSection(note: sidecarText("agent_prefs_folders_help")) {
            KitGroup {
                #if os(macOS)
                KitRow(
                    title: sidecarText("agent_prefs_add"), end: .go(), isEnabled: controller != nil
                ) { isChoosingFolder = true }
                #else
                // no picker here can prove that a folder is this member's
                // (QD-2085), so the page says why none is added
                KitRow(
                    title: sidecarText("agent_prefs_add"), supporting: sidecarText("agent_prefs_no_folders"),
                    isEnabled: false
                )
                #endif
            }
        }
    }

    /// How each repository's work finishes. A standing approval is taken back
    /// here, and given in a Finish (T36).
    @ViewBuilder
    private var approvals: some View {
        if !screen.approvals.isEmpty {
            KitSectionTitle(text: sidecarText("agent_prefs_standing"))
                .padding(.top, KitSpace.gap(.section))
                .padding(.bottom, KitSpace.gap(.tight))
            KitRows(rows: screen.approvals) { approval in
                KitRow(
                    title: approval.repository,
                    supporting: AgentSettingsWords.approval(approval),
                    end: approval.isStanding
                        ? .act(KitAction(label: sidecarText("agent_prefs_revoke")) { controller?.askRevoke(approval) })
                        : .value(String(localized: "Off")),
                    isWhole: true
                )
            }
            if screen.hasMoreApprovals {
                more(count: screen.approvals.count) { controller?.loadMoreApprovals() }
            }
        }
    }

    private func read(_ shown: KitShown, skeletonCount: Int = 2) -> some View {
        KitRead(
            shown: shown, words: words, skeletonCount: skeletonCount, isInCard: true, onRetry: { controller?.refresh() }
        ) {}
            .padding(.top, KitSpace.gap(.tight))
    }

    private func more(count: Int, _ ask: @escaping () -> Void) -> some View {
        KitSkeleton(count: 2)
            .padding(.top, KitSpace.gap(.tight))
            .onAppear(perform: ask)
            .id(count)
    }

    @ViewBuilder
    private func choice(_ sheet: AgentSettingsSheet) -> some View {
        switch sheet {
        case .defaultDeadline:
            AgentChoiceSheet(
                heading: sidecarText("bot_deadline_default"),
                choices: AgentSettingsWords.choices(AgentSettingsWords.defaultChoices, with: screen.defaultMinutes),
                chosen: screen.defaultMinutes,
                words: AgentSettingsWords.minutes
            ) { choose($0) { controller?.setDefaultMinutes($0) } }
        case .longestDeadline:
            AgentChoiceSheet(
                heading: sidecarText("bot_deadline_maximum"),
                choices: AgentSettingsWords.choices(AgentSettingsWords.longestChoices, with: screen.longestMinutes),
                chosen: screen.longestMinutes,
                words: AgentSettingsWords.minutes
            ) { choose($0) { controller?.setLongestMinutes($0) } }
        case .day:
            AgentChoiceSheet(
                heading: sidecarText("agent_prefs_day"),
                choices: Array(0..<7),
                chosen: screen.digest.day,
                words: { AgentSettingsWords.day($0) }
            ) {
                choose($0) { day in
                    var next = screen.digest
                    next.day = day
                    controller?.setDigest(next)
                }
            }
        case .time:
            AgentTimeSheet(digest: screen.digest) { choose($0) { controller?.setDigest($0) } }
        }
    }

    /// Nil when the one in force was chosen: the sheet only closes.
    private func choose<Value>(_ value: Value?, _ set: (Value) -> Void) {
        sheet = nil
        if let value {
            set(value)
        }
    }
}

/// A choice of one from a list, kept as it is chosen.
private struct AgentChoiceSheet<Value: Hashable>: View {
    let heading: String
    let choices: [Value]
    let chosen: Value
    let words: (Value) -> String
    /// nil for the one that is in force
    let onChoose: (Value?) -> Void

    var body: some View {
        KitSheet(heading: heading) {
            KitSection {
                KitGroup {
                    ForEach(choices, id: \.self) { choice in
                        KitRow(title: words(choice), end: .choice(isChosen: choice == chosen)) {
                            onChoose(choice == chosen ? nil : choice)
                        }
                    }
                }
            }
        } foot: {
            KitButton(
                action: KitAction(label: String(localized: "Cancel")) { onChoose(nil) },
                weight: .secondary, isFullWidth: true
            )
        }
    }
}

/// The digest's time, in the system's own picker.
private struct AgentTimeSheet: View {
    @State private var time: Date

    let digest: AgentSettingsScreen.Digest
    let onSet: (AgentSettingsScreen.Digest?) -> Void

    init(digest: AgentSettingsScreen.Digest, onSet: @escaping (AgentSettingsScreen.Digest?) -> Void) {
        self.digest = digest
        self.onSet = onSet
        _time = State(initialValue: AgentSettingsWords.date(digest))
    }

    var body: some View {
        KitSheet(heading: sidecarText("agent_prefs_digest")) {
            DatePicker(selection: $time, displayedComponents: .hourAndMinute) {
                Text(verbatim: sidecarText("agent_prefs_digest_time"))
            }
            .padding(.horizontal, KitSpace.edge)
            .padding(.top, KitSpace.gap(.block))
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel")) { onSet(nil) },
                primary: KitAction(label: String(localized: "Save")) {
                    let set = Calendar.current.dateComponents([.hour, .minute], from: time)
                    var next = digest
                    next.hour = set.hour ?? digest.hour
                    next.minute = set.minute ?? digest.minute
                    onSet(next == digest ? nil : next)
                }
            )
        }
    }
}
