//
//  TeamRulesController.swift
//  URnetwork
//
//  The Team's access rules (DESIGN-UI TM7), as the sdk's controller has them
//  (sidecar_team_rules_view_controller.go): the rules, the check, the switch
//  for people's own Bot sessions with the change it makes, and the admins'
//  changes that wait for another admin.
//

import Foundation
import URnetworkSdk

struct TeamRulesScreen: SidecarScreenValue {
    /// A role, a group, a tag or a device to choose.
    struct Choice: Identifiable, Equatable {
        let id: String
        /// SdkSidecarTeamAccessBuiltIn, SdkSidecarTeamAccessGroup,
        /// SdkSidecarTeamAccessTag or SdkSidecarTeamAccessDevice
        let kindId: String
        /// a built-in role's SdkSidecarTeamRole*, else ""
        let roleId: String
        /// "" for a device without one
        let name: String
        /// a device's: whose it is, and its address, "" where not known
        let email: String
        let address: String
    }

    /// The first of what can be chosen, by what was typed.
    struct Choices {
        var query = ""
        var choices: [Choice] = []
        var hasMore = false
    }

    /// "Can asker reach the port of host?"
    struct Check {
        var asker: Choice?
        var host: Choice?
        var protocolId = SdkSidecarTeamAccessTcp
        /// nil until one was chosen
        var port: Int64?
        var canCheck = false
        /// an SdkSidecarTeamAccessCheck*
        var stateId = SdkSidecarTeamAccessCheckEdit
        var answer: Answer?
        var askers = Choices()
        var hosts = Choices()
    }

    /// Of a check that was answered.
    struct Answer {
        /// SdkSidecarTeamAccessAllowed, SdkSidecarTeamAccessDenied or
        /// SdkSidecarTeamAccessUnknown
        let id: String
        let reasonId: String
        /// the reason is the host's, else the asker's
        let isOfHost: Bool
        /// what it stands on, nil for none
        let rule: TeamRule?
        /// it stands on what somebody approved, and on no rule
        let isGranted: Bool
        /// when the policy it was given by was signed
        let signedAt: Date?
    }

    /// The switch for people's own Bot sessions.
    struct OwnSessions {
        /// an SdkSidecarTeamOwnSessions*, "" where it isn't known
        let stateId: String
        /// why it can't be changed here, "" where it can
        let reasonId: String
    }

    /// A person or a device, as a change names them.
    struct Subject {
        let memberId: String
        let email: String
        let isMe: Bool
        let deviceId: String
        let deviceName: String
        /// signed with a recovery key, which is no device's
        let isRecovery: Bool
    }

    /// Settings that a save leaves out, and who signed them.
    struct LeftOut {
        let recordId: String
        let signer: Subject?
    }

    /// A change of the rules, shown whole before it is saved.
    struct Change {
        let id: Int64
        /// an SdkSidecarTeamRulesOwnSessions*
        let changeId: String
        /// an SdkSidecarTeamRulesStep*
        let stateId: String
        /// the rules as the policy writes them
        let added: [String]
        let removed: [String]
        let leftOut: [LeftOut]
        let errorId: String
    }

    struct RoleChange {
        let person: Subject?
        /// SdkSidecarTeamRole*
        let before: String
        let after: String
    }

    /// An admins' change that waits for another admin.
    struct Waiting: Identifiable {
        let id: String
        /// an SdkSidecarTeamChange*
        let changeId: String
        /// whom or what it is about, nil for a change of the admins' roles
        let subject: Subject?
        /// a new person's role, and a new device's tags
        let roleId: String
        let tags: [String]
        let isCompromised: Bool
        let roles: [RoleChange]
        /// how many admins a change takes, nil where that stays
        let needed: (before: Int64, after: Int64)?
        let signers: [Subject]
        let signedCount: Int64
        let neededCount: Int64
        let endsAt: Date?
        let waitsForTime: Bool
        /// why this person can't sign it here, "" where they can
        let reasonId: String
    }

