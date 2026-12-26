//
//  TuningWords.swift
//  URnetwork
//
//  What the ids of a tuning say. An amount and a length of time come rounded
//  from the sdk, and are written here, never worked out.
//

import Foundation
import URnetworkSdk

enum TuningWords {
    static func name(_ device: TuningDevice) -> String {
        device.name.isEmpty ? sidecarText("remote_harnesses_unnamed") : device.name
    }

    /// How a computer that can be chosen is: why it can't be opened, where that
    /// is known.
    static func standing(_ device: TuningDevice) -> String {
        BotHarnessWords.denied(device.deniedById) ?? BotHarnessWords.state(device.statusId).words
    }

    /// Why a computer's tunings can't be read, nil where it has no reason with
    /// words of its own.
    static func away(_ errorId: String, _ device: TuningDevice?) -> String? {
        guard let device else {
            return errorId == SdkSidecarTuningOldUr ? sidecarText("ur_older_than_app") : nil
        }
        let holder = sidecarName(name(device))
        switch errorId {
        case SdkSidecarTuningOldDevice: return sidecarText("tuning_old_device", holder)
        case SdkSidecarThreadLinkNotAnswering: return sidecarText("sidecar_thread_link_not_answering", holder)
        case SdkSidecarThreadLinkStopped: return sidecarText("sidecar_thread_link_stopped", holder)
        case SdkSidecarThreadLinkStoppedCredit: return sidecarText("sidecar_thread_link_stopped_credit", holder)
        case SdkSidecarThreadLinkStoppedHold: return sidecarText("compute_hold")
        case SdkSidecarThreadLinkDenied: return sidecarText("bot_run_denied")
        default: return nil
        }
    }

    /// The name over the models that stand together. A plan's is its own, and
    /// so is another computer's that they run on.
    static func group(_ group: TuningScreen.Group, on device: TuningDevice?) -> String {
        switch group.kindId {
        case SdkSidecarTuningGroupActive: return sidecarText("tuning_group_active")
        case SdkSidecarTuningGroupYours: return sidecarText("tuning_group_yours")
        case SdkSidecarTuningGroupPlan:
            return group.planName.isEmpty ? sidecarText("picker_group_plans") : group.planName
        case SdkSidecarTuningGroupKey: return sidecarText("tuning_group_key")
        case SdkSidecarTuningGroupComputer: return device.map(name) ?? sidecarText("picker_group_device")
        case SdkSidecarTuningGroupCannot: return sidecarText("tuning_group_cannot")
        default: return sidecarText("tuning_group_balance")
        }
    }

    /// A model's line in the list: how its tuning stands, then whose settings
    /// it uses.
    static func row(_ row: TuningScreen.Row, on device: TuningDevice?) -> String? {
        let state: String?
        switch row.stateId {
        case SdkSidecarTuningRunning: state = runs(row.runs, of: row.likelyRuns)
        case SdkSidecarTuningPaused: state = pause(row.pauseId, until: row.until, on: device)
        case SdkSidecarTuningCannot: state = row.whyNot.map(whyNot) ?? sidecarText("sidecar_state_unavailable")
        default: state = verdict(row.stateId)
        }
        let settings: String?
        if row.inUseDay.isEmpty {
            settings = nil
        } else {
            settings = row.staleId.isEmpty
                ? sidecarText("tuning_yours", day(row.inUseDay)) : stale(row.staleId, name: row.name)
        }
        return KitRules.facts([state, settings, row.providerName.isEmpty ? nil : row.providerName])
    }

    /// What needs a look in the list: a tuning that runs, waits, or found
    /// something.
    static func end(_ row: TuningScreen.Row) -> KitEnd {
        switch row.stateId {
        case SdkSidecarTuningRunning: return .goStatus(.working, "")
        case SdkSidecarTuningPaused: return .goStatus(.waiting, "")
        case SdkSidecarTuningBetter: return .goStatus(.good, "")
        default: return .go()
        }
    }

