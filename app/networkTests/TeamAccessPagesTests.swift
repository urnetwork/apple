//
//  TeamAccessPagesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What the pages of a Team's roles, of its access rules and of a device that
/// asks to be let in say, where the sdk leaves it to the app (TM2, TM5 to TM7).
struct TeamAccessPagesTests {

    // MARK: roles

    private func role(_ id: String, kind: String) -> TeamRolesScreen.Role {
        .init(
            id: id, version: 1, kindId: kind, roleId: "", name: id, isFromDirectory: false,
            personCount: 0, deviceCount: 0, ruleCount: 0, rangeId: "", range: "", rangeSize: 0, rangeTaken: 0,
            markId: ""
        )
    }

    /// A newer sdk names other kinds, and none may stand under a heading that
    /// isn't its own. The next read's edits still count from every row.
    @Test func aKindThatTheAppDoesNotKnowStaysOutOfTheList() {
        var held = SidecarRows<TeamRolesScreen.Role>()
        let rows = [
            role("own", kind: "of a newer sdk"), role("owner", kind: SdkSidecarTeamAccessBuiltIn),
            role("design", kind: SdkSidecarTeamAccessGroup), role("db", kind: SdkSidecarTeamAccessTag),
        ]
        let isFitting = held.apply(
            reset: true, edits: [SidecarRowEdit(start: 0, removed: 0, added: 4)], count: 4, edges: .init()
        ) { rows[$0] }
        #expect(isFitting)
        #expect(held.showing(TeamRolesWords.isKnown).rows.map(\.id) == ["owner", "design", "db"])
        #expect(held.rows.count == 4)
    }

    /// A field over a short list only stands in the way.
    @Test func onlyALargeListHasASearch() {
        func rows(_ count: Int) -> SidecarRows<TeamRolesScreen.Role> {
            var rows = SidecarRows<TeamRolesScreen.Role>()
            _ = rows.apply(reset: true, edits: [], count: 0, edges: .init(totalCount: count)) { _ in nil }
            return rows
        }
        #expect(!TeamRolesWords.hasSearch(rows(7), query: ""))
        #expect(!TeamRolesWords.hasSearch(rows(100), query: ""))
        #expect(TeamRolesWords.hasSearch(rows(101), query: ""))
        // it narrowed the list, and it is the way back
        #expect(TeamRolesWords.hasSearch(rows(1), query: "design"))
    }

    // MARK: access rules

    private func rule(_ change: (SdkSidecarTeamAccessRuleRow) -> Void) -> TeamRule {
        let row = SdkSidecarTeamAccessRuleRow()
        row.number = 3
        row.kindId = SdkSidecarTeamAccessRuleGrant
        change(row)
        return TeamRule(row)
    }

    /// People speak of a rule by its number, so a name never hides it.
    @Test func aRuleSaysItsNumberBesideItsName() {
        let named = rule { $0.name = "On call" }
        #expect(named.title.contains("3"))
        #expect(named.title.contains("On call"))
        #expect(rule { _ in }.title.contains("3"))
    }