    /// This person's signature on one of them.
    struct Sign {
        let id: Int64
        /// the change's
        let key: String
        /// an SdkSidecarTeamStep*
        let stateId: String
        /// no other signature is missing with this one
        let isCompleting: Bool
        /// how it went, an SdkSidecarTeamSignature*
        let signatureId: String
        let errorId: String
        let presenceId: String

        var isSending: Bool { stateId == SdkSidecarTeamStepSending }
        var isDone: Bool { stateId == SdkSidecarTeamStepDone }
        var isFailed: Bool { stateId == SdkSidecarTeamStepFailed }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// when the policy shown was signed
    var signedAt: Date?
    /// somebody wrote the policy, else it is the one every Team starts with
    var hasPolicy = false
    var ownSessions: OwnSessions?
    var change: Change?
    var check = Check()
    var query = ""
    /// whose rules alone are listed, nil for all
    var role: Choice?
    /// they were asked for, and the policy has that role no more
    var isRoleGone = false
    var rules = SidecarRows<TeamRule>()
    var waiting: [Waiting] = []
    var sign: Sign?
    /// of how many admins a change takes how many
    var neededCount: Int64 = 0
    var adminCount: Int64 = 0
}

final class TeamRulesController: SidecarScreenController {
    private let rules: SdkSidecarTeamRulesViewController
    /// whose rules the list was asked for, "" for all
    private var roleKey: String

    /// Opens with the rules of `roleKey` alone, "" for all.
    init?(_ source: SidecarSource, roleKey: String) {
        guard let rules = source.sidecar.openTeamRulesViewController(source.api) else { return nil }
        self.rules = rules
        self.roleKey = roleKey
        if !roleKey.isEmpty {
            rules.setRole(roleKey)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = rules.add(TeamRulesChanges(changed))
        return { sub?.close() }
    }

    func start() { rules.start() }
    func stop() { rules.stop() }
    func close() { rules.close() }

    func read(after held: TeamRulesScreen?) -> TeamRulesScreen? {
        sidecarRead(after: held, from: TeamRulesScreen(), since: rules.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.signedAt = sidecarDate(millis: snapshot.asOfMillis)
            next.hasPolicy = snapshot.hasPolicy
            next.ownSessions = snapshot.ownSessions.map { .init(stateId: $0.stateId, reasonId: $0.editReasonId) }
            next.change = snapshot.change.map(Self.change)
            next.check = snapshot.check.map(Self.check) ?? .init()
            next.query = snapshot.query
            next.role = snapshot.role.map(Self.choice)
            next.isRoleGone = !self.roleKey.isEmpty && next.role == nil && next.shown.body == .content
            next.waiting = sidecarValues(snapshot.waiting?.len(), { snapshot.waiting?.get($0) }, Self.waiting)
            next.sign = snapshot.sign.map {
                .init(
                    id: $0.id_, key: $0.key, stateId: $0.stateId, isCompleting: $0.completes,
                    signatureId: $0.signatureId, errorId: $0.errorId, presenceId: $0.presenceId
                )
            }
            next.neededCount = snapshot.neededCount
            next.adminCount = snapshot.adminCount
            return next.rules.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(TeamRule.init)
            }
        }
    }

    private static func choice(_ choice: SdkSidecarTeamAccessChoice) -> TeamRulesScreen.Choice {
        .init(
            id: choice.key, kindId: choice.kindId, roleId: choice.roleId, name: choice.name,
            email: choice.email, address: choice.address
        )
    }

    private static func check(_ check: SdkSidecarTeamAccessCheck) -> TeamRulesScreen.Check {
        .init(
            asker: check.asker.map(choice),
            host: check.host.map(choice),
            protocolId: check.protocolId,
            port: check.port == 0 ? nil : check.port,
            canCheck: check.canCheck,
            stateId: check.stateId,
            answer: check.stateId == SdkSidecarTeamAccessCheckDone
                ? .init(
                    id: check.answerId,
                    reasonId: check.reasonId,
                    isOfHost: check.ofHost,
                    rule: check.rule.map(TeamRule.init),
                    isGranted: check.granted,
                    signedAt: sidecarDate(millis: check.asOfMillis)
                )
                : nil,
            askers: choices(check.askers, query: check.askerQuery, hasMore: check.moreAskers),
            hosts: choices(check.hosts, query: check.hostQuery, hasMore: check.moreHosts)
        )
    }

