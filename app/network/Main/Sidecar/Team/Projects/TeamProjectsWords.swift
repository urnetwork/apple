//
//  TeamProjectsWords.swift
//  URnetwork
//

import Foundation
import URnetworkSdk

enum TeamProjectsWords {
    /// What somebody may do in a repository; nil for a way that this build has
    /// no words for.
    static func access(_ accessId: String) -> String? {
        switch accessId {
        case SdkSidecarAccessReader: return sidecarText("team_rule_way_read")
        case SdkSidecarAccessWriter: return sidecarText("team_rule_way_write")
        case SdkSidecarAccessDeposit: return sidecarText("repo_access_add_only")
        default: return nil
        }
    }

    /// A time that access can be asked for or given; nil for hours that this
    /// build has no words for.
    static func hours(_ hours: Int64) -> String? {
        switch hours {
        case 1: return sidecarText("filelink_hour")
        case 24: return sidecarText("filelink_day")
        case 168: return sidecarText("filelink_week")
        case 720: return sidecarText("filelink_month")
        default: return nil
        }
    }

    static func date(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    static func until(_ until: Date?, open: String?) -> String? {
        until.map { sidecarText("bot_thr_until", date($0)) } ?? open
    }

    /// Nil where the device has no name.
    static func answeredOn(_ deviceName: String) -> String? {
        deviceName.isEmpty ? nil : sidecarText("repo_access_answered_on", sidecarName(deviceName))
    }

    // MARK: a row

    /// One line of what the owner wrote, however they wrote it; whose it is;
    /// and what it is to the person.
    static func row(_ project: TeamProjectsScreen.Project) -> String? {
        let lines = [
            about(project.about),
            project.personName.isEmpty ? nil : sidecarAddress(project.personName),
            state(project),
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func about(_ words: String) -> String? {
        let line = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !line.isEmpty else { return nil }
        let most = 80
        return sidecarName(line.count <= most ? line : line.prefix(most - 1) + "…")
    }

    /// Nil for one that they have nothing of and may ask for.
    static func state(_ project: TeamProjectsScreen.Project) -> String? {
        switch project.stateId {
        case SdkSidecarTeamProjectNone:
            return project.isClosed ? sidecarText("repo_access_closed") : nil
        case SdkSidecarTeamProjectWaiting:
            return [
                project.answerUntil.map { sidecarText("repo_access_waiting", date($0)) },
                answeredOn(project.answeredOnName),
            ].compactMap { $0 }.joined(separator: " ")
        case SdkSidecarTeamProjectApproved: return sidecarText("repo_access_approved")
        case SdkSidecarTeamProjectAllowed:
            return KitRules.facts([access(project.accessId), until(project.until, open: nil)])
        case SdkSidecarTeamProjectDenied: return sidecarText("repo_access_denied")
        case SdkSidecarTeamProjectExpired: return sidecarText("repo_access_expired")
        case SdkSidecarTeamProjectEnded: return sidecarText("repo_access_ended")
        case SdkSidecarTeamProjectOwn: return sidecarText("bot_file_yours")
        default: return nil
        }
    }

    // MARK: the sheet that asks

    static func title(_ ask: TeamProjectsScreen.Ask) -> String {
        ask.project.map { sidecarText("repo_access_ask_title", sidecarName($0.name)) } ?? sidecarText("repo_access_ask")
    }

    /// What a yes would take the place of. It is never left out.
    static func replaces(_ ask: TeamProjectsScreen.Ask) -> String? {
        guard ask.replaces else { return nil }
        return ask.replacesUntil.map { sidecarText("repo_access_replaces_yours", date($0)) }
            ?? sidecarText("repo_access_replaces_yours_open")
    }

    // MARK: who has access

    /// The address, else the device that it is for.
    static func who(_ personName: String, _ deviceName: String) -> String {
        personName.isEmpty && !deviceName.isEmpty ? sidecarName(deviceName) : TeamWords.person(personName)
    }

    static func facts(_ access: TeamProjectsScreen.Access) -> String? {
        KitRules.facts([
            self.access(access.accessId),
            until(access.until, open: sidecarText("approvals_lasting_no_end")),
            access.isOneDevice && !access.deviceName.isEmpty
                ? sidecarText("repo_access_one_device", sidecarName(access.deviceName)) : nil,
        ])
    }

    static func endTitle(_ end: TeamProjectsScreen.End, of name: String) -> String {
        sidecarText("repo_access_end_title", who(end.access.personName, end.access.deviceName), sidecarName(name))
    }

    // MARK: what came of it

    /// Why an act did nothing, or that nobody knows yet whether it did.
    static func error(_ errorId: String, answeredOnName: String) -> String {
        switch errorId {
        case SdkSidecarTeamProjectErrorLimit: return sidecarText("repo_access_error_limit")
        case SdkSidecarTeamProjectErrorClosed: return sidecarText("repo_access_error_closed")
        case SdkSidecarTeamProjectErrorGone: return sidecarText("repo_access_error_gone")
        case SdkSidecarTeamProjectErrorElsewhere:
            return answeredOnName.isEmpty
                ? sidecarText("repo_access_error_gone")
                : sidecarText("repo_access_error_elsewhere", sidecarName(answeredOnName))
        case SdkSidecarTeamProjectErrorOff: return sidecarText("repo_access_error_off")
        case SdkSidecarTeamProjectErrorUnsure: return sidecarText("repo_access_error_unsure")
        case SdkSidecarTeamProjectErrorNotConfirmed: return sidecarText("repo_access_error_not_confirmed")
        case SdkSidecarTeamProjectErrorOffline: return sidecarText("bot_thr_offline")
        default: return sidecarOlderUr(errorId) ?? sidecarText("filelink_error_failed")
        }
    }

    /// Nil for an act that this build doesn't know.
    static func notice(_ notice: TeamProjectsScreen.Notice) -> String? {
        guard notice.isDone else { return error(notice.errorId, answeredOnName: notice.answeredOnName) }
        switch notice.actId {
        case SdkSidecarTeamProjectActAsk:
            return [sidecarText("repo_access_asked"), answeredOn(notice.answeredOnName)]
                .compactMap { $0 }.joined(separator: " ")
        case SdkSidecarTeamProjectActTakeBack: return sidecarText("repo_access_taken_back")
        case SdkSidecarTeamProjectActShow: return sidecarText("storage_repository_shown")
        case SdkSidecarTeamProjectActHide: return sidecarText("repo_access_hidden")
        case SdkSidecarTeamProjectActEnd: return sidecarText("repo_access_end_done", TeamWords.person(notice.personName))
        default: return nil
        }
    }
}
