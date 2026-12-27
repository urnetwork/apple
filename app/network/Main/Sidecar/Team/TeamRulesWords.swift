//
//  TeamRulesWords.swift
//  URnetwork
//
//  What the page of the Team's access rules says (DESIGN-UI TM7). An answer
//  that can't be given is never said to be a no, and a thing that a newer sdk
//  names is said to be unknown, never guessed.
//

import Foundation
import URnetworkSdk

enum TeamRulesWords {
    static func read(_ screen: TeamRulesScreen) -> KitReadWords {
        TeamRolesWords.read(screen.shown)
    }

    /// The list's place where it has no rule.
    static func none(_ screen: TeamRulesScreen) -> String {
        if screen.isRoleGone {
            return sidecarText("team_role_gone")
        }
        return !screen.query.isEmpty
            ? sidecarText("bot_agents_no_match")
            : sidecarText(screen.role == nil ? "team_rules_empty" : "team_role_no_rules")
    }

    /// Under the rules: what the page doesn't show of the policy, and who saved
    /// it.
    static func notes(ofPolicy screen: TeamRulesScreen) -> [String] {
        [
            TeamRuleEditorWords.kept(screen.keptKeys, in: "team_rules_kept"),
            0 < screen.testCount ? sidecarText("team_rules_tests", screen.testCount.formatted()) : nil,
            screen.savedBy.flatMap { person in
                screen.signedAt.map {
                    sidecarText(
                        "team_rules_saved_by",
                        person.isMe ? sidecarText("team_people_you") : subject(person),
                        $0.formatted(date: .abbreviated, time: .shortened)
                    )
                }
            },
        ].compactMap { $0 }
    }

    /// On a rule's page: what the person's draft does with it.
    static func unsaved(_ rule: TeamRule) -> String {
        switch (rule.markId, rule.wantedId) {
        case (SdkSidecarTeamRulesMarkConflict, SdkSidecarTeamRulesMarkRemoved):
            return sidecarText("team_rule_conflict_removed")
        case (SdkSidecarTeamRulesMarkConflict, _): return sidecarText("team_rule_conflict_changed")
        case (SdkSidecarTeamRulesMarkMoved, _):
            return [sidecarText("team_rule_unsaved"), sidecarText("team_rule_order")].joined(separator: "\n")
        default: return sidecarText("team_rule_unsaved")
        }
    }

    // MARK: whom to choose

    static func title(_ choice: TeamRulesScreen.Choice) -> String {
        switch choice.kindId {
        case SdkSidecarTeamAccessBuiltIn:
            return TeamWords.role(choice.roleId)
        case SdkSidecarTeamAccessDevice:
            return choice.name.isEmpty ? sidecarText("approval_field_device") : sidecarName(choice.name)
        default:
            return sidecarName(choice.name)
        }
    }

    /// What it is, which tells two of one name apart.
    static func facts(_ choice: TeamRulesScreen.Choice) -> String? {
        switch choice.kindId {
        case SdkSidecarTeamAccessGroup: return sidecarText("approval_field_group")
        case SdkSidecarTeamAccessTag: return sidecarText("team_role_tag")
        case SdkSidecarTeamAccessDevice:
            return KitRules.facts([
                choice.email.isEmpty ? nil : sidecarAddress(choice.email),
                choice.address.isEmpty ? nil : sidecarAddress(choice.address),
                choice.name.isEmpty ? TeamWords.shortId(choice.id) : nil,
            ])
        default: return nil
        }
    }

    // MARK: the check

    /// nil for one that isn't a port.
    static func port(_ typed: String) -> Int64? {
        let typed = typed.trimmingCharacters(in: .whitespaces)
        // Int64 reads "+443" too, and a keyboard may write its own digits
        guard !typed.isEmpty, typed.allSatisfy(\.isWholeNumber),
              let port = Int64(typed.compactMap(\.wholeNumberValue).map(String.init).joined()),
              (Int64(SdkSidecarPortMin)...Int64(SdkSidecarPortMax)).contains(port)
        else { return nil }
        return port
    }

    static func answer(_ answer: TeamRulesScreen.Answer) -> String {
        switch answer.id {
        case SdkSidecarTeamAccessAllowed: return sidecarText("team_rules_allowed")
        case SdkSidecarTeamAccessDenied: return sidecarText("team_rules_denied")
        default: return sidecarText("team_rules_unknown")
        }
    }

