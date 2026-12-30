//
//  ModelTuningView.swift
//  URnetwork
//
//  One model's page of the tuning: how it stands and the one thing to do next,
//  what it found, on both sides, and the settings in use with the way back.
//  The form that starts one says what it takes, who pays and the most it may
//  use before anything runs.
//

import SwiftUI
import URnetworkSdk

struct ModelTuningView: View {
    let place: TuningPlace
    let openSupport: () -> Void

    var body: some View {
        SidecarScreen(open: { ModelTuningController($0, place: place) }) { screen, controller in
            ModelTuningPage(
                screen: screen ?? ModelTuningScreen(), controller: controller, openSupport: openSupport
            )
        }
    }
}

private struct ModelTuningPage: View {
    @EnvironmentObject private var host: SidecarHost
    @State private var asked: KitConfirmation?
    /// the new limit of a tuning that reached the one it had, as it is typed;
    /// nil until the person types
    @State private var limit: String?

    let screen: ModelTuningScreen
    let controller: ModelTuningController?
    let openSupport: () -> Void

    private var isCharged: Bool { screen.start?.isCharged ?? (screen.progress?.isCharged == true) }

    var body: some View {
        KitScreen(title: screen.name.isEmpty ? sidecarText("tuning_title") : screen.name) {
            KitPageNote(screen.fullName)
            if let device = screen.device {
                KitSection {
                    KitGroup { runsOn(device) }
                }
            }
            // a sheet over the page says its own
            if let failed = screen.failed, screen.start == nil, screen.send == nil {
                KitSection {
                    TuningFailedLine(failed: failed, isCharged: isCharged, screen: screen, controller: controller)
                }
            }
            KitRead(
                shown: screen.shown,
                words: .page(
                    empty: sidecarText("picker_group_gone"), failed: away ?? sidecarText("models_unread"),
                    unavailable: away
                ),
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                state
                if let result = screen.result, screen.stateId != SdkSidecarTuningEnded {
                    found(result)
                }
                inUse
                if screen.canForget || screen.actId == SdkSidecarTuningActForget {
                    KitSection {
                        KitGroup { forget }
                    }
                }
            }
        }
        .kitConfirmation($asked)
        .sidecarSheet(screen.start, id: { _ in "start" }, onClose: { controller?.closeStart() }) {
            TuningStartSheet(start: $0, screen: screen, controller: controller)
        }
        .sidecarSheet(screen.send, id: \.tuningId, onClose: { controller?.closeSend() }) {
            TuningSendSheet(send: $0, screen: screen, controller: controller) {
                controller?.closeSend()
                openSupport()
            }
        }
        .task(id: runsInThisApp) {
            // another model's may run while this one doesn't
            if let runsInThisApp, screen.busyName.isEmpty {
                host.setTuning(runsInThisApp)
            }
        }
        // another suggestion is another field
        .kitOnChange(of: screen.tuningId + "\n" + screen.goOnLimitText) { _ in limit = nil }
    }

    /// Nil while the page doesn't say: it isn't read, or is about another
    /// computer.
    private var runsInThisApp: Bool? {
        guard screen.shown.body == .content, screen.device == nil else { return nil }
        return screen.isRunning && screen.pausesAway
    }

    private var away: String? { TuningWords.away(screen.shown.errorId, screen.device) }

    /// The other computer that runs what the page shows, and whether it answers.
    private func runsOn(_ device: TuningDevice) -> some View {
        KitRow(
            title: TuningWords.name(device),
            supporting: sidecarText("bot_agent_runs_on"),
            end: device.isAway ? BotHarnessWords.status(device.statusId) : .none,
            isWhole: true
        )
    }

    // MARK: how it stands

