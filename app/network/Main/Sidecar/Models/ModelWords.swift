//
//  ModelWords.swift
//  URnetwork
//
//  What the models' pages say (DESIGN-UI T4, T47 to T49): one word for each
//  value of the sdk's controllers, and the lines made of them. A name, a
//  price and a reason that the catalog wrote are shown as it wrote them.
//

import Foundation
import URnetworkSdk

enum ModelWords {
    /// The types of task, in the order they show.
    static let tasks = [
        SdkSidecarModelTaskChat, SdkSidecarModelTaskQuickFix, SdkSidecarModelTaskHardBug, SdkSidecarModelTaskBuild,
        SdkSidecarModelTaskFiles, SdkSidecarModelTaskOps, SdkSidecarModelTaskResearch,
    ]

    static func task(_ taskId: String) -> String {
        switch taskId {
        case SdkSidecarModelTaskQuickFix: return sidecarText("picker_quick_fix")
        case SdkSidecarModelTaskHardBug: return sidecarText("picker_hard_bug")
        case SdkSidecarModelTaskBuild: return sidecarText("picker_build")
        case SdkSidecarModelTaskFiles: return sidecarText("picker_files")
        case SdkSidecarModelTaskOps: return sidecarText("picker_ops")
        case SdkSidecarModelTaskResearch: return sidecarText("picker_research")
        default: return sidecarText("picker_chat")
        }
    }

    /// What a type of task covers.
    static func example(_ taskId: String) -> String {
        switch taskId {
        case SdkSidecarModelTaskQuickFix: return sidecarText("picker_quick_fix_example")
        case SdkSidecarModelTaskHardBug: return sidecarText("picker_hard_bug_example")
        case SdkSidecarModelTaskBuild: return sidecarText("picker_build_example")
        case SdkSidecarModelTaskFiles: return sidecarText("picker_files_example")
        case SdkSidecarModelTaskOps: return sidecarText("picker_ops_example")
        case SdkSidecarModelTaskResearch: return sidecarText("picker_research_example")
        default: return sidecarText("picker_chat_example")
        }
    }

    static func group(_ groupId: String) -> String {
        switch groupId {
        case SdkSidecarModelGroupEnterprise: return sidecarText("model_tier_enterprise")
        case SdkSidecarModelGroupLight: return sidecarText("model_tier_light")
        case SdkSidecarModelGroupNotPrivate: return sidecarText("model_tier_not_private")
        // the groups of a daemon that is older than the tiers
        case SdkSidecarModelGroupDevice: return sidecarText("picker_group_device")
        case SdkSidecarModelGroupTee: return sidecarText("picker_group_tee")
        case SdkSidecarModelGroupPlans: return sidecarText("picker_group_plans")
        case SdkSidecarModelGroupKeys: return sidecarText("provider_keys_title")
        case SdkSidecarModelGroupProviders: return sidecarText("picker_group_providers")
        case SdkSidecarModelGroupSessions: return sidecarText("models_harnesses")
        default: return sidecarText("picker_group_gone")
        }
    }

    /// Why a row is recommended, nil for one that is not.
    static func why(_ whyId: String) -> String? {
        switch whyId {
        case SdkSidecarModelWhyBest: return sidecarText("picker_why_best")
        case SdkSidecarModelWhyPrivateDevice: return sidecarText("picker_why_device")
        case SdkSidecarModelWhyPrivateTee: return sidecarText("picker_group_tee")
        case SdkSidecarModelWhyPlans: return sidecarText("picker_why_plans")
        default: return nil
        }
    }

    /// Why a change wasn't made.
    static func error(actId: String, errorId: String) -> String {
        switch (errorId, actId) {
        case (SdkSidecarModelErrorChanged, _): return sidecarText("models_changed")
        case (SdkSidecarModelErrorRefused, _): return sidecarText("models_not_allowed")
        case (_, SdkSidecarModelActDownload): return sidecarText("models_pull_failed")
        case (_, SdkSidecarModelActRemove): return sidecarText("models_remove_failed")
        default: return sidecarText("models_change_failed")
        }
    }

    // MARK: a row

    /// "20×", with "projected" while no test measured it, or the words of a
    /// tag that has no number.
    static func tag(_ tag: ModelPickerScreen.Tag) -> String {
        switch tag.stateId {
        case SdkSidecarModelTagProjected:
            return KitRules.facts([tag.text, sidecarText("picker_projected")]) ?? ""
        case SdkSidecarModelTagNone, "":
            return sidecarText("picker_no_tag")
        default:
            return tag.text
        }
    }

    /// What a model costs: "Local · free", its prices for a million tokens, or
    /// the catalog's own words for a plan or a pair.
    static func price(_ row: ModelPickerScreen.Row) -> String {
        if row.isLocal, row.isFree {
            return sidecarText("picker_free")
        }
        if 0 <= row.inputNanoUsd, 0 <= row.outputNanoUsd {
            return sidecarText(
                "models_price",
                KitMoney.text(nanoUsd: row.inputNanoUsd, form: .price),
                KitMoney.text(nanoUsd: row.outputNanoUsd, form: .price)
            )
        }
        return row.price
    }

