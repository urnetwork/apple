//
//  SkillsWords.swift
//  URnetwork
//
//  What the ids of the skill library say, in Settings › Skills, on an agent's
//  card and in the search of Featured skills. A skill's name, description,
//  repository and licence are its author's, and a reason can be the core's:
//  each is text, never a link.
//

import Foundation
import URnetworkSdk

enum SkillsWords {

    // MARK: the library

    /// What its switch lets new sessions do, with how many guides there are once
    /// that is known.
    static func line(_ library: SkillsScreen.Library) -> String {
        0 < library.skillCount
            ? sidecarText("skill_library_line", library.skillCount) : sidecarText("skill_library_line_unknown")
    }

    /// Where it is, nil before that is known and for a state that this version
    /// doesn't know.
    static func place(_ library: SkillsScreen.Library) -> String? {
        switch library.stateId {
        case SdkSidecarSkillLibraryHere: return sidecarText("storage_on_this_device")
        case SdkSidecarSkillLibraryComing:
            return library.hasFailed
                ? sidecarText("skill_library_failed_download") : sidecarText("skill_library_coming")
        case SdkSidecarSkillLibraryWaiting: return sidecarText("skill_library_waiting")
        case SdkSidecarSkillLibraryDeleted: return sidecarText("skill_library_not_here")
        default: return nil
        }
    }

    /// When the one that is here was made and its size, or why the download of
    /// one failed.
    static func about(_ library: SkillsScreen.Library) -> String? {
        guard library.stateId == SdkSidecarSkillLibraryHere else {
            return library.hasFailed ? library.problemText : nil
        }
        return KitRules.facts([
            library.madeAt.map { sidecarText("team_key_made", day($0)) },
            library.byteCount <= 0 ? nil : sidecarSize(library.byteCount),
        ])
    }

    // MARK: one that a search found

    /// What its author says of it, then where they publish it and its licence.
    static func about(_ skill: BotSkillsScreen.LibrarySkill) -> String? {
        let lines = [
            skill.about,
            KitRules.facts([skill.repository.isEmpty ? nil : sidecarAddress(skill.repository), skill.licence]),
            problem(skill.errorId, skill.errorText),
        ].compactMap { $0 }.filter { !$0.isEmpty }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    // MARK: the missing commands

    static func title(_ report: SkillsScreen.Report) -> String {
        report.sentAt.map { sidecarText("missing_commands_sent", day($0)) } ?? sidecarText("missing_commands_waiting")
    }

    /// Name by name, each with how often it was missing.
    static func commands(_ report: SkillsScreen.Report) -> String? {
        let lines = report.commands.map { KitRules.facts([sidecarAddress($0.name), $0.count.formatted()]) } + [
            report.otherCount <= 0
                ? nil : KitRules.facts([sidecarText("missing_commands_other"), report.otherCount.formatted()]),
        ]
        let shown = lines.compactMap { $0 }
        return shown.isEmpty ? nil : shown.joined(separator: "\n")
    }

    private static func day(_ at: Date) -> String {
        at.formatted(date: .abbreviated, time: .omitted)
    }

    // MARK: what went wrong

    /// Why the last thing that was asked for wasn't done, nil for nothing.
    static func problem(_ problem: SkillsScreen.Problem?) -> String? {
        problem.flatMap { self.problem($0.errorId, $0.text, actId: $0.actId) }
    }

    /// The core's own words stand under the sentence that says no more than
    /// that it failed.
    static func problem(_ errorId: String, _ text: String, actId: String = "") -> String? {
        switch errorId {
        case "": return nil
        case SdkSidecarSkillLibraryErrorNotAllowed: return sidecarText("skill_library_error_agent")
        case SdkSidecarSkillLibraryErrorGone: return sidecarText("bot_agent_gone")
        case SdkSidecarStaleOffline: return sidecarText("compute_pay_offline")
        case SdkSidecarViewNotBuilt: return sidecarText("sidecar_state_unavailable")
        default:
            return StorageWords.notReady(errorId, deviceName: "") ?? sidecarOlderUr(errorId)
                ?? [failed(actId), text].filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }

    private static func failed(_ actId: String) -> String {
        switch actId {
        case SdkSidecarSkillLibraryActUpdate: return sidecarText("models_pull_failed")
        case SdkSidecarSkillLibraryActRemoveSkill: return sidecarText("skills_own_remove_failed")
        default: return sidecarText("storage_act_refused")
        }
    }
}