    @ViewBuilder
    private var state: some View {
        if let progress = screen.progress, screen.isRunning || screen.stateId == SdkSidecarTuningPaused {
            KitSection {
                KitGroup {
                    KitProgressLines(
                        progress: KitRules.progress(
                            done: Int64(progress.runs), failed: 0, total: Int64(progress.runs + progress.likelyRuns)
                        ),
                        dot: screen.isRunning ? .working : .waiting,
                        words: TuningWords.progress(progress, isRunning: screen.isRunning),
                        activity: screen.isRunning
                            ? nil : TuningWords.pause(screen.pauseId, until: screen.until, on: screen.device)
                    )
                    .padding(.horizontal, KitSpace.edge)
                    .padding(.vertical, KitSpace.m)
                }
            }
        }
        switch screen.stateId {
        case SdkSidecarTuningElsewhere:
            KitPageNote(sidecarText("tuning_elsewhere"))
        case SdkSidecarTuningCannot:
            KitSection {
                KitMessage(
                    text: screen.whyNot.map(TuningWords.whyNot) ?? sidecarText("sidecar_state_unavailable"),
                    isInCard: true
                )
            }
        case SdkSidecarTuningRunning:
            TuningAwayNotes(pausesAway: screen.pausesAway, isCharged: screen.progress?.isCharged == true)
            button(
                KitAction(label: sidecarText("bot_run_stop"), isEnabled: !screen.isActing) {
                    controller?.stopTuning(screen.tuningId)
                },
                act: SdkSidecarTuningActStop
            )
        case SdkSidecarTuningPaused:
            KitPageNote(screen.isUpdated ? sidecarText("tuning_updated_app") : nil)
            goOn
        case SdkSidecarTuningReady:
            KitPageNote(sidecarText("tuning_line"))
            KitPageNote(TuningWords.pays(screen))
        default:
            verdict
        }
        // a refusal for the same reason says it already
        if !screen.busyName.isEmpty, screen.failed?.reasonId != SdkSidecarTuningBusy {
            KitPageNote(TuningWords.busy(screen.busyName))
        }
        if screen.stateId != SdkSidecarTuningBetter {
            startButton
        }
        if let unfinished = screen.unfinished {
            measured(unfinished)
        }
    }

    /// What it measured until then, which can be sent as a result can.
    @ViewBuilder
    private func measured(_ unfinished: ModelTuningScreen.Unfinished) -> some View {
        KitPageNote(sidecarText("tuning_unfinished"))
        if unfinished.canSend {
            KitButton(
                action: KitAction(label: sidecarText("tuning_send_title")) {
                    controller?.openSend(screen.tuningId)
                },
                weight: .text
            )
            .padding(.horizontal, KitSpace.s)
            .padding(.top, KitSpace.s)
        }
        if !unfinished.sentDay.isEmpty {
            KitPageNote(sidecarText("tuning_sent", TuningWords.day(unfinished.sentDay)))
        }
    }

    private func button(_ action: KitAction, act: String, weight: KitWeight = .secondary) -> some View {
        KitButton(action: action, weight: weight, isFullWidth: true, isBusy: screen.actId == act)
            .padding(.top, KitSpace.gap(.block))
    }

    /// The way to the form. The page's one filled button, unless another act
    /// comes first.
    @ViewBuilder
    private var startButton: some View {
        let isFirst = screen.firstActId == SdkSidecarTuningActBegin
        if isFirst || screen.secondActId == SdkSidecarTuningActBegin {
            let isAgain = !screen.tuningId.isEmpty || screen.inUse != nil
            button(
                KitAction(label: isAgain ? sidecarText("tuning_again") : sidecarText("tuning_start")) {
                    controller?.openStart()
                },
                act: SdkSidecarTuningActBegin, weight: isFirst ? .primary : .secondary
            )
        }
    }

    /// Goes on with a paused tuning, under a higher limit where it reached the
    /// one it had. What that costs stands over it.
    @ViewBuilder
    private var goOn: some View {
        if screen.firstActId == SdkSidecarTuningActGoOn {
            if let left = screen.progress.flatMap(TuningResultFacts.costLeft) {
                KitSection {
                    KitGroup { KitFacts(facts: [left]) }
                }
            }
            if screen.needsLimit {
                TuningLimitField(
                    isCharged: screen.progress?.isCharged == true, text: limit ?? screen.goOnLimitText,
                    isInvalid: screen.failed?.reasonId == SdkSidecarTuningLimitInvalid
                ) { limit = $0 }
                    .id(screen.tuningId + "\n" + screen.goOnLimitText)
                    .padding(.top, KitSpace.gap(.block))
            }
            button(
                KitAction(label: String(localized: "Continue"), isEnabled: screen.canGoOn && !screen.isActing) {
                    controller?.goOn(
                        screen.tuningId, limit: screen.needsLimit ? limit ?? screen.goOnLimitText : ""
                    )
                },
                act: SdkSidecarTuningActGoOn, weight: .primary
            )
        }
    }

    /// What a finished tuning says, with the use of what it found and the
    /// sending of it.
    @ViewBuilder
    private var verdict: some View {
        if let words = TuningWords.verdict(screen.stateId) {
            KitSection {
                KitMessage(text: words, isInCard: true)
            }
        }
        if let result = screen.result {
            if screen.stateId == SdkSidecarTuningBetter {
                if screen.firstActId == SdkSidecarTuningActUse {
                    button(
                        KitAction(label: sidecarText("tuning_use"), isEnabled: result.canUse && !screen.isActing) {
                            controller?.use(result)
                        },
                        act: SdkSidecarTuningActUse, weight: .primary
                    )
                }
                startButton
            }
            if !result.sentDay.isEmpty {
                KitPageNote(sidecarText("tuning_sent", TuningWords.day(result.sentDay)))
            } else if result.canSend {
                KitButton(
                    action: KitAction(label: sidecarText("tuning_send_title")) {
                        controller?.openSend(result.tuningId)
                    },
                    weight: .text
                )
                .padding(.horizontal, KitSpace.s)
                .padding(.top, KitSpace.s)
            }
        }
    }