    @Test func aRuleSaysThatSomebodyApprovesFirstAndThatItEnded() {
        let request = rule {
            $0.kindId = SdkSidecarTeamAccessRuleRequest
            $0.expired = true
            $0.note = "until the move is over"
        }
        #expect(request.notes == [
            sidecarText("team_role_rule_request"), String(localized: "Expired"), "until the move is over",
        ])
        #expect(rule { _ in }.notes.isEmpty)
    }

    @Test func aPortIsReadInEveryScriptAndNothingElseIsOne() {
        #expect(TeamRulesWords.port("443") == 443)
        #expect(TeamRulesWords.port(" 22 ") == 22)
        #expect(TeamRulesWords.port("٤٤٣") == 443)
        for typed in ["", " ", "0", "65536", "+443", "-1", "4 43", "22,80", "ssh", "99999999999999999999"] {
            #expect(TeamRulesWords.port(typed) == nil, "\(typed)")
        }
    }

    private func answer(_ id: String, _ reasonId: String) -> TeamRulesScreen.Answer {
        .init(id: id, reasonId: reasonId, isOfHost: false, rule: nil, isGranted: false, signedAt: nil)
    }

    /// "This device can't tell" is never said as a no.
    @Test func whatIsNotKnownIsNoRefusal() {
        let denied = TeamRulesWords.answer(answer(SdkSidecarTeamAccessDenied, SdkSidecarTeamAccessReasonNoRule))
        for id in [SdkSidecarTeamAccessUnknown, "", "of a newer sdk"] {
            #expect(TeamRulesWords.answer(answer(id, "")) != denied, "\(id)")
        }
        #expect(TeamRulesWords.reason(answer(SdkSidecarTeamAccessUnknown, "of a newer sdk")) == nil)
    }

    /// An answer for a role says that it is about somebody with that alone.
    @Test func anAnswerForARoleSaysWhomItIsAbout() {
        func choice(_ kind: String) -> TeamRulesScreen.Choice {
            .init(id: "1", kindId: kind, roleId: "", name: "design", email: "", address: "")
        }
        #expect(TeamRulesWords.about(choice(SdkSidecarTeamAccessGroup)) != nil)
        #expect(TeamRulesWords.about(choice(SdkSidecarTeamAccessDevice)) == nil)
        #expect(TeamRulesWords.about(nil) == nil)
    }

    /// Nobody may agree to a change that this app can't put in words.
    @Test func aChangeOfTheRulesThatHasNoWordsHasNoEffect() {
        func change(_ id: String) -> TeamRulesScreen.Change {
            .init(id: 1, changeId: id, stateId: "", added: [], removed: [], leftOut: [], errorId: "")
        }
        #expect(TeamRulesWords.effect(change(SdkSidecarTeamRulesOwnSessionsOn)) != nil)
        #expect(TeamRulesWords.effect(change(SdkSidecarTeamRulesOwnSessionsOff)) != nil)
        #expect(TeamRulesWords.effect(change("of a newer sdk")) == nil)
        let turns = [SdkSidecarTeamRulesUnlockOn: "on", SdkSidecarTeamRulesUnlockOff: "off"]
        for (id, way) in turns {
            #expect(TeamRulesWords.effect(change(id)) == sidecarText("team_rules_unlock_ask_\(way)"))
            #expect(TeamRulesWords.action(change(id)) == sidecarText("turn_\(way)"))
        }
    }

    /// Rules that say otherwise than the switch are named, whichever way it is.
    @Test func theSwitchForAComputersUnlockNamesTheRulesItLeavesAlone() {
        func unlock(_ id: String, rules: Int64 = 0, reasonId: String = "") -> TeamRulesScreen.ComputerUnlock {
            .init(stateId: id, reasonId: reasonId, ruleCount: rules)
        }
        let note = sidecarText("team_rules_unlock_note")
        #expect(TeamRulesWords.isOn(unlock(SdkSidecarTeamUnlockOn)))
        #expect(TeamRulesWords.notes(unlock(SdkSidecarTeamUnlockOn)) == [note])
        #expect(TeamRulesWords.notes(unlock(SdkSidecarTeamUnlockOn, rules: 2))
            == [note, sidecarText("team_rules_unlock_on_except")])
        #expect(!TeamRulesWords.isOn(unlock(SdkSidecarTeamUnlockSome, rules: 1)))
        #expect(TeamRulesWords.notes(unlock(SdkSidecarTeamUnlockSome, rules: 1))
            == [note, sidecarText("team_rules_unlock_some")])
        #expect(TeamRulesWords.notes(unlock(SdkSidecarTeamUnlockOff, reasonId: SdkSidecarTeamRulesNoPolicy))
            == [note, sidecarText("team_rules_no_policy")])
    }

    /// A key of the policy may look like one of the page's own.
    @Test func whatIsOpenBesideTheRulesIsFoundAgain() {
        for detail in [
            TeamRulesDetail.check, .rule("grant 3"), .rule("check"), .rule("change 1"), .change("rule 1"), .change(""),
        ] {
            #expect(TeamRulesDetail(detail.key) == detail, "\(detail.key)")
        }
        #expect(TeamRulesDetail("of an older app") == nil)
    }

    // MARK: asking to be let in

    /// The Sidecar asks by the invitation that they joined with by itself. One
    /// that the person typed stays in the field until this page asked by it.
    @Test func theInvitationTheyJoinedWithIsUsedOnceTheDeviceWaits() {
        var screen = TeamAskScreen()
        #expect(!screen.isUsed(joinedWith: true))
        screen.deviceId = SdkSidecarTeamAskWaits
        #expect(screen.isUsed(joinedWith: true) && !screen.isUsed(joinedWith: false))
        screen.stateId = SdkSidecarTeamStepDone
        #expect(screen.isUsed(joinedWith: false))
    }

    @Test func anInvitationIntoThisTeamSaysThatTheyAreHere() {
        #expect(TeamInvitationWords.refusal(SdkSidecarTeamErrorInviteHere) == sidecarText("team_join_here"))
    }

    @Test func aDeviceThatAskedWaitsBeforeTheNextReadSaysSo() {
        var screen = TeamAskScreen()
        #expect(!screen.isWaiting && !screen.isSpent)
        screen.stateId = SdkSidecarTeamStepDone
        #expect(screen.isWaiting && screen.isSpent)
        // let in meanwhile: nothing waits, and the invitation is of no use
        screen.deviceId = SdkSidecarTeamAskIn
        #expect(!screen.isWaiting && screen.isSpent)
        screen.stateId = SdkSidecarTeamStepEdit
        #expect(!screen.isWaiting && screen.isSpent)
    }

    @Test func whatWaitsWithoutAPageIsNotDrawn() {
        var screen = TeamScreen()
        screen.waits = [
            .init(id: SdkSidecarTeamAttentionWaiting, count: 2), .init(id: "of a newer sdk", count: 1),
        ]
        #expect(screen.shownWaits.map(\.id) == [SdkSidecarTeamAttentionWaiting])
    }

    // MARK: changing a role, and signing another admin's change

    /// An address that the server stopped confirming is another question.
    @Test func anUnconfirmedAddressIsAskedAnew() {
        let step = SdkSidecarTeamStepConfirm, unconfirmed = SdkSidecarTeamAddressUnconfirmed
        #expect(
            roleChange(step, to: SdkSidecarTeamRoleAdmin).asked
                != roleChange(step, to: SdkSidecarTeamRoleAdmin, addressId: unconfirmed).asked
        )
    }

    private func roleChange(
        _ stateId: String, to roleId: String = SdkSidecarTeamRoleMember, signatures: Int64 = 1,
        needed: (before: Int64, after: Int64)? = nil, replacesWaiting: Bool = false, endsInvites: Bool = false,
        addressId: String = "", needsOwner: Bool = false
    ) -> TeamPeopleScreen.RoleChange {
        .init(
            id: 1, memberId: "m", email: "ada@example.com", devices: [], addressId: addressId, stateId: stateId,
            choices: [roleId],
            fromRoleId: SdkSidecarTeamRoleAdmin, toRoleId: roleId, signaturesNeeded: signatures,
            needsOwner: needsOwner, needed: needed, replacesWaiting: replacesWaiting, endsInvites: endsInvites,
            endsAt: nil, signatureId: "", errorId: "", presenceId: "", canConfirm: true
        )
    }

    /// Change role waits until its last line was on the screen, and again after
    /// one of them changed.
    @Test func whatAChangeOfARoleDoesIsAskedAsAWhole() {
        #expect(roleChange(SdkSidecarTeamStepEdit, to: "").asked == nil)
        #expect(roleChange(SdkSidecarTeamStepChecking).asked == nil)
        #expect(roleChange(SdkSidecarTeamStepDone).asked == nil)
        let one = roleChange(SdkSidecarTeamStepConfirm).asked
        #expect(one != nil)
        // the same while it is sent
        #expect(roleChange(SdkSidecarTeamStepSending).asked == one)
        for other in [
            roleChange(SdkSidecarTeamStepConfirm, to: SdkSidecarTeamRoleAuditor),
            roleChange(SdkSidecarTeamStepConfirm, signatures: 2),
            roleChange(SdkSidecarTeamStepConfirm, needed: (2, 1)),
            roleChange(SdkSidecarTeamStepConfirm, replacesWaiting: true),
            roleChange(SdkSidecarTeamStepConfirm, endsInvites: true),
            roleChange(SdkSidecarTeamStepConfirm, needsOwner: true),
        ] {
            #expect(other.asked != one)
        }
    }

    @Test func aChangeOfARoleSaysOnlyWhatHolds() {
        #expect(TeamRoleChangeWords.notes(roleChange(SdkSidecarTeamStepConfirm)).isEmpty)
        let all = roleChange(
            SdkSidecarTeamStepConfirm, signatures: 2, needed: (2, 1), replacesWaiting: true, endsInvites: true,
            needsOwner: true
        )
        #expect(TeamRoleChangeWords.notes(all).count == 5)
    }

    /// Admins alone don't make or remove an Owner, and the page says so before
    /// they sign: in the question, and on a change that waits.
    @Test func aChangeThatAnOwnerHasToSignSaysSo() {
        let owner = sidecarText("team_sign_owner_needed")
        #expect(TeamRoleChangeWords.notes(roleChange(SdkSidecarTeamStepConfirm, needsOwner: true)) == [owner])
        #expect(TeamRulesWords.notes(waiting(signed: 2, of: 2, needsOwner: true)) == [owner])
        #expect(!TeamRulesWords.notes(waiting(signed: 1, of: 2)).contains(owner))
        // where an Owner has to sign first it is why there is no Sign, said once
        let first = waiting(signed: 1, of: 2, reasonId: SdkSidecarTeamChangeOwnerFirst, needsOwner: true)
        #expect(TeamRulesWords.notes(first).isEmpty && TeamRulesWords.reason(first) == owner)
        // read again once an Owner has signed
        #expect(
            TeamRulesWords.asked(waiting(signed: 1, of: 3, needsOwner: true))
                != TeamRulesWords.asked(waiting(signed: 1, of: 3))
        )
    }

    private func removal(needsOwner: Bool) -> TeamPeopleScreen.Removal {
        .init(
            id: 1, memberId: "m", email: "ada@example.com", stateId: SdkSidecarTeamStepConfirm, signaturesNeeded: 2,
            needsOwner: needsOwner, deviceCount: 1, agentCount: 0, projectCount: 0, signatureId: "",
            doesKeyStillAdmit: false, refusal: nil
        )
    }

    @Test func removingAnOwnerIsAskedWithTheOwnersSignature() {
        #expect(removal(needsOwner: true).asked != removal(needsOwner: false).asked)
    }

    /// What the core said is for its log. A reason of a newer sdk is a refusal
    /// too, and never "done".
    @Test func everyRefusedSignatureHasAReason() {
        for id in [
            SdkSidecarTeamErrorChanged, SdkSidecarTeamErrorLastOwner, SdkSidecarTeamErrorMemberFirst,
            SdkSidecarTeamErrorNoDevice, SdkSidecarTeamErrorTooFewAdmins, SdkSidecarTeamErrorPresence,
            SdkSidecarTeamRoleNotAdmitted,
            "of a newer sdk", "",
        ] {
            let words = TeamSignatureWords.refusal(id, presenceId: "")
            #expect(!words.isEmpty && !words.contains("newer sdk"), "\(id)")
            #expect(words != sidecarText("team_sign_done"), "\(id)")
        }
        // whether it was signed isn't known, so it isn't said to be refused
        #expect(
            TeamSignatureWords.refusal(SdkSidecarTeamErrorUnknown, presenceId: "")
                != TeamSignatureWords.refusal("of a newer sdk", presenceId: "")
        )
    }

    /// A signature that got no answer may count: the change is opened again to see.
    @Test func aSignatureWithoutAnAnswerSaysThatItMayBeThere() {
        let change = waiting(signed: 1, of: 2, reasonId: SdkSidecarTeamChangeNoAnswer)
        #expect(TeamRulesWords.reason(change) == sidecarText("team_sign_no_answer"))
    }

    /// An older URnetwork program behind the app needs a newer version, which is
    /// never said to be still to come.
    @Test func anOlderProgramIsToldToBeUpdated() {
        let update = sidecarText("ur_older_than_app")
        let id = SdkSidecarViewUpdateRequired
        #expect(TeamWords.reason(id) == update)
        #expect(TeamGroupWords.reason(id) == update)
        #expect(TeamOwnRoleWords.reason(id) == update)
        #expect(TeamSignatureWords.refusal(id, presenceId: "") == update)
        #expect(TeamRulesWords.reason(waiting(signed: 1, of: 2, reasonId: id)) == update)
        #expect(sidecarOlderUr(id) == update)
        #expect(sidecarOlderUr(SdkSidecarViewNotBuilt) == nil)
        // the storage's pages, a Team's sessions and Go apps say it of an act too
        #expect(OldVersionsWords.error(id) == update)
        #expect(RepositoryFoldersWords.error(id) == update)
        #expect(TeamSessionsWords.error(id, answeredOnName: "") == update)
        #expect(GitWords.refusal(id) == update)
        #expect(TakeoutWords.error(id) == update)
        #expect(TeamWords.reason(SdkSidecarViewNotBuilt) == sidecarText("sidecar_state_unavailable"))
    }

    // MARK: a role that follows a group

    /// Who loses the role at once is part of what the yes agrees to, whole.
    @Test func whoLosesTheRoleIsReadBeforeTheYes() {
        let people = ["first@example.com", "second@example.com"].map {
            TeamGroupRolesScreen.Person(
                id: $0, email: $0, group: "", role: nil, isChosen: false,
                reasonId: $0.hasPrefix("second") ? SdkSidecarTeamGroupOwner : "", canTake: false
            )
        }
        let lines = TeamGroupRolesWords.lines(.init(people: people, isBySignIn: true))
        #expect(lines.count == 4)
        #expect(lines[0] == sidecarText("team_groups_follow_losing", Int64(2)))
        #expect(lines[1] == sidecarText("team_groups_follow_by_sign_in"))
        #expect(lines[2].contains("first@example.com"))
        #expect(lines[3].contains(sidecarText("team_groups_reason_owner")))
        #expect(TeamGroupRolesWords.lines(.init()).isEmpty)
        #expect(TeamGroupRolesWords.losingCount(.init(isBySignIn: true)) == nil)
    }

    /// Who can stop a recovery is said as it is: no admin stops an Owner's.
    @Test func anOwnersRecoveryIsNotSaidToBeStoppedByAnAdmin() {
        var change = waiting(signed: 1, of: 1, waitsForTime: true)
        #expect(TeamRulesWords.notes(change) == [sidecarText("team_change_recovery_wait")])
        let asked = TeamRulesWords.asked(change)
        change.isOwnersRecovery = true
        #expect(TeamRulesWords.notes(change) == [sidecarText("team_change_recovery_wait_owner")])
        #expect(TeamRulesWords.asked(change) != asked)
    }

    /// Whoever signs a person's recovery code reads whose it is, what it takes the
    /// place of, and when not to.
    @Test func aWaitingRecoveryCodeSaysWhenToSignIt() {
        var change = waiting(
            signed: 0, of: 1, changeId: SdkSidecarTeamChangeRecoveryCode,
            subject: .init(
                memberId: "m", email: "ada@example.com", isMe: false, deviceId: "", deviceName: "", isRecovery: false
            )
        )
        #expect(TeamRulesWords.title(change) == sidecarText("team_change_recovery_code"))
        #expect(TeamRulesWords.notes(change) == [
            sidecarText("team_change_recovery_code_first"), sidecarText("team_change_recovery_code_body"),
        ])
        #expect(TeamRulesWords.canSign(change))
        let asked = TeamRulesWords.asked(change)
        change.isReplacing = true
        #expect(TeamRulesWords.asked(change) != asked)
        change.isCompromised = true
        #expect(TeamRulesWords.notes(change) == [
            sidecarText("team_change_recovery_code_replaces"), sidecarText("team_change_recovery_code_compromised"),
            sidecarText("team_change_recovery_code_body"),
        ])
    }

    /// A member's cloud computer: whose it is, what it can do, until when and by
    /// which key, and nothing of it reads as a device of a person's.
    @Test func aWaitingCloudComputerSaysWhoseAgentsWorkOnIt() {
        let key = String(repeating: "3f9a21c4", count: 8)
        let member = SdkSidecarTeamAccessSubject()
        member.memberId = "m1"
        member.email = "sam@example.com"
        member.deviceId = "0b1e0d6e-3b0f-4f3a-9d0c-5b0a7f1c2d3e"
        let given = SdkSidecarTeamAccessChange()
        given.key = "1"
        given.changeId = SdkSidecarTeamChangeEnclaveAdmit
        given.subject = member
        given.neededCount = 1
        given.enclaveEndsMillis = 1_798_156_800_000
        given.enclaveKeySha256 = key

        let change = TeamRulesController.waiting(given)
        #expect(TeamRulesWords.title(change) == sidecarText("team_change_enclave_admit"))
        #expect(TeamRulesWords.title(change) != sidecarText("team_change_device_admit"))
        #expect(TeamRulesWords.line(change)?.contains("sam@example.com") == true)
        let facts = TeamRulesWords.facts(change)
        #expect(facts.map(\.label) == [sidecarText("approval_field_member")])
        #expect(facts.first?.value.contains("sam@example.com") == true)
        #expect(facts.first?.value.contains(TeamWords.shortId(member.deviceId) ?? "-") == true)
        let notes = TeamRulesWords.notes(change)
        #expect(notes.first == sidecarText("team_change_enclave_admit_body"))
        #expect(notes.count == 2)
        #expect(TeamRulesWords.canSign(change))
        #expect(TeamRulesWords.reason(change) == nil)
        // another key is another question
        var other = change
        other.enclaveKey = String(repeating: "0", count: 64)
        #expect(TeamRulesWords.asked(other) != TeamRulesWords.asked(change))
    }

    /// It is listed as one that this app can't show, and Sign isn't offered.
    @Test func aChangeWithoutWordsIsNobodysToSignHere() {
        let change = waiting(signed: 0, of: 1, changeId: "of a newer sdk")
        #expect(TeamRulesWords.title(change) == sidecarText("team_change_other"))
        #expect(!TeamRulesWords.canSign(change))
        #expect(TeamRulesWords.reason(change) == sidecarText("team_change_not_shown"))
        for id in TeamRulesWords.titles.keys where id != SdkSidecarTeamChangeEnclaveAdmit {
            #expect(TeamRulesWords.title(waiting(signed: 0, of: 1, changeId: id)) != sidecarText("team_change_other"))
        }
    }

    /// Signed is not yet in force.
    @Test func onlyASignatureThatCompletesTheChangeIsSaidToHaveDoneIt() {
        #expect(TeamSignatureWords.outcome(SdkSidecarTeamSignatureDone, done: "done") == "done")
        #expect(TeamSignatureWords.outcome(SdkSidecarTeamSignatureProposed, done: "done") != "done")
        #expect(TeamSignatureWords.outcome(SdkSidecarTeamSignaturePending, done: "done") != "done")
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(TeamSignatureWords.ends(SdkSidecarTeamSignatureProposed, at: end) != nil)
        #expect(TeamSignatureWords.ends(SdkSidecarTeamSignatureDone, at: end) == nil)
    }

    /// The second admin is told whose address isn't confirmed, and signs nothing
    /// that gives them a role.
    @Test func aWaitingRoleForAnUnconfirmedAddressIsNotSigned() {
        func change(after: String, addressId: String, reasonId: String = "") -> TeamRulesScreen.Waiting {
            waiting(signed: 1, of: 2, reasonId: reasonId, roles: [
                .init(
                    person: nil, before: SdkSidecarTeamRoleAuditor, after: after, devices: ["Ada's laptop"],
                    addressId: addressId
                ),
            ])
        }
        let unconfirmed = SdkSidecarTeamAddressUnconfirmed
        #expect(TeamRulesWords.canSign(change(after: SdkSidecarTeamRoleAdmin, addressId: "")))
        let refused = change(
            after: SdkSidecarTeamRoleAdmin, addressId: unconfirmed, reasonId: SdkSidecarTeamErrorAddressUnconfirmed
        )
        #expect(!TeamRulesWords.canSign(refused))
        #expect(TeamRulesWords.reason(refused) == sidecarText("team_address_unconfirmed"))
        #expect(TeamRulesWords.canSign(change(after: SdkSidecarTeamRoleMember, addressId: unconfirmed)))
        let facts = TeamRulesWords.facts(change(after: SdkSidecarTeamRoleAdmin, addressId: ""))
        #expect(facts.contains { $0.value.contains("Ada's laptop") })
    }

    private func waiting(
        signed: Int64, of needed: Int64, changeId: String = SdkSidecarTeamChangeRoles, reasonId: String = "",
        roles: [TeamRulesScreen.RoleChange] = [], subject: TeamRulesScreen.Subject? = nil,
        needsOwner: Bool = false, waitsForTime: Bool = false
    ) -> TeamRulesScreen.Waiting {
        .init(
            id: "1", changeId: changeId, subject: subject, roleId: "", tags: [], isCompromised: false,
            roles: roles, rightsBefore: [], rightsAfter: [], rights: [], roleName: "", needed: nil,
            signers: [], signedCount: signed, neededCount: needed, needsOwner: needsOwner,
            endsAt: nil, waitsForTime: waitsForTime, reasonId: reasonId
        )
    }

    /// Another admin signs only what they saw: what the change loses for good
    /// too, and again once that is something else.
    @Test func whatAWaitingChangeLosesIsPartOfWhatASignatureAgreesTo() {
        var change = waiting(signed: 1, of: 2)
        let harmless = TeamRulesWords.asked(change)
        change.losses = [.init(kindId: SdkSidecarInboxKindGroup, keysId: SdkSidecarInboxKeysNobody)]
        let losing = TeamRulesWords.asked(change)
        #expect(losing != harmless)
        #expect(losing.contains { $0.contains(sidecarText("inbox_keys_nobody")) })
        change.losses = [.init(kindId: SdkSidecarInboxKindGroup, keysId: SdkSidecarInboxKeysWaiting)]
        #expect(TeamRulesWords.asked(change) != losing)
    }

    private func sign(isCompleting: Bool, missing: Int64 = 0) -> TeamRulesScreen.Sign {
        .init(
            id: 1, key: "1", stateId: SdkSidecarTeamStepConfirm, isCompleting: isCompleting,
            missingAfterCount: missing, signatureId: "", errorId: "", presenceId: ""
        )
    }

    /// Over Sign: nothing before the core has the question, and never that this
    /// one is the last where others are missing.
    @Test func whatASignatureDoesStandsOverSign() {
        #expect(TeamRulesWords.signs(nil) == nil)
        let last = TeamRulesWords.signs(sign(isCompleting: true))
        #expect(last == sidecarText("team_sign_completes"))
        let more = TeamRulesWords.signs(sign(isCompleting: false, missing: 2))
        #expect(more?.contains("2") == true)
        #expect(TeamRulesWords.signs(sign(isCompleting: false)) == nil)
    }

    /// The same change with another signature on it is read again before Sign.
    @Test func aRowThatChangedIsAskedAboutAgain() {
        #expect(TeamRulesWords.asked(waiting(signed: 1, of: 3)) == TeamRulesWords.asked(waiting(signed: 1, of: 3)))
        #expect(TeamRulesWords.asked(waiting(signed: 1, of: 3)) != TeamRulesWords.asked(waiting(signed: 2, of: 3)))
        #expect(
            TeamRulesWords.asked(waiting(signed: 1, of: 3))
                != TeamRulesWords.asked(waiting(signed: 1, of: 3, reasonId: SdkSidecarTeamChangeSuperseded))
        )
    }
}
