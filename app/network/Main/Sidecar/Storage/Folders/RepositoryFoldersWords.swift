//
//  RepositoryFoldersWords.swift
//  URnetwork
//
//  What the pages of a repository's rules for folders say. Names of people,
//  roles, devices, branches and folders are other people's words: text on lines
//  of their own, never a link and never the app's words.
//

import Foundation
import URnetworkSdk

enum RepositoryFoldersWords {
    typealias Screen = RepositoryFoldersScreen

    // MARK: whom it is about

    static func name(_ who: Screen.Who) -> String {
        switch who.kindId {
        case SdkSidecarFoldersWhoEveryone: return sidecarText("repo_folders_who_everyone")
        case SdkSidecarFoldersWhoPeople: return sidecarText("repo_folders_who_people")
        case SdkSidecarFoldersWhoServers: return sidecarText("repo_folders_who_servers")
        case SdkSidecarFoldersWhoTemporary: return sidecarText("repo_folders_who_temporary")
        case SdkSidecarFoldersWhoRole where !who.roleId.isEmpty: return role(who.roleId) ?? named(who.name)
        default: return named(who.name)
        }
    }

    private static func role(_ roleId: String) -> String? {
        switch roleId {
        case SdkSidecarTeamRoleOwner: return sidecarText("team_people_role_owner")
        case SdkSidecarTeamRoleAdmin: return sidecarText("team_people_role_admin")
        case SdkSidecarTeamRoleAuditor: return sidecarText("team_people_role_auditor")
        default: return nil
        }
    }

    private static func named(_ name: String) -> String {
        name.isEmpty ? sidecarText("repo_folders_who_unnamed") : sidecarName(name)
    }

    /// Beside the name, nil for nothing.
    static func facts(_ who: Screen.Who) -> String? {
        var fact: String?
        switch who.kindId {
        case SdkSidecarFoldersWhoPerson: fact = who.isOwn ? sidecarText("team_people_you") : nil
        case SdkSidecarFoldersWhoRole: fact = sidecarText("repo_folders_who_people_count", who.peopleCount)
        case SdkSidecarFoldersWhoDevice: fact = who.isOwn ? String(localized: "This device") : nil
        case SdkSidecarFoldersWhoTag: fact = sidecarText("repo_folders_who_device_count", who.deviceCount)
        default: break
        }
        return KitRules.facts([
            who.isGone ? sidecarText("repo_folders_who_gone") : nil, fact,
            who.canChangeRules ? sidecarText("repo_folders_who_changes_rules") : nil,
        ])
    }

    // MARK: where somebody may change files

    /// Each folder whole, on a line of its own.
    static func folders(_ folders: [String]) -> String {
        folders.map { sidecarAddress($0) }.joined(separator: "\n")
    }

    static func row(_ rule: Screen.Rule) -> String {
        lines([
            facts(rule.who), rule.isEverywhere ? sidecarText("repo_folders_writes_all") : folders(rule.folders),
        ])
    }

    static func name(_ person: Screen.Person) -> String { named(person.name) }

    static func row(_ person: Screen.Person) -> String {
        lines([
            person.isOwn ? sidecarText("team_people_you") : nil,
            writes(person),
            KitRules.facts([
                why(person.whyId), person.deviceDiffers ? sidecarText("repo_folders_device_differs") : nil,
            ]),
        ])
    }

    private static func writes(_ person: Screen.Person) -> String {
        switch person.writesId {
        case SdkSidecarFoldersWritesAll: return sidecarText("repo_folders_writes_all")
        case SdkSidecarFoldersWritesSome: return folders(person.folders)
        default: return sidecarText("repo_folders_writes_none")
        }
    }

    private static func why(_ whyId: String) -> String? {
        switch whyId {
        case SdkSidecarFoldersWhyRule: return sidecarText("repo_folders_why_rule")
        case SdkSidecarFoldersWhyRole: return sidecarText("repo_folders_why_role")
        case SdkSidecarFoldersWhyOthers: return sidecarText("repo_folders_why_others")
        case SdkSidecarFoldersWhyReads: return sidecarText("repo_folders_why_reads")
        default: return nil
        }
    }