    /// Under a model's title: each model's full name on a line of its own,
    /// whole, then a line for each of `facts`.
    static func lines(_ fullNames: [String], _ facts: String?...) -> String? {
        let lines = fullNames + facts.compactMap { $0 }.filter { !$0.isEmpty }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// What a row says under its name. Why it is recommended is said where it
    /// is, and why it can't be picked has a line of its own.
    static func supporting(_ row: ModelPickerScreen.Row, saysWhy: Bool) -> String? {
        lines(
            row.fullNames,
            saysWhy ? why(row.whyId) : nil,
            KitRules.facts([
                price(row),
                // the pill says who can read it; a daemon that has none says it
                // in its own words
                row.isLocal || !row.tierId.isEmpty ? nil : row.privacy,
                row.holder,
                row.isAnySeller ? sidecarText("models_any_seller") : nil,
                row.isLabelSigned ? nil : sidecarText("models_unsigned"),
            ]),
            row.reason
        )
    }

    /// The lowest offer among the sellers that a run may start at.
    static func sellers(_ sellers: ModelPickerScreen.Sellers) -> String {
        sidecarText(
            "models_seller_prices",
            KitMoney.text(nanoUsd: sellers.inputNanoUsd, form: .price),
            KitMoney.text(nanoUsd: sellers.outputNanoUsd, form: .price),
            sellers.count
        )
    }

    /// A member's company, label, harness and disclosure line, whole.
    static func member(_ member: ModelPickerScreen.Member) -> String? {
        let strength: String?
        switch member.harnessId {
        case "strong": strength = sidecarText("picker_strong")
        case "weak": strength = sidecarText("picker_weak")
        default: strength = nil
        }
        return KitRules.facts([
            member.providerName,
            member.label,
            member.isLabelSigned ? nil : sidecarText("models_unsigned"),
            strength,
            strength == nil ? nil
                : member.isHarnessMeasured ? day(member.harnessMeasuredOn) : sidecarText("models_default"),
            member.disclosure,
        ])
    }

    /// "$0.04 per finished task · 83% success · 12 min".
    static func figures(_ figures: ModelPickerScreen.Figures) -> String {
        sidecarText(
            "picker_parts",
            KitMoney.text(nanoUsd: figures.nanoUsdPerTask, form: .price),
            figures.success.formatted(.percent.precision(.fractionLength(0))),
            figures.minutesPerTask.formatted(.number.precision(.fractionLength(0...2)))
        )
    }

    /// The day a price or a test is of, as the person's language writes a
    /// date, nil for none. One that isn't a day is shown as it is.
    static func day(_ day: String) -> String? {
        guard !day.isEmpty else { return nil }
        let parts = day.split(separator: "-").compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            return day
        }
        var format = Date.FormatStyle(date: .abbreviated, time: .omitted)
        format.timeZone = .gmt
        return date.formatted(format)
    }

    // MARK: this device's models

    /// A file's size, the memory it needs, and its speed on the device that
    /// the release measured.
    static func file(_ file: ModelPickerScreen.File) -> String? {
        KitRules.facts([
            file.byteCount == 0 ? nil : sidecarSize(file.byteCount),
            file.memoryByteCount == 0 ? nil : sidecarText("picker_memory", sidecarSize(file.memoryByteCount)),
            file.tokensPerSecond == 0 ? nil : sidecarText("models_speed", Int(file.tokensPerSecond), file.rateDevice),
        ])
    }

    /// Why a download ended (CO-49).
    static func fileError(_ errorId: String) -> String {
        switch errorId {
        case "download_corrupt": return sidecarText("models_pull_corrupt")
        case "download_unavailable": return sidecarText("models_pull_unavailable")
        case "download_absent": return sidecarText("models_pull_absent")
        case "download_no_space": return SidecarDeviceWords.modelNoSpace
        case "model_refused": return SidecarDeviceWords.modelRefused
        default: return sidecarText("models_pull_failed")
        }
    }

    /// Why this device runs no model itself. That it couldn't be found out is
    /// no claim about the device.
    static func localNone(_ localNoneId: String) -> String {
        localNoneId == SdkSidecarModelLocalNoneUnread
            ? sidecarText("models_local_none_unread") : sidecarText("models_local_none")
    }

    // MARK: open sessions and searches

    /// An open harness's state, or why it can't take a task.
    static func session(_ session: ModelPickerScreen.Session) -> String {
        switch session.stateId {
        case SdkSidecarModelSessionIdle: return sidecarText("bot_agent_status_idle")
        case SdkSidecarModelSessionBusy: return sidecarText("attached_busy")
        case SdkSidecarModelSessionClosed: return sidecarText("bot_agent_status_offline")
        case SdkSidecarModelSessionTeamTierOff: return sidecarText("model_tiers_model_off_team")
        case SdkSidecarModelSessionTierOff: return sidecarText("model_tiers_model_off")
        // a daemon that is older than the tiers
        case SdkSidecarModelSessionTeamTeeOnly: return sidecarText("models_team_tee_floor")
        case SdkSidecarModelSessionTeeOnly: return sidecarText("models_tee_only_active")
        case SdkSidecarModelSessionTeamNotAllowed:
            return sidecarText("models_team_unsupported_harness", sidecarName(session.harness))
        case SdkSidecarModelSessionNotAllowed: return sidecarText("models_not_allowed")
        default: return sidecarText("sidecar_state_unavailable")
        }
    }

    /// The price of a search, every digit of it, nil for one that can't be
    /// read. `usd` is an exact decimal number.
    static func searchPrice(usd: String) -> String? {
        guard let amount = Decimal(string: usd, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        let nanoUsd = NSDecimalNumber(decimal: amount * 1_000_000_000)
        return KitMoney.text(nanoUsd: nanoUsd.int64Value, form: .exact)
    }
}