    /// Why; nil where the answer stands alone, as with a reason of a newer sdk.
    static func reason(_ answer: TeamRulesScreen.Answer) -> String? {
        switch answer.reasonId {
        case SdkSidecarTeamAccessReasonRule:
            return sidecarText(answer.isGranted ? "team_rules_why_approved" : "team_rules_why_rule")
        case SdkSidecarTeamAccessReasonNoRule: return sidecarText("team_rules_why_none")
        case SdkSidecarTeamAccessReasonOwnDevices: return sidecarText("team_rules_why_own_devices")
        case SdkSidecarTeamAccessReasonShared: return sidecarText("team_rules_why_shared")
        case SdkSidecarTeamAccessReasonSealed: return sidecarText("team_rules_why_sealed")
        default:
            return device(answer.reasonId) == nil
                ? TeamRolesWords.unread(answer.reasonId) : sidecarText("team_rules_why_device")
        }
    }

    /// What keeps one of the two devices out, beside its name; nil for another
    /// reason.
    static func device(_ reasonId: String) -> String? {
        switch reasonId {
        case SdkSidecarTeamAccessReasonUnadmitted: return sidecarText("team_rules_not_let_in")
        case SdkSidecarTeamAccessReasonRevoked: return sidecarText("other_device_revoked")
        case SdkSidecarTeamAccessReasonExpired: return String(localized: "Expired")
        case SdkSidecarTeamAccessReasonParked: return String(localized: "Waiting for approval")
        case SdkSidecarTeamAccessReasonSuspended: return sidecarText("bridge_device_suspended")
        default: return nil
        }
    }

    /// An answer for a role is about somebody who has that alone.
    static func about(_ asker: TeamRulesScreen.Choice?) -> String? {
        guard let asker, asker.kindId != SdkSidecarTeamAccessDevice else { return nil }
        return sidecarText("team_rules_about_role")
    }

    // MARK: the switch for people's own Bot sessions

    static func isOn(_ own: TeamRulesScreen.OwnSessions) -> Bool? {
        switch own.stateId {
        case SdkSidecarTeamOwnSessionsOn: return true
        case SdkSidecarTeamOwnSessionsOff, SdkSidecarTeamOwnSessionsEnclavesOff: return false
        default: return nil
        }
    }

    /// Under the switch: what being off means, and why it can't be changed.
    static func notes(_ own: TeamRulesScreen.OwnSessions) -> [String] {
        [
            own.stateId == SdkSidecarTeamOwnSessionsSome ? sidecarText("team_rules_own_sessions_some") : nil,
            sidecarText("team_rules_own_sessions_off"),
            reason(own),
        ].compactMap { $0 }
    }

    private static func reason(_ own: TeamRulesScreen.OwnSessions) -> String? {
        own.reasonId == SdkSidecarTeamOwnSessionsEnclavesOff
            ? sidecarText("team_rules_enclaves_off") : switchReason(own.reasonId)
    }

    private static func switchReason(_ reasonId: String) -> String? {
        reasonId == SdkSidecarTeamRulesNoPolicy ? sidecarText("team_rules_no_policy") : TeamWords.reason(reasonId)
    }

    // MARK: the switch for approving with a computer's own unlock

    static func isOn(_ unlock: TeamRulesScreen.ComputerUnlock) -> Bool { unlock.stateId == SdkSidecarTeamUnlockOn }

    /// Under the switch: what an unlock is, the rules that say otherwise, and
    /// why it can't be changed.
    static func notes(_ unlock: TeamRulesScreen.ComputerUnlock) -> [String] {
        [
            sidecarText("team_rules_unlock_note"),
            unlock.stateId == SdkSidecarTeamUnlockSome ? sidecarText("team_rules_unlock_some") : nil,
            isOn(unlock) && 0 < unlock.ruleCount ? sidecarText("team_rules_unlock_on_except") : nil,
            switchReason(unlock.reasonId),
        ].compactMap { $0 }
    }

    // MARK: a change of the rules

    /// What it does; nil for one that this app has no word for, which nobody
    /// may confirm here.
    static func effect(_ change: TeamRulesScreen.Change) -> String? {
        switch change.changeId {
        case SdkSidecarTeamRulesOwnSessionsOn: return sidecarText("team_rules_own_sessions")
        case SdkSidecarTeamRulesOwnSessionsOff: return sidecarText("team_rules_own_sessions_off")
        case SdkSidecarTeamRulesUnlockOn: return sidecarText("team_rules_unlock_ask_on")
        case SdkSidecarTeamRulesUnlockOff: return sidecarText("team_rules_unlock_ask_off")
        default: return nil
        }
    }