    /// What a finished tuning came to, nil for one that isn't.
    static func verdict(_ stateId: String) -> String? {
        switch stateId {
        case SdkSidecarTuningBetter: return sidecarText("tuning_better")
        case SdkSidecarTuningNoBetter: return sidecarText("tuning_no_better")
        case SdkSidecarTuningCantTell: return sidecarText("tuning_cant_tell")
        case SdkSidecarTuningEnded: return sidecarText("tuning_ended")
        default: return nil
        }
    }

    /// "Runs: 84 of about 300".
    static func runs(_ runs: Int, of likely: Int) -> String {
        sidecarText("tuning_runs", runs.formatted(), likely.formatted())
    }

    /// "Runs: 84 of about 300 · Used $4.10 of $25 · about 90 min left".
    static func progress(_ progress: ModelTuningScreen.Progress, isRunning: Bool) -> String {
        KitRules.facts([
            runs(progress.runs, of: progress.runs + progress.likelyRuns),
            sidecarText(
                "tuning_used", amount(progress.used, isCharged: progress.isCharged),
                amount(progress.limit, isCharged: progress.isCharged)
            ),
            isRunning && 0 < progress.likelySeconds
                ? sidecarText("program_status_time_left", BotWorkWords.duration(seconds: progress.likelySeconds)) : nil,
        ]) ?? ""
    }

    private static func amount(_ amount: Int64, isCharged: Bool) -> String {
        isCharged ? KitMoney.text(nanoUsd: amount, form: .balance) : amount.formatted()
    }

    /// Why a tuning stands still, and when it goes on where that is known.
    static func pause(_ id: String, until: Date?, on device: TuningDevice?) -> String {
        switch id {
        case SdkSidecarTuningPauseStopped: return sidecarText("tuning_pause_stopped")
        case SdkSidecarTuningPauseAway: return sidecarText("tuning_pause_away")
        case SdkSidecarTuningPauseRestarted: return sidecarText("tuning_pause_restarted")
        case SdkSidecarTuningPauseLimit: return sidecarText("tuning_pause_limit")
        case SdkSidecarTuningPausePlanLimit:
            return until.map { sidecarText("tuning_pause_plan_until", BotProgramWords.time($0)) }
                ?? sidecarText("tuning_pause_plan")
        case SdkSidecarTuningPauseBalance: return sidecarText("tuning_pause_balance")
        case SdkSidecarTuningPauseKeyLimit: return sidecarText("tuning_pause_key_limit")
        case SdkSidecarTuningPauseLost: return sidecarText("tuning_pause_lost")
        case SdkSidecarTuningPauseTurn: return sidecarText("tuning_pause_turn")
        case SdkSidecarTuningPauseRefused: return sidecarText("tuning_pause_refused")
        case SdkSidecarTuningPauseOutage: return sidecarText("tuning_pause_outage")
        case SdkSidecarTuningPauseComputer:
            return device.map { sidecarText("tuning_pause_device", sidecarName(name($0))) }
                ?? sidecarText("tuning_pause_computer")
        default: return sidecarText("burner_paused")
        }
    }

    /// Why a model can't be tuned.
    static func whyNot(_ whyNot: ModelTuningScreen.WhyNot) -> String {
        switch whyNot.id {
        case SdkSidecarTuningWhyNotProgram: return sidecarText("tuning_why_program")
        case SdkSidecarTuningWhyNotTools: return sidecarText("tuning_why_tools")
        case SdkSidecarTuningWhyNotPrice:
            return whyNot.pays == SdkSidecarTuningPaysKey
                ? sidecarText("tuning_why_price_key") : sidecarText("tuning_why_price")
        case SdkSidecarTuningWhyNotGone: return sidecarText("picker_group_gone")
        default: return whyNot.text.isEmpty ? sidecarText("sidecar_state_unavailable") : whyNot.text
        }
    }