    private static func choices(
        _ list: SdkSidecarTeamAccessChoiceList?, query: String, hasMore: Bool
    ) -> TeamRulesScreen.Choices {
        .init(query: query, choices: sidecarValues(list?.len(), { list?.get($0) }, choice), hasMore: hasMore)
    }

    private static func subject(_ subject: SdkSidecarTeamAccessSubject) -> TeamRulesScreen.Subject {
        .init(
            memberId: subject.memberId, email: subject.email, isMe: subject.me,
            deviceId: subject.deviceId, deviceName: subject.deviceName, isRecovery: subject.recovery
        )
    }

    private static func change(_ change: SdkSidecarTeamRulesChange) -> TeamRulesScreen.Change {
        .init(
            id: change.id_,
            changeId: change.changeId,
            stateId: change.stateId,
            added: change.added.map(sidecarStrings) ?? [],
            removed: change.removed.map(sidecarStrings) ?? [],
            leftOut: sidecarValues(change.leftOut?.len(), { change.leftOut?.get($0) }) {
                .init(recordId: $0.recordId, signer: $0.signer.map(subject))
            },
            errorId: change.errorId
        )
    }

    private static func waiting(_ change: SdkSidecarTeamAccessChange) -> TeamRulesScreen.Waiting {
        .init(
            id: change.key,
            changeId: change.changeId,
            subject: change.subject.map(subject),
            roleId: change.roleId,
            tags: change.tags.map(sidecarStrings) ?? [],
            isCompromised: change.compromised,
            roles: sidecarValues(change.roles?.len(), { change.roles?.get($0) }) {
                .init(person: $0.person.map(subject), before: $0.beforeRoleId, after: $0.afterRoleId)
            },
            needed: change.neededBefore == change.neededAfter ? nil : (change.neededBefore, change.neededAfter),
            signers: sidecarValues(change.signers?.len(), { change.signers?.get($0) }, subject),
            signedCount: change.signedCount,
            neededCount: change.neededCount,
            endsAt: sidecarDate(millis: change.endsMillis),
            waitsForTime: change.recoveryWait,
            reasonId: change.reasonId
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { rules.refresh() }
    func loadOlder() { rules.loadOlder() }
    func search(_ query: String) { rules.setQuery(query) }
    /// nil for every role's
    func list(rulesOf role: TeamRulesScreen.Choice?) {
        roleKey = role?.id ?? ""
        rules.setRole(roleKey)
    }

    func choose(asker: TeamRulesScreen.Choice) { rules.setAsker(asker.id) }
    func choose(host: TeamRulesScreen.Choice) { rules.setHost(host.id) }
    func choose(protocolId: String) { rules.setProtocol(protocolId) }
    /// nil for none
    func choose(port: Int64?) { rules.setPort(port ?? 0) }
    func search(askers query: String) { rules.setAskerQuery(query) }
    func search(hosts query: String) { rules.setHostQuery(query) }
    func check() { rules.check() }

    /// Works out what it changes, and shows that to be confirmed.
    func askOwnSessions(isOn: Bool) { rules.openOwnSessions(isOn) }
    func confirm(_ change: TeamRulesScreen.Change) { rules.confirmChange(change.id) }
    func close(_ change: TeamRulesScreen.Change) { rules.closeChange(change.id) }

    /// Holds what the change says now: a signature is for that alone.
    func askSign(_ change: TeamRulesScreen.Waiting) { rules.openSign(change.id) }
    func confirm(_ sign: TeamRulesScreen.Sign) { rules.confirmSign(sign.id) }
    func close(_ sign: TeamRulesScreen.Sign) { rules.cancelSign(sign.id) }
}

/// The controller's listener, on an sdk thread.
private final class TeamRulesChanges: NSObject, SdkSidecarTeamRulesViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamRulesChanged() {
        changed()
    }
}
