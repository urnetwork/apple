//
//  TeamSessionsWords.swift
//  URnetwork
//
//  A person reads "session" and never "agent", which the keys and the sdk's names
//  say.
//

import Foundation
import URnetworkSdk

enum TeamSessionsWords {
    typealias Session = TeamSessionsScreen.Session

    /// What somebody may do with a session; nil for a way that this build has no
    /// words for.
    static func level(_ levelId: String) -> String? {
        switch levelId {
        case SdkSidecarAgentLevelLook: return sidecarText("agent_access_look")
        case SdkSidecarAgentLevelPrompt: return sidecarText("agent_access_prompt")
        default: return nil
        }
    }

    static func work(_ workId: String) -> String? {
        switch workId {
        case SdkSidecarAgentWorkWorks: return sidecarText("agent_access_works")
        case SdkSidecarAgentWorkWaits: return sidecarText("agent_access_waits")
        case SdkSidecarAgentWorkAway: return sidecarText("agent_access_away")
        default: return nil
        }
    }

    /// The level, until when and up to what: never what is left of it, which
    /// only its person sees.
    static func given(_ session: Session) -> String? {
        KitRules.facts([
            level(session.levelId),
            TeamProjectsWords.until(session.until, open: nil),
            session.levelId == SdkSidecarAgentLevelPrompt && !session.limitText.isEmpty
                ? sidecarText("agent_access_up_to", session.limitText) : nil,
        ])
    }

    /// "Claude Code on Ben's laptop", or the one of them that is known.
    static func place(harnessName: String, deviceName: String) -> String? {
        if harnessName.isEmpty {
            return deviceName.isEmpty ? nil : sidecarName(deviceName)
        }
        return deviceName.isEmpty
            ? sidecarName(harnessName)
            : sidecarText("agent_access_on_device", sidecarName(harnessName), sidecarName(deviceName))
    }

    /// The program of a session in a sentence, where its name may not be known.
    static func harness(_ name: String) -> String {
        name.isEmpty ? sidecarText("agent_access_other_harness") : sidecarName(name)
    }

    /// In a sentence, where whoever it is may have no name.
    static func person(_ name: String) -> String {
        name.isEmpty ? sidecarText("agent_access_teammate") : sidecarAddress(name)
    }

    static func who(_ personName: String, _ deviceName: String) -> String {
        personName.isEmpty && !deviceName.isEmpty ? sidecarName(deviceName) : person(personName)
    }

    // MARK: a row