    /// The button that agrees to it.
    static func action(_ change: TeamRulesScreen.Change) -> String {
        switch change.changeId {
        case SdkSidecarTeamRulesUnlockOn: return sidecarText("turn_on")
        case SdkSidecarTeamRulesUnlockOff: return sidecarText("turn_off")
        default: return String(localized: "Save")
        }
    }

    /// Why nothing was saved.
    static func refusal(_ change: TeamRulesScreen.Change) -> String {
        switch change.errorId {
        case SdkSidecarTeamRulesErrorDevice: return sidecarText("team_rules_not_here")
        case SdkSidecarTeamOwnSessionsEnclavesOff: return sidecarText("team_rules_enclaves_off")
        case SdkSidecarTeamRulesNoPolicy: return sidecarText("team_rules_no_policy")
        case SdkSidecarTeamRulesErrorTests: return sidecarText("team_rules_tests_fail")
        default: return TeamSignatureWords.refusal(change.errorId, presenceId: change.presenceId)
        }
    }

    /// Settings that somebody else changed, with who signed them.
    static func record(_ record: TeamRulesScreen.LeftOut) -> KitFact {
        let name: String
        switch record.recordId {
        case SdkSidecarTeamRecordServices: name = sidecarText("team_rules_left_services")
        case SdkSidecarTeamRecordVersions: name = sidecarText("team_rules_left_versions")
        case SdkSidecarTeamRecordPolicy: name = sidecarText("team_scope_policy")
        case SdkSidecarTeamRecordBridge: name = sidecarText("team_rules_left_bridge")
        default: name = sidecarText("team_rules_left_other")
        }
        return KitFact(label: name, value: record.signer.map(subject) ?? "")
    }

    /// What of others Save agrees to: another change of theirs is another question.
    static func others(_ change: TeamRulesScreen.Change) -> [String] {
        [change.pending, change.leftOut].flatMap { records in
            ["-"] + records.flatMap { [$0.recordId, $0.signer.map(subject) ?? ""] }
        }
    }

    // MARK: a change that waits for another admin

    /// Whom or what it is about: a person by their address, a device by its
    /// name.
    static func subject(_ subject: TeamRulesScreen.Subject) -> String {
        guard !subject.deviceId.isEmpty else { return TeamWords.person(subject.email) }
        return subject.deviceName.isEmpty ? sidecarText("approval_field_device") : sidecarName(subject.deviceName)
    }

    /// Beside it: whose device, and an id where nothing else names it.
    static func facts(_ subject: TeamRulesScreen.Subject) -> String? {
        KitRules.facts([
            subject.isMe ? sidecarText("team_people_you") : nil,
            subject.deviceId.isEmpty || subject.isMe || subject.email.isEmpty ? nil : sidecarAddress(subject.email),
            subject.deviceId.isEmpty
                ? TeamWords.personId(subject.email, id: subject.memberId)
                : subject.deviceName.isEmpty ? TeamWords.shortId(subject.deviceId) : nil,
        ])
    }

    /// The kinds of a change that this app has words for. One that isn't here is
    /// listed, and nobody signs it here (isTold).
    static let titles: [String: String] = [
        SdkSidecarTeamChangeRoles: "team_change_roles",
        SdkSidecarTeamChangeRoleRights: "team_change_role_rights",
        SdkSidecarTeamChangeRoleFollow: "team_change_role_follow",
        SdkSidecarTeamChangeMemberAdmit: "team_change_member_admit",
        SdkSidecarTeamChangeMemberRemove: "team_remove",
        SdkSidecarTeamChangeDeviceAdmit: "team_change_device_admit",
        SdkSidecarTeamChangeEnclaveAdmit: "team_change_enclave_admit",
        SdkSidecarTeamChangeDeviceRevoke: "team_change_device_revoke",
        SdkSidecarTeamChangeSuspend: "team_change_suspend",
        SdkSidecarTeamChangeUnsuspend: "team_change_unsuspend",
        SdkSidecarTeamChangeRecoveryCode: "team_change_recovery_code",
    ]

    static func title(_ change: TeamRulesScreen.Waiting) -> String {
        guard let wordsId = titles[change.changeId] else { return sidecarText("team_change_other") }
        return sidecarText(wordsId)
    }

    /// In the list: whom it is about, and how far it is.
    static func line(_ change: TeamRulesScreen.Waiting) -> String? {
        // an enclave has no name of its own: whose agents work on it says more
        let whom = change.subject.map { change.isEnclave ? TeamWords.person($0.email) : subject($0) }
            // of several people the page names each
            ?? (change.roles.count == 1 ? change.roles[0].person.map(subject) : nil)
            ?? (change.rights.count == 1 ? TeamWords.person(change.rights[0].email) : nil)
            ?? follows(change)
        return KitRules.facts([whom, signatures(change)])
    }