    private static func lines(_ lines: [String?]) -> String {
        lines.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// What this person may do here themselves, on lines of their own.
    static func own(_ own: Screen.Person) -> [String] {
        switch own.writesId {
        case SdkSidecarFoldersWritesAll: return [sidecarText("repo_folders_own_all")]
        case SdkSidecarFoldersWritesSome: return [sidecarText("repo_folders_own_some"), folders(own.folders)]
        default:
            return [
                own.whyId == SdkSidecarFoldersWhyReads
                    ? sidecarText("repo_folders_own_reads") : sidecarText("repo_folders_own_none"),
            ]
        }
    }

    /// nil for one that this app has no words for.
    static func note(_ noteId: String) -> String? { noteWordsIds[noteId].map { sidecarText($0) } }

    private static let noteWordsIds = [
        SdkSidecarFoldersNoteReadsAll: "repo_folders_note_reads_all",
        SdkSidecarFoldersNoteChangesRules: "repo_folders_note_changes_rules",
        SdkSidecarFoldersNoteRoleFollows: "repo_folders_note_role_follows",
        SdkSidecarFoldersNoteServers: "repo_folders_note_servers",
        SdkSidecarFoldersNoteAgents: "repo_folders_note_agents",
        SdkSidecarFoldersNoteOthersAll: "repo_folders_note_others_all",
        SdkSidecarFoldersNoteOthersNone: "repo_folders_note_others_none",
    ]

    /// Why nothing of the rules shows, nil where they do.
    static func closed(_ stateId: String) -> String? {
        switch stateId {
        case SdkSidecarFoldersWaiting: return sidecarText("repo_folders_waiting")
        case SdkSidecarFoldersUpdate: return sidecarText("repo_folders_update")
        default: return nil
        }
    }

    static func roles(_ roleChangeId: String) -> String? {
        switch roleChangeId {
        case SdkSidecarFoldersRolesSoon: return sidecarText("repo_folders_roles_soon")
        case SdkSidecarFoldersRolesAsk: return sidecarText("repo_folders_roles_ask")
        case SdkSidecarFoldersRolesElsewhere: return sidecarText("repo_folders_roles_elsewhere")
        default: return nil
        }
    }

    // MARK: branches and what went against the rules

    static func name(_ branch: Screen.Branch) -> String {
        branch.name.isEmpty ? sidecarText("repo_folders_branch_files") : sidecarName(branch.name)
    }

    static func state(_ branch: Screen.Branch) -> String? {
        switch branch.stateId {
        case SdkSidecarFoldersBranchHeld: return sidecarText("repo_folders_branch_held")
        case SdkSidecarFoldersBranchNext: return sidecarText("repo_folders_branch_next")
        case SdkSidecarFoldersBranchStopped:
            let person = somebody(branch.personName)
            return lines([
                branch.path.isEmpty
                    ? sidecarText("repo_folders_branch_stopped_no_path", person)
                    : sidecarText("repo_folders_branch_stopped", person, sidecarAddress(branch.path)),
                branch.deviceName.isEmpty ? nil : sidecarName(branch.deviceName),
                branch.canReset ? nil : sidecarText("repo_folders_reset_elsewhere"),
            ])
        default: return nil
        }
    }

    private static func somebody(_ name: String) -> String {
        name.isEmpty ? sidecarText("repo_folders_somebody") : sidecarName(name)
    }

    /// The heading, with the count where there are more than the rows.
    static func breaches(_ screen: Screen) -> String {
        let title = sidecarText("repo_folders_breaches")
        return Int64(screen.breaches.count) < screen.breachCount
            ? KitRules.facts([title, screen.breachCount.formatted()]) ?? title : title
    }

    static func title(_ breach: Screen.Breach) -> String {
        let person = somebody(breach.personName)
        let path = sidecarAddress(breach.path)
        switch breach.kindId {
        case SdkSidecarFoldersBreachAdded: return sidecarText("repo_folders_breach_added", person, path)
        case SdkSidecarFoldersBreachRemoved: return sidecarText("repo_folders_breach_removed", person, path)
        default: return sidecarText("repo_folders_breach_changed", person, path)
        }
    }

    static func facts(_ breach: Screen.Breach) -> String? { facts(breach.deviceName, breach.at) }

    static func title(_ change: Screen.Change) -> String {
        sidecarText("repo_folders_change", somebody(change.personName))
    }

    static func facts(_ change: Screen.Change) -> String? {
        KitRules.facts([
            facts(change.deviceName, change.at),
            change.isNow ? sidecarText("repo_folders_change_now") : nil,
            change.isUnreadable ? sidecarText("repo_folders_change_unreadable") : nil,
        ])
    }

    private static func facts(_ deviceName: String, _ at: Date?) -> String? {
        KitRules.facts([deviceName.isEmpty ? nil : sidecarName(deviceName), at.map { StorageCopiesWords.until($0) }])
    }

    // MARK: folders to look into

    static func title(of path: String) -> String {
        path.isEmpty ? sidecarText("repo_folders_folder_top") : sidecarAddress(path)
    }

    static func pathError(_ errorId: String) -> String? {
        switch errorId {
        case SdkSidecarFoldersPathOk: return nil
        case SdkSidecarFoldersPathDeep: return sidecarText("repo_folders_path_deep")
        case SdkSidecarFoldersPathTwice: return sidecarText("repo_folders_path_twice")
        default: return sidecarText("repo_folders_path_name")
        }
    }

    // MARK: the question and what came of it

    static func error(_ errorId: String) -> String {
        sidecarText(errorWordsIds[errorId] ?? "repo_folders_error_failed")
    }

    private static let errorWordsIds = [
        SdkSidecarFoldersErrorMoved: "repo_folders_error_moved",
        SdkSidecarFoldersErrorGone: "repo_folders_error_gone",
        SdkSidecarFoldersErrorElsewhere: "repo_folders_error_elsewhere",
        SdkSidecarFoldersErrorWaiting: "repo_folders_error_waiting",
        SdkSidecarFoldersErrorUpdate: "repo_folders_error_update",
        SdkSidecarFoldersErrorTooMany: "repo_folders_error_too_many",
        SdkSidecarFoldersErrorFull: "repo_folders_error_full",
        SdkSidecarFoldersErrorOff: "repo_folders_error_off",
        SdkSidecarFoldersErrorNotConfirmed: "repo_folders_error_not_confirmed",
        SdkSidecarFoldersErrorOffline: "repo_folders_error_offline",
        SdkSidecarFoldersErrorNotAllowed: "repo_folders_error_not_allowed",
        SdkSidecarFoldersErrorContent: "repo_folders_error_content",
        SdkSidecarFoldersErrorUnsure: "repo_folders_error_unsure",
    ]

    /// What the question says and what its button does, nil for an act that this
    /// app can't ask about: nothing is done then.
    static func asks(_ question: Screen.Question, othersWrite: Bool) -> Asks? {
        switch question.actId {
        case SdkSidecarFoldersActRemove:
            return Asks(
                title: sidecarText("repo_folders_ask_remove", question.who.map { name($0) } ?? named("")),
                message: othersWrite
                    ? sidecarText("repo_folders_ask_remove_others_on") : sidecarText("repo_folders_ask_remove_others_off"),
                yes: sidecarText("repo_folders_take_away")
            )
        case SdkSidecarFoldersActLift:
            return Asks(
                title: sidecarText("repo_folders_ask_lift"), message: sidecarText("repo_folders_ask_lift_text"),
                yes: sidecarText("repo_folders_lift")
            )
        case SdkSidecarFoldersActOthersOn:
            return Asks(
                title: sidecarText("repo_folders_ask_others_on"), message: sidecarText("repo_folders_ask_others_on_text"),
                yes: sidecarText("repo_folders_others_on"), isDanger: false
            )
        case SdkSidecarFoldersActOthersOff:
            return Asks(
                title: sidecarText("repo_folders_ask_others_off"), message: sidecarText("repo_folders_ask_others_off_text"),
                yes: sidecarText("repo_folders_others_off")
            )
        case SdkSidecarFoldersActReset:
            let branch = name(Screen.Branch(id: "", name: question.branchName, stateId: ""))
            return Asks(
                title: sidecarText("repo_folders_ask_reset", branch), message: sidecarText("repo_folders_ask_reset_text"),
                yes: sidecarText("repo_folders_reset")
            )
        default:
            return nil
        }
    }

    struct Asks: Equatable {
        let title: String
        let message: String
        let yes: String
        /// it takes something away
        var isDanger = true
    }

    static func notice(_ notice: Screen.Notice) -> String? {
        guard notice.errorId.isEmpty else { return error(notice.errorId) }
        switch notice.actId {
        case SdkSidecarFoldersActSave:
            return sidecarText("repo_folders_done_save", notice.who.map { name($0) } ?? named(""))
        case SdkSidecarFoldersActRemove:
            return sidecarText("repo_folders_done_remove", notice.who.map { name($0) } ?? named(""))
        case SdkSidecarFoldersActPutBack:
            return lines([
                notice.count == 0
                    ? sidecarText("repo_folders_done_put_back_none")
                    : sidecarText("repo_folders_done_put_back", notice.count),
                notice.leftCount == 0 ? nil : sidecarText("repo_folders_left_put_back", notice.leftCount),
            ])
        case SdkSidecarFoldersActLift: return sidecarText("repo_folders_done_lift")
        case SdkSidecarFoldersActOthersOn: return sidecarText("repo_folders_done_others_on")
        case SdkSidecarFoldersActOthersOff: return sidecarText("repo_folders_done_others_off")
        case SdkSidecarFoldersActRoles: return sidecarText("repo_folders_done_roles")
        case SdkSidecarFoldersActReset: return sidecarText("repo_folders_done_reset")
        default: return nil
        }
    }
}