    /// Whose it is and where stand over the rows.
    static func row(_ session: Session) -> String? {
        let lines = [work(session.workId), state(session)].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Nil for one that they have nothing of and may ask for.
    static func state(_ session: Session) -> String? {
        switch session.stateId {
        case SdkSidecarTeamAgentNone: return session.isClosed ? sidecarText("repo_access_closed") : nil
        case SdkSidecarTeamAgentWaiting:
            // what they have stands until the answer to more
            let lines = [
                session.canOpen ? given(session) : nil,
                session.answerUntil.map { sidecarText("repo_access_waiting", TeamProjectsWords.date($0)) },
            ].compactMap { $0 }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        case SdkSidecarTeamAgentApproved: return sidecarText("repo_access_approved")
        case SdkSidecarTeamAgentAllowed: return given(session)
        case SdkSidecarTeamAgentDenied: return sidecarText("repo_access_denied")
        case SdkSidecarTeamAgentExpired: return sidecarText("repo_access_expired")
        case SdkSidecarTeamAgentEnded: return sidecarText("repo_access_ended")
        case SdkSidecarTeamAgentOwn: return sidecarText("bot_file_yours")
        default: return nil
        }
    }

    // MARK: the sheet that asks

    static func title(_ ask: TeamSessionsScreen.Ask) -> String {
        let person = ask.session?.personName ?? ""
        return person.isEmpty
            ? sidecarText("agent_access_ask_title_unnamed")
            : sidecarText("agent_access_ask_title", sidecarAddress(person))
    }

    /// Who answers; nil where nobody's address is known.
    static func answeredBy(_ personName: String) -> String? {
        personName.isEmpty ? nil : sidecarText("agent_access_answered_by", sidecarAddress(personName))
    }

    /// What a yes would take the place of. It is never left out.
    static func replaces(_ ask: TeamSessionsScreen.Ask) -> String? {
        guard ask.replaces else { return nil }
        return sidecarText("agent_access_replaces_yours", ask.replacesUntil.map(TeamProjectsWords.date) ?? "")
    }

    /// What it can't do for whoever asks: a part of the promise, whole and never
    /// folded away.
    static func cannot(_ personName: String) -> String {
        sidecarText("agent_access_cant", person(personName))
    }

    static func limit(_ usd: Int64) -> String {
        usd.formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }

    // MARK: using it

    /// Nil for one whose page says so by itself, such as one that is read.
    static func use(_ stateId: String) -> String? {
        switch stateId {
        case SdkSidecarAgentUseWorks: return sidecarText("agent_access_works")
        case SdkSidecarAgentUseWaits: return sidecarText("agent_access_waits")
        case SdkSidecarAgentUseAway: return sidecarText("agent_access_away_line")
        case SdkSidecarAgentUseEnded: return sidecarText("agent_access_ended_line")
        default: return nil
        }
    }

    /// Why it did nothing more; nil for nothing. One that this build doesn't
    /// know is said all the same.
    static func held(_ heldId: String) -> String? {
        switch heldId {
        case "": return nil
        case SdkSidecarAgentHeldLimit: return sidecarText("agent_access_held_limit")
        case SdkSidecarAgentHeldEnded: return sidecarText("agent_access_held_ended")
        case SdkSidecarAgentHeldModel: return sidecarText("agent_access_held_model")
        case SdkSidecarAgentHeldTool: return sidecarText("agent_access_held_tool")
        default: return sidecarText("agent_access_held")
        }
    }

    /// What stands in the place of an answer; nil for one that is there, or
    /// that is still being worked on, which the page says.
    static func answer(_ answer: TeamSessionsScreen.Answer, personName: String) -> String? {
        switch answer.stateId {
        case SdkSidecarAgentAnswerWaiting:
            return sidecarText("agent_access_answer_waiting", person(personName))
        case SdkSidecarAgentAnswerNotSent:
            return sidecarText("agent_access_answer_not_sent", person(personName))
        case SdkSidecarAgentAnswerNone: return sidecarText("agent_access_answer_none")
        default: return nil
        }
    }

    // MARK: a session in another maker's harness

    /// What a teammate's tasks are worked on in; nil for a session of our own
    /// harness, which is worked on itself.
    static func copy(_ session: TeamSessionsScreen.Session) -> String? {
        guard session.isCopied else { return nil }
        return sidecarText("agent_access_copy_theirs", person(session.personName), harness(session.harnessName))
    }

    /// The same on the page of the person's own, where turning the switch on
    /// makes the copy, and which files that gets.
    static func copy(_ page: TeamSessionsScreen.Page) -> String? {
        guard page.isCopied else { return nil }
        let yours = sidecarText("agent_access_copy_yours", harness(page.harnessName))
        if !page.folder.isEmpty {
            return [yours, sidecarText("agent_access_copy_folder", sidecarAddress(page.folder))].joined(separator: "\n")
        }
        // no folder is known on another device either, nor once the session is
        // over and its copy goes on, and there files were copied
        guard page.canShow, !page.isShown else { return yours }
        return [yours, sidecarText("agent_access_copy_no_folder")].joined(separator: "\n")
    }

    /// What the copy got, once there is one.
    static func copied(_ page: TeamSessionsScreen.Page) -> String? {
        guard page.isCopied, page.isShown else { return nil }
        return [
            sidecarText("agent_access_copy_files", Int(page.copiedFileCount)),
            page.leftOutFileCount == 0 ? nil : sidecarText("agent_access_copy_left_out", Int(page.leftOutFileCount)),
        ].compactMap { $0 }.joined(separator: "\n")
    }

    // MARK: the person's own

    static func facts(_ access: TeamSessionsScreen.Access) -> String? {
        let facts = KitRules.facts([
            level(access.levelId),
            TeamProjectsWords.until(access.until, open: nil),
            access.levelId == SdkSidecarAgentLevelPrompt && !access.limitText.isEmpty
                ? sidecarText("agent_access_spent_of", access.spentText, access.limitText) : nil,
        ])
        let lines = [facts, access.isWorking ? sidecarText("agent_access_works_for_them") : nil].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func question(_ end: TeamSessionsScreen.End) -> (title: String, message: String, confirm: String) {
        end.isOwnAccess
            ? (
                sidecarText("agent_access_give_up_title"), sidecarText("agent_access_give_up_line"),
                sidecarText("agent_access_give_up")
            )
            : (
                sidecarText("agent_access_end_title", who(end.personName, end.deviceName)),
                sidecarText("agent_access_end_line"), sidecarText("repo_access_end")
            )
    }

    /// Where it is decided who uses it and what goes out, nil for this device. The
    /// other one may have no name.
    static func answeredOn(_ page: TeamSessionsScreen.Page) -> String? {
        guard !page.canManage else { return nil }
        return page.answeredOnName.isEmpty
            ? sidecarText("bot_run_request_elsewhere")
            : sidecarText("repo_access_error_elsewhere", sidecarName(page.answeredOnName))
    }

    /// Why the Team can't be shown it; nil for nothing to say.
    static func unshown(_ page: TeamSessionsScreen.Page) -> String? {
        switch page.showReasonId {
        case SdkSidecarAgentShowClosed: return sidecarText("agent_access_rules_closed")
        default: return nil
        }
    }

    /// That one waits to go out.
    static func ready(_ outgoing: TeamSessionsScreen.Outgoing) -> String {
        sidecarText("agent_access_answer_ready", sidecarName(outgoing.sessionName), person(outgoing.personName))
    }

    /// Why an answer can't go out; nil for one that can.
    static func blocked(_ outgoing: TeamSessionsScreen.Outgoing) -> String? {
        switch outgoing.blockedId {
        case SdkSidecarAgentBlockedLong: return sidecarText("agent_access_answer_long")
        case SdkSidecarAgentBlockedEnded: return sidecarText("agent_access_answer_ended")
        default: return nil
        }
    }

    // MARK: what came of it

    static func error(_ errorId: String, answeredOnName: String) -> String {
        switch errorId {
        case SdkSidecarTeamAgentErrorRules: return sidecarText("agent_access_rules_closed")
        case SdkSidecarTeamAgentErrorBusy: return sidecarText("agent_access_error_busy")
        case SdkSidecarTeamAgentErrorLevel: return sidecarText("agent_access_error_level")
        // the words of a repository speak of one
        case SdkSidecarTeamProjectErrorClosed: return sidecarText("repo_access_error_gone")
        default: return TeamProjectsWords.error(errorId, answeredOnName: answeredOnName)
        }
    }

    /// Nil for a task and a stop, which the page itself shows, and for an act
    /// that this build doesn't know.
    static func notice(_ notice: TeamSessionsScreen.Notice) -> String? {
        guard notice.isDone else { return error(notice.errorId, answeredOnName: notice.answeredOnName) }
        let person = person(notice.personName)
        switch notice.actId {
        case SdkSidecarTeamAgentActAsk: return sidecarText("repo_access_asked")
        case SdkSidecarTeamAgentActTakeBack: return sidecarText("repo_access_taken_back")
        case SdkSidecarTeamAgentActShow: return sidecarText("agent_access_shown")
        case SdkSidecarTeamAgentActHide: return sidecarText("agent_access_hidden")
        case SdkSidecarTeamAgentActEnd: return sidecarText("agent_access_end_done", person)
        case SdkSidecarTeamAgentActGiveUp: return sidecarText("agent_access_given_up")
        case SdkSidecarTeamAgentActAnswerSend: return sidecarText("agent_access_answer_sent_done", person)
        case SdkSidecarTeamAgentActAnswerKeep: return sidecarText("agent_access_answer_kept")
        default: return nil
        }
    }
}