    /// Which group a role follows from then on, or that it follows none. Nil for
    /// every other change.
    static func follows(_ change: TeamRulesScreen.Waiting) -> String? {
        guard change.changeId == SdkSidecarTeamChangeRoleFollow else { return nil }
        let role = change.roleName.isEmpty ? TeamWords.role(change.roleId) : sidecarName(change.roleName)
        return change.isFollowing
            ? sidecarText("team_change_role_follow_to", role, sidecarName(change.followGroup))
            : sidecarText("team_change_role_follow_none", role)
    }

    static func signatures(_ change: TeamRulesScreen.Waiting) -> String {
        sidecarText("team_change_signatures", change.signedCount.formatted(), change.neededCount.formatted())
    }

    /// What it changes, all of it.
    static func facts(_ change: TeamRulesScreen.Waiting) -> [KitFact] {
        var facts: [KitFact] = []
        if change.isEnclave, let member = change.subject {
            facts.append(KitFact(
                label: sidecarText("approval_field_member"),
                value: KitRules.facts([
                    TeamWords.person(member.email),
                    member.isMe ? sidecarText("team_people_you") : nil,
                    TeamWords.personId(member.email, id: member.memberId),
                    member.deviceName.isEmpty ? TeamWords.shortId(member.deviceId) : sidecarName(member.deviceName),
                ]) ?? ""
            ))
        } else if let subject = change.subject {
            facts.append(KitFact(
                label: sidecarText(subject.deviceId.isEmpty ? "approval_field_member" : "approval_field_device"),
                value: KitRules.facts([Self.subject(subject), Self.facts(subject)]) ?? ""
            ))
        }
        if let follows = follows(change) {
            facts.append(KitFact(label: sidecarText("team_change_role"), value: follows))
        } else if !change.roleName.isEmpty {
            facts.append(KitFact(label: sidecarText("team_change_role"), value: sidecarName(change.roleName)))
        } else if !change.roleId.isEmpty {
            facts.append(KitFact(label: sidecarText("team_change_role"), value: TeamWords.role(change.roleId)))
        }
        if !change.tags.isEmpty {
            facts.append(KitFact(
                label: sidecarText("team_change_tags"), value: sidecarAddress(change.tags.joined(separator: ", "))
            ))
        }
        for role in change.roles {
            facts.append(KitFact(
                label: role.person.map(subject) ?? sidecarText("approval_field_member"),
                value: [
                    sidecarText("team_change_from_to", TeamWords.role(role.before), TeamWords.role(role.after)),
                    TeamWords.devices(role.devices),
                    role.addressId.isEmpty ? nil : sidecarText("team_address_unconfirmed"),
                ].compactMap { $0 }.joined(separator: "\n")
            ))
        }
        if let needed = change.needed {
            facts.append(KitFact(
                label: sidecarText("team_change_needed"),
                value: sidecarText("team_change_from_to", needed.before.formatted(), needed.after.formatted())
            ))
        }
        return facts
    }

    /// Who signed one of its signatures.
    static func signer(_ signer: TeamRulesScreen.Subject) -> (title: String, facts: String?) {
        (
            // the person is who signed, and the device says where
            signer.email.isEmpty && !signer.deviceId.isEmpty ? subject(signer) : TeamWords.person(signer.email),
            KitRules.facts([
                signer.isMe ? sidecarText("team_people_you") : nil,
                signer.email.isEmpty || signer.deviceName.isEmpty ? nil : sidecarName(signer.deviceName),
                signer.isRecovery ? sidecarText("team_change_recovery") : nil,
            ])
        )
    }

    /// When it ends, and what it waits for beside signatures.
    static func notes(_ change: TeamRulesScreen.Waiting) -> [String] {
        let about: [String?]
        switch change.changeId {
        case SdkSidecarTeamChangeRecoveryCode: about = recoveryCode(change)
        case SdkSidecarTeamChangeEnclaveAdmit: about = enclave(change)
        default: about = [change.isCompromised ? sidecarText("team_change_compromised") : nil]
        }
        let ends: [String?] = [
            change.waitsForTime
                ? sidecarText(change.isOwnersRecovery ? "team_change_recovery_wait_owner" : "team_change_recovery_wait")
                : nil,
            // once: over Sign it is the reason
            change.needsOwner && change.reasonId != SdkSidecarTeamChangeOwnerFirst
                ? sidecarText("team_sign_owner_needed") : nil,
            change.endsAt.map {
                sidecarText("team_change_ends", $0.formatted(date: .abbreviated, time: .shortened))
            },
        ]
        return (about + ends).compactMap { $0 }
    }