    // MARK: what it found

    /// What was measured, on both sides, and always what that covers.
    @ViewBuilder
    private func found(_ result: ModelTuningScreen.Result) -> some View {
        if !result.isNothingFound {
            KitSection {
                KitGroup {
                    KitFacts(facts: TuningResultFacts.facts(of: result))
                    settings(result.settings)
                }
            }
            if result.isCarefulLost {
                KitSection {
                    KitNote(text: sidecarText("tuning_careful_lost"), tone: .caution)
                }
            }
            if result.careful?.isRough == true {
                KitPageNote(sidecarText("tuning_careful_rough"))
            }
        }
        KitPageNote(sidecarText("tuning_covers"))
    }

    private func settings(_ settings: [ModelTuningScreen.Setting]) -> some View {
        ForEach(Array(settings.enumerated()), id: \.offset) { _, setting in
            KitRow(
                title: TuningWords.setting(setting.name),
                end: .value(
                    !setting.effort.isEmpty
                        ? setting.effort : setting.isOn ? String(localized: "On") : String(localized: "Off")
                ),
                isWhole: true
            )
        }
    }

    // MARK: the settings in use

    private var inUse: some View {
        KitSection(title: sidecarText("overrun_active")) {
            KitGroup {
                if let inUse = screen.inUse {
                    KitRow(
                        title: sidecarText("tuning_yours", TuningWords.day(inUse.day)),
                        supporting: inUse.staleId.isEmpty
                            ? sidecarText("tuning_all_devices") : TuningWords.stale(inUse.staleId, name: screen.name)
                    )
                    if inUse.staleId.isEmpty {
                        settings(inUse.settings)
                    }
                    KitRow(
                        title: sidecarText("tuning_go_back"),
                        end: screen.actId == SdkSidecarTuningActGoBack ? .busy : .none,
                        isEnabled: !screen.isActing,
                        isWhole: true
                    ) { controller?.goBack(from: inUse) }
                } else {
                    KitRow(title: sidecarText("tuning_release_settings"))
                }
            }
        }
    }

    private var forget: some View {
        KitRow(
            title: sidecarText("tuning_delete"),
            end: screen.actId == SdkSidecarTuningActForget ? .busy : .none,
            isEnabled: !screen.isActing
        ) {
            // of the tuning that is asked about, whatever the page shows then
            let tuningId = screen.tuningId
            asked = KitConfirmation(
                title: sidecarText("tuning_delete"),
                message: sidecarText("tuning_delete_line"),
                action: KitAction(label: String(localized: "Remove"), isDanger: true) { controller?.forget(tuningId) }
            )
        }
    }
}

/// What a result says in figures, the release's settings beside the ones that
/// were found, and what the rest of a paused tuning costs.
enum TuningResultFacts {
    /// Nil where nothing is charged, or the amount isn't known.
    static func costLeft(_ progress: ModelTuningScreen.Progress) -> KitFact? {
        guard progress.isCharged, 0 < progress.mostNanoUsd else { return nil }
        return KitFact(
            label: sidecarText("tuning_cost_left"),
            value: TuningWords.cost(likelyNanoUsd: progress.likelyNanoUsd, mostNanoUsd: progress.mostNanoUsd)
        )
    }

    static func facts(of result: ModelTuningScreen.Result) -> [KitFact] {
        var facts = [
            KitFact(label: sidecarText("tuning_fact_solved"), value: of(result.solved, result.runs)),
            KitFact(label: sidecarText("tuning_fact_solved_before"), value: of(result.solvedBefore, result.runs)),
        ]
        if let percent = result.costPercent {
            facts.append(KitFact(
                label: sidecarText("tuning_fact_cost"), value: TuningWords.change(percent: percent), tone: tone(percent)
            ))
        }
        if let percent = result.timePercent {
            facts.append(KitFact(
                label: sidecarText("tuning_fact_time"), value: TuningWords.change(percent: percent), tone: tone(percent)
            ))
        }
        if let careful = result.careful {
            facts.append(KitFact(
                label: sidecarText("tuning_fact_careful"),
                value: sidecarText(
                    "tuning_careful", careful.solved.formatted(), careful.runs.formatted(),
                    careful.solvedBefore.formatted()
                ),
                tone: result.isCarefulLost ? .caution : nil
            ))
        }
        return facts
    }

    private static func of(_ count: Int, _ total: Int) -> String {
        sidecarText("program_status_progress_count", count.formatted(), total.formatted())
    }

    private static func tone(_ percent: Int) -> KitTone? { percent < 0 ? .good : 0 < percent ? .caution : nil }
}

