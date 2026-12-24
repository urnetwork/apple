//
//  AgentSettingsWords.swift
//  URnetwork
//
//  The words of the agents' settings (DESIGN-UI T72).
//

import Foundation
import URnetworkSdk

enum AgentSettingsWords {
    /// the deadlines to choose from, in minutes
    static let defaultChoices: [Int64] = [15, 30, 60, 120, 240, 480]
    static let longestChoices: [Int64] = [60, 120, 240, 480, 1440]

    /// `choices` with the one in force among them.
    static func choices(_ choices: [Int64], with chosen: Int64) -> [Int64] {
        Set(choices + [chosen]).sorted()
    }

    /// "15 min", "1 hr, 30 min".
    static func minutes(_ minutes: Int64) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    /// The day's name, 0 for Sunday.
    static func day(_ day: Int, calendar: Calendar = .current) -> String {
        let names = calendar.standaloneWeekdaySymbols
        return names.indices.contains(day) ? names[day] : ""
    }

    static func time(_ digest: AgentSettingsScreen.Digest) -> String {
        date(digest).formatted(date: .omitted, time: .shortened)
    }

    /// Today at the digest's time, for the system's picker.
    static func date(_ digest: AgentSettingsScreen.Digest, now: Date = Date(), calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: digest.hour, minute: digest.minute, second: 0, of: now) ?? now
    }

    static func folder(_ folder: AgentSettingsScreen.Folder) -> String? {
        let state: String
        switch folder.stateId {
        case SdkSidecarAgentFolderReady:
            state = sidecarText(
                "agent_prefs_index_totals", folder.fileCount.formatted(), folder.repositoryCount.formatted()
            )
        case SdkSidecarAgentFolderIndexing: state = sidecarText("agent_prefs_indexing")
        default: state = sidecarText("agent_prefs_index_unavailable")
        }
        return KitRules.facts([state, warning(folder.warningId)])
    }

    private static func warning(_ warningId: String) -> String? {
        switch warningId {
        case SdkSidecarAgentFolderPeriodic: return sidecarText("agent_prefs_index_periodic")
        case SdkSidecarAgentFolderCache: return sidecarText("agent_prefs_index_cache")
        default: return nil
        }
    }

    /// Where a repository's work goes, and how.
    static func approval(_ approval: AgentSettingsScreen.Approval) -> String {
        KitRules.facts([
            "→ " + sidecarAddress(approval.target),
            approval.isMerge ? sidecarText("agent_prefs_merge") : sidecarText("agent_prefs_pull"),
            approval.destination.isEmpty ? nil : sidecarAddress(approval.destination),
        ]) ?? ""
    }

    static func error(_ errorId: String) -> String {
        switch errorId {
        case SdkSidecarAgentErrorChanged: return sidecarText("agent_prefs_moved")
        case SdkSidecarAgentErrorOffline: return sidecarText("compute_pay_offline")
        case SdkSidecarAgentErrorFolder: return sidecarText("agent_prefs_no_folders")
        default: return sidecarText("models_change_failed")
        }
    }

    /// What is asked before a change, nil for one this version doesn't know.
    static func question(_ review: AgentSettingsScreen.Review) -> (title: String, message: String, button: String)? {
        switch review.kindId {
        case SdkSidecarAgentReviewHedge:
            return (sidecarText("agent_prefs_hedge"), sidecarText("agent_prefs_hedge_help"), String(localized: "On"))
        case SdkSidecarAgentReviewRevoke:
            guard let asked = review.approval else { return nil }
            return (
                sidecarText("agent_prefs_standing"),
                [asked.repository, approval(asked)].joined(separator: "\n"),
                sidecarText("agent_prefs_revoke")
            )
        case SdkSidecarAgentReviewRemove:
            return (String(localized: "Remove"), sidecarAddress(review.path), String(localized: "Remove"))
        default:
            return nil
        }
    }
}