    /// Of a recovery code that a person with rights by one of the Team's own
    /// roles asked for: what it takes the place of, and when to sign it. The code
    /// itself is nowhere here.
    private static func recoveryCode(_ change: TeamRulesScreen.Waiting) -> [String?] {
        [
            sidecarText(change.isReplacing ? "team_change_recovery_code_replaces" : "team_change_recovery_code_first"),
            change.isCompromised ? sidecarText("team_change_recovery_code_compromised") : nil,
            sidecarText("team_change_recovery_code_body"),
        ]
    }

    /// Of a cloud computer that a member's agents work on: what it can do, and
    /// until when. The day that the change itself ends stands after it.
    private static func enclave(_ change: TeamRulesScreen.Waiting) -> [String?] {
        [
            sidecarText("team_change_enclave_admit_body"),
            change.enclaveEndsAt.map {
                sidecarText("team_change_enclave_until", $0.formatted(date: .abbreviated, time: .shortened))
            },
        ]
    }

    /// All that Sign agrees to: another one, or the same one changed, has to be
    /// seen again.
    static func asked(_ change: TeamRulesScreen.Waiting) -> [String] {
        [change.id, title(change), signatures(change)]
            + facts(change).flatMap { [$0.label, $0.value] }
            + TeamOwnRoleWords.asked(before: change.rightsBefore, after: change.rightsAfter)
            + TeamOwnRoleWords.asked(change.rights)
            + notes(change) + InboxKeysWords.lines(change.losses) + [change.enclaveKey, change.reasonId]
            + change.signers.map { [signer($0).title, signer($0).facts ?? ""].joined(separator: " ") }
    }

    /// Over Sign: what this person's signature does, once the core has the
    /// question.
    static func signs(_ sign: TeamRulesScreen.Sign?) -> String? {
        guard let sign else { return nil }
        if sign.isCompleting { return sidecarText("team_sign_completes") }
        return 0 < sign.missingAfterCount ? sidecarText("team_sign_missing", sign.missingAfterCount.formatted()) : nil
    }

    /// This app has words for all that a signature would agree to: for the
    /// change itself, and for each right that it gives or takes. What the change
    /// doesn't say of itself is the sdk's to refuse.
    static func isTold(_ change: TeamRulesScreen.Waiting) -> Bool {
        guard titles[change.changeId] != nil else { return false }
        if change.changeId == SdkSidecarTeamChangeRoleRights {
            return TeamOwnRoleWords.isTold(before: change.rightsBefore, after: change.rightsAfter, change.rights)
        }
        return change.rights.isEmpty && change.rightsBefore.isEmpty && change.rightsAfter.isEmpty
    }

    static func canSign(_ change: TeamRulesScreen.Waiting) -> Bool {
        change.reasonId.isEmpty && isTold(change)
    }

    /// Why this person can't sign it here; nil where nothing is in the way.
    static func reason(_ change: TeamRulesScreen.Waiting) -> String? {
        switch change.reasonId {
        case "" where !isTold(change): return sidecarText("team_change_not_shown")
        case SdkSidecarTeamErrorAddressUnconfirmed: return sidecarText("team_address_unconfirmed")
        case SdkSidecarTeamChangeNoAnswer: return sidecarText("team_sign_no_answer")
        case SdkSidecarTeamChangeSigned: return sidecarText("team_change_signed")
        case SdkSidecarTeamChangeNotCounted: return sidecarText("team_change_not_counted")
        case SdkSidecarTeamChangeNotShown: return sidecarText("team_change_not_shown")
        case SdkSidecarTeamChangeSuperseded: return sidecarText("team_sign_superseded")
        case SdkSidecarTeamChangeOwnerFirst: return sidecarText("team_sign_owner_needed")
        case SdkSidecarTeamChangeNoDevice:
            return sidecarText(
                change.changeId == SdkSidecarTeamChangeRoleRights
                    ? "team_right_no_device" : "team_role_change_no_device"
            )
        case SdkSidecarTeamChangeAllAdmins: return sidecarText("team_sign_all_admins")
        case SdkSidecarTeamChangeOnApprovals: return sidecarText("team_sign_on_approvals")
        default: return TeamWords.reason(change.reasonId)
        }
    }
}