/// What leaving the app does to a tuning that runs in it, and that one the
/// person pays for may then wait for them.
private struct TuningAwayNotes: View {
    let pausesAway: Bool
    let isCharged: Bool

    var body: some View {
        if pausesAway {
            KitPageNote(sidecarText("tuning_keep_open"))
            KitPageNote(isCharged ? sidecarText("tuning_away_paid") : nil)
        }
    }
}

/// Why the last act wasn't done, until the person has read it.
struct TuningFailedLine: View {
    let failed: ModelTuningScreen.Failed
    let isCharged: Bool
    let screen: ModelTuningScreen
    let controller: ModelTuningController?

    var body: some View {
        let words = TuningWords.failed(failed, isCharged: isCharged, in: screen)
        KitMessage(
            text: words,
            action: KitAction(label: String(localized: "Got it")) { controller?.clearFailed() },
            isInCard: true
        )
        .onAppear { KitAnnouncement.say(words) }
    }
}

/// The most that a tuning may use: money, or runs where a plan or this device
/// pays.
private struct TuningLimitField: View {
    let isCharged: Bool
    let text: String
    let isInvalid: Bool
    let onChange: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            BotFormField(
                label: isCharged ? sidecarText("tuning_limit_money") : sidecarText("tuning_limit_runs"),
                value: text, kind: .amount, onChange: onChange
            )
            if isInvalid {
                let words = TuningWords.limit(isCharged: isCharged)
                KitNote(text: words, tone: .danger)
                    .onAppear { KitAnnouncement.say(words) }
            }
            KitNote(text: sidecarText("tuning_limit_line"))
        }
    }
}

// MARK: the form that starts one

/// What the tuning takes, who pays, and the most that it may use, before
/// anything starts.
struct TuningStartSheet: View {
    /// as the person typed it, nil until they do: the suggestion may come
    /// after the sheet
    @State private var typed: String?

    let start: ModelTuningScreen.Start
    let screen: ModelTuningScreen
    let controller: ModelTuningController?

    private var limit: String { typed ?? start.limitText }
    private var isRead: Bool { start.shown.body == .content }
    private var isLimitInvalid: Bool { screen.failed?.reasonId == SdkSidecarTuningLimitInvalid }

    var body: some View {
        KitSheet(heading: sidecarText("tuning_start_title", sidecarName(screen.name))) {
            KitRead(
                shown: start.shown,
                words: .page(
                    empty: sidecarText("tuning_estimate_failed"), failed: sidecarText("tuning_estimate_failed")
                ),
                onRetry: { controller?.openStart() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if isRead {
                KitSection {
                    KitGroup { KitFacts(facts: Self.facts(of: start, on: screen.device)) }
                }
                KitPageNote(TuningWords.pays(screen))
                KitPageNote(start.isGuess ? sidecarText("tuning_guess") : nil)
                TuningLimitField(isCharged: start.isCharged, text: limit, isInvalid: isLimitInvalid) { typed = $0 }
                    .id(start.limitText)
                    .padding(.top, KitSpace.gap(.block))
                KitPageNote(sidecarText("tuning_covers"))
                TuningAwayNotes(pausesAway: screen.pausesAway, isCharged: start.isCharged)
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if let failed = screen.failed, failed.actId == SdkSidecarTuningActBegin, !isLimitInvalid {
                    TuningFailedLine(
                        failed: failed, isCharged: start.isCharged, screen: screen, controller: controller
                    )
                }
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { controller?.closeStart() },
                    primary: KitAction(
                        label: sidecarText("compute_launch_start"), isEnabled: isRead && start.canStart && !screen.isActing
                    ) { controller?.begin(limit: limit) },
                    isBusy: screen.actId == SdkSidecarTuningActBegin
                )
            }
        }
    }

    static func facts(of start: ModelTuningScreen.Start, on device: TuningDevice?) -> [KitFact] {
        var facts: [KitFact] = []
        if let device {
            facts.append(KitFact(label: sidecarText("bot_agent_runs_on"), value: TuningWords.name(device)))
        }
        if start.isCharged {
            facts.append(KitFact(
                label: sidecarText("cloud_cost"),
                value: TuningWords.cost(likelyNanoUsd: start.likelyNanoUsd, mostNanoUsd: start.mostNanoUsd)
            ))
        }
        if 0 < start.likelySeconds {
            facts.append(KitFact(
                label: sidecarText("tuning_duration"),
                value: sidecarText("tuning_about", BotWorkWords.duration(seconds: start.likelySeconds))
            ))
        }
        facts.append(KitFact(
            label: sidecarText("bot_runs"),
            value: TuningWords.about(likely: start.likelyRuns.formatted(), most: start.mostRuns.formatted())
        ))
        return facts
    }
}