    /// Why the person's settings don't count now.
    static func stale(_ id: String, name: String) -> String {
        switch id {
        case SdkSidecarTuningStaleDevice: return sidecarText("tuning_stale_device", sidecarName(name))
        case SdkSidecarTuningStaleOther: return sidecarText("tuning_stale_other")
        default: return sidecarText("tuning_stale")
        }
    }

    /// What pays for a tuning, said before it starts and on the model's page.
    static func pays(_ screen: ModelTuningScreen) -> String? {
        switch screen.pays {
        case SdkSidecarTuningPaysPlan: return sidecarText("tuning_pays_plan", sidecarName(screen.planName))
        case SdkSidecarTuningPaysKey: return sidecarText("tuning_pays_key")
        case SdkSidecarTuningPaysBalance: return sidecarText("tuning_pays_balance")
        case SdkSidecarTuningPaysComputer:
            return screen.device.map { sidecarText("tuning_pays_device", sidecarName(name($0))) }
                ?? sidecarText("tuning_pays_computer")
        default: return nil
        }
    }

    /// What a setting does. One that this app doesn't know keeps its id, so
    /// that a new one is never hidden.
    static func setting(_ name: String) -> String {
        switch name {
        case "effort": return sidecarText("models_effort")
        case "parse_gates": return sidecarText("tuning_set_parse_gates")
        case "fresh_retries": return sidecarText("tuning_set_fresh_retries")
        case "guards": return sidecarText("tuning_set_guards")
        case "batch_reminders": return sidecarText("tuning_set_batch_reminders")
        case "teacher_pack": return sidecarText("tuning_set_teacher_pack")
        case "tuned_prompt": return sidecarText("tuning_set_tuned_prompt")
        default: return name
        }
    }

    /// Why the last act wasn't done.
    static func failed(_ failed: ModelTuningScreen.Failed, isCharged: Bool, in screen: ModelTuningScreen) -> String {
        switch failed.reasonId {
        case SdkSidecarTuningOffline: return sidecarText("bot_thr_offline")
        case SdkSidecarTuningChanged: return sidecarText("tuning_failed_changed")
        case SdkSidecarTuningLimitInvalid: return limit(isCharged: isCharged)
        case SdkSidecarTuningBusy where !screen.busyName.isEmpty: return busy(screen.busyName)
        case SdkSidecarTuningUnreachable:
            if let device = screen.device {
                return sidecarText("tuning_failed_unreachable", sidecarName(name(device)))
            }
        default: break
        }
        return KitRules.facts([sidecarText("tuning_failed"), failed.detail.isEmpty ? nil : failed.detail]) ?? ""
    }

    /// Another model is tuned on that computer now.
    static func busy(_ model: String) -> String { sidecarText("tuning_busy", sidecarName(model)) }

    /// What a limit has to be: money has a point in every language, as the
    /// sdk reads it.
    static func limit(isCharged: Bool) -> String {
        isCharged ? sidecarText("tuning_failed_limit_money") : sidecarText("tuning_failed_limit_runs")
    }

    /// A day that comes as 2026-12-24, as the person's calendar writes it.
    static func day(_ day: String) -> String { BotDayTime.words(day: day) ?? day }

    /// "-25%", "+13%": a change always has its sign.
    static func change(percent: Int, locale: Locale = .current) -> String {
        (Double(percent) / 100).formatted(
            .percent.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)).locale(locale)
        )
    }

    static func about(likely: String, most: String) -> String { sidecarText("tuning_about_most", likely, most) }

    /// "About $3.30, at most $9".
    static func cost(likelyNanoUsd: Int64, mostNanoUsd: Int64) -> String {
        about(
            likely: KitMoney.text(nanoUsd: likelyNanoUsd, form: .balance),
            most: KitMoney.text(nanoUsd: mostNanoUsd, form: .balance)
        )
    }
}
