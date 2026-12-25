//
//  TeamOwnRoleWords.swift
//  URnetwork
//
//  What the pages of a Team's own roles say, and what a person can sign for
//  because the page says all of it.
//

import Foundation
import URnetworkSdk

enum TeamOwnRoleWords {
    // MARK: the rights

    /// What it lets its holder do. Nil for one that this app has no word for.
    static func right(_ id: String) -> String? {
        switch id {
        case SdkSidecarTeamRightRead: return sidecarText("team_right_read")
        case SdkSidecarTeamRightPolicy: return sidecarText("team_right_policy")
        case SdkSidecarTeamRightDevices: return sidecarText("team_right_devices")
        case SdkSidecarTeamRightPeople: return sidecarText("team_right_people")
        case SdkSidecarTeamRightKeys: return sidecarText("team_right_keys")
        case SdkSidecarTeamRightBilling: return sidecarText("team_right_billing")
        default: return nil
        }
    }

    /// In one line, nil for none. A right's words have commas of their own.
    static func rights(_ ids: [String]) -> String? {
        let words = ids.compactMap(right)
        return words.isEmpty ? nil : words.joined(separator: "; ")
    }

    /// Why this person can't give or take it; nil where nothing is in the way.
    static func reason(_ id: String) -> String? {
        switch id {
        case SdkSidecarTeamRightNotYours: return sidecarText("team_right_not_yours")
        case SdkSidecarTeamRightNoAdmin: return sidecarText("team_right_no_admin")
        case SdkSidecarTeamRightTooFew: return sidecarText("team_right_too_few")
        case SdkSidecarTeamRightNeedsRead: return sidecarText("team_right_needs_read")
        case SdkSidecarTeamRightNoPeople: return sidecarText("team_right_no_people")
        case SdkSidecarTeamRightNoDevice: return sidecarText("team_right_no_device")
        case SdkSidecarTeamRightNotSaved: return sidecarText("team_right_not_saved")
        case SdkSidecarTeamRightOff: return sidecarText("team_right_off")
        default: return TeamWords.reason(id)
        }
    }

    // MARK: who has them

    static func facts(_ holder: TeamOwnRoleScreen.Holder) -> String? {
        KitRules.facts([
            holder.isMe ? sidecarText("team_people_you") : nil,
            TeamWords.personId(holder.email, id: holder.id),
            holder.hasAccessOnly
                ? sidecarText("team_right_access_only")
                : holder.isOn && !holder.isInRole ? sidecarText("team_right_left_role") : nil,
            reason(holder.reasonId),
            holder.addressId.isEmpty ? nil : sidecarText("team_address_unconfirmed"),
        ])
    }

    /// By their address, or by the start of the id that stands for one.
    static func isFound(_ holder: TeamOwnRoleScreen.Holder, by query: String) -> Bool {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return true }
        return holder.email.range(of: words, options: .caseInsensitive) != nil
            || holder.id.range(of: words, options: [.caseInsensitive, .anchored]) != nil
    }

    // MARK: the change of them

    static func lines(_ person: TeamOwnRoleScreen.Move) -> String {
        [
            KitRules.facts([
                person.isMe ? sidecarText("team_people_you") : nil,
                TeamWords.personId(person.email, id: person.memberId),
                person.roleId.isEmpty ? nil : TeamWords.role(person.roleId),
            ]),
            TeamWords.devices(person.devices),
            person.addressId.isEmpty ? nil : sidecarText("team_address_unconfirmed"),
            rights(person.gains).map { sidecarText("team_right_gains", $0) },
            rights(person.loses).map { sidecarText("team_right_loses", $0) },
        ].compactMap { $0 }.joined(separator: "\n")
    }

    /// What the role may do before and after; none where that stays.
    static func facts(before: [String], after: [String]) -> [KitFact] {
        guard Set(before) != Set(after) else { return [] }
        return [("team_rules_before", before), ("team_rules_after", after)].map { label, ids in
            KitFact(label: sidecarText(label), value: rights(ids) ?? String(localized: "None"))
        }
    }

    /// The page names what the role may do, everybody it is about, and all that
    /// they gain and lose. Nobody signs for anything else.
    static func isTold(before: [String], after: [String], _ people: [TeamOwnRoleScreen.Move]) -> Bool {
        (Set(before) != Set(after) || !people.isEmpty)
            && (before + after).allSatisfy { right($0) != nil }
            && people.allSatisfy { person in
                let moved = person.gains + person.loses
                return !moved.isEmpty && moved.allSatisfy { right($0) != nil }
            }
    }

    /// Nobody gets a right whose address the server doesn't confirm.
    static func isConfirmed(_ people: [TeamOwnRoleScreen.Move]) -> Bool {
        people.allSatisfy { $0.addressId.isEmpty || $0.gains.isEmpty }
    }

    static func isTold(_ change: TeamOwnRoleScreen.RightsChange) -> Bool {
        isTold(before: change.before, after: change.after, change.people)
    }

    static func canSign(_ change: TeamOwnRoleScreen.RightsChange) -> Bool {
        isTold(change) && isConfirmed(change.people)
    }

    static func notes(_ change: TeamOwnRoleScreen.RightsChange) -> [String] {
        [
            1 < change.signaturesNeeded
                ? sidecarText("team_role_change_signatures", change.signaturesNeeded.formatted()) : nil,
            change.needsOwner ? sidecarText("team_sign_owner_needed") : nil,
            change.replacesWaiting ? sidecarText("team_role_change_replaces") : nil,
        ].compactMap { $0 }
    }

    /// All that the button agrees to: what changes in it has to be read again.
    /// Nil while it is worked out, when nothing is said yet, and once it is over.
    static func asked(_ change: TeamOwnRoleScreen.RightsChange) -> [String]? {
        guard isAsked(change.stateId) else { return nil }
        return ["\(change.id)"] + asked(before: change.before, after: change.after) + asked(change.people) + notes(change)
    }

    private static func isAsked(_ stateId: String) -> Bool {
        stateId == SdkSidecarTeamStepConfirm || stateId == SdkSidecarTeamStepSending
    }

    static func asked(before: [String], after: [String]) -> [String] { before + ["-"] + after + ["-"] }

    static func asked(_ people: [TeamOwnRoleScreen.Move]) -> [String] {
        people.flatMap { [$0.memberId, TeamWords.person($0.email), lines($0)] }
    }

    /// Nil before it is known which devices pause.
    static func asked(_ turnOn: TeamOwnRoleScreen.TurnOn) -> [String]? {
        guard isAsked(turnOn.stateId) else { return nil }
        return ["\(turnOn.id)", more(turnOn) ?? ""] + turnOn.devices.map { "\($0.deviceId) \($0.deviceName) \($0.email)" }
    }

    /// How many devices pause beside those that are listed, nil for none.
    static func more(_ turnOn: TeamOwnRoleScreen.TurnOn) -> String? {
        let count = max(turnOn.hasMoreDevices ? 1 : 0, turnOn.deviceCount - Int64(turnOn.devices.count))
        guard 0 < count else { return nil }
        // as many at least
        return sidecarText("team_rules_effects_more", count.formatted() + (turnOn.hasMoreDevices ? "+" : ""))
    }

    // MARK: the role

    /// Why the policy doesn't take its name, or it can't be removed.
    static func error(_ id: String) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarTeamRoleNameTaken: return sidecarText("team_own_role_name_taken")
        case SdkSidecarTeamRoleHasRights: return sidecarText("team_own_role_has_rights")
        case SdkSidecarTeamRoleNameEmpty, SdkSidecarTeamRoleNameTooLong, SdkSidecarTeamRoleNameNotAllowed:
            return sidecarText("team_own_role_name_bad")
        default: return TeamWords.reason(id)
        }
    }

    static func addresses(_ size: Int64) -> String {
        size == 0 ? String(localized: "None") : sidecarText("team_own_role_addresses", size.formatted())
    }

    /// What the sdk offers, none, and what the role has now.
    static func sizes(of role: TeamOwnRoleScreen.Role) -> [Int64] {
        Set([0, role.rangeSize] + role.rangeSizes).sorted()
    }
}
