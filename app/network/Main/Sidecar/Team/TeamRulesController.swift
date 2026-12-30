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

    /// The switch for approving with a computer's own unlock.
    struct ComputerUnlock {
        /// an SdkSidecarTeamUnlock*, "" where it isn't known
        let stateId: String
        /// why it can't be changed here, "" where it can
        let reasonId: String
        /// how many rules say otherwise than the switch, which leaves them alone
        let ruleCount: Int64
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
    /// Settings of the Team that somebody else changed.
    struct LeftOut {
        let recordId: String
        let signer: Subject?
    }

    /// One rule or person that a change adds, changes, moves or takes out.
    struct Item {
        /// an SdkSidecarTeamRulesMark*
        let markId: String
        /// as the policy writes it, "" where there is none
        let before: String
        let after: String
        /// a group's name, or a tag's, and whose address
        let group: String
        let email: String
        /// of a role: the group at the sign-in provider that it follows, or followed
        /// where the change takes it out, "" for none
        var followsGroup = ""
    }

    /// People and devices that gain or lose the same.
    struct Effect {
        /// an SdkSidecarTeamRulesEffect*
        let kindId: String
        /// the first of them, and how many there are
        let who: [Subject]
        let whoCount: Int64
        let to: [Subject]
        let toCount: Int64
        /// what it is about where that is no device
        let what: TeamRulePart?
        let ways: [String]
        /// none for every port
        let ports: [String]
    }

    /// Rules that this device took over after it was offline for long, without
    /// having checked every change since (TM7).
    struct Taken {
        let key: String
        let moreCount: Int64
        /// nil for not known
        let beforeAt: Date?
        let takenAt: Date?
        /// nil for not known
        let signer: Subject?
        /// false where it can't be told whether they allow more
        let isCompared: Bool
        let gains: [Effect]
        let moreGainCount: Int64
        /// an SdkSidecarTeamRulesTaken*, "" before anything
        let stepId: String
    }

    /// What to think of twice.
    struct Warning {
        /// an SdkSidecarTeamRulesWarn*
        let id: String
        /// it needs a yes of its own
        let isHard: Bool
        let subjects: [Subject]
        let subjectCount: Int64
        let parts: [TeamRulePart]
    }

    /// A test of the policy that it would fail.
    struct FailedTest: Identifiable {
        let id: String
        let asker: TeamRulePart?
        /// a resource#action, "" for a test that can't run at all
        let check: String
        let wantsAllowed: Bool
        /// this device can't tell, and another may
        let isUnknown: Bool
    }

    /// Somebody whom the policy names for the first time.
    struct Named {
        let email: String
        let roleId: String
        let deviceCount: Int64
    }

    /// What a save that changes a role does to the addresses of the Team's
    /// devices.
    struct AddressMoves {
        /// an SdkSidecarTeamAddresses*
        let stateId: String
        /// the first devices to update before any address moves, and whether
        /// there are more
        var updates: [Subject] = []
        var hasMoreUpdates = false
        /// the first devices whose address lies elsewhere by the changed roles,
        /// and how many there are
        var moves: [AddressMove] = []
        var moveCount: Int64 = 0
    }

    struct AddressMove {
        let device: Subject?
        /// the one that it leaves
        let address: String
        /// whose range it belongs in: SdkSidecarTeamRole* or an own role's name,
        /// both "" for a device that belongs in no role's
        let roleId: String
        let roleName: String
        let range: String
        /// it keeps its address for now
        let isWaiting: Bool
    }

    /// A change of the rules, shown whole before it is saved.
    /// A repo whose readers a change moves.
    struct Repo: Identifiable {
        let id: String
        let addedCount: Int64
        let removedCount: Int64
    }

    struct Change {
        let id: Int64
        /// an SdkSidecarTeamRulesOwnSessions* or Unlock*,
        /// SdkSidecarTeamRulesEdits, SdkSidecarTeamRulesPeople or
        /// SdkSidecarTeamRulesStart
        let changeId: String
        /// an SdkSidecarTeamRulesStep*
        let stateId: String
        /// the rules as the policy writes them
        let added: [String]
        let removed: [String]
        /// what others changed that the save drops
        let leftOut: [LeftOut]
        /// and what of it, not in force yet, comes in force with the save
        var pending: [LeftOut] = []
        let errorId: String
        var presenceId = ""

        // of the person's own edits
        var items: [Item] = []
        var gains: [Effect] = []
        var loses: [Effect] = []
        /// how many more there are than those
        var moreEffectCount: Int64 = 0
        var warnings: [Warning] = []
        var needsUnderstood = false
        var isUnderstood = false
        var canConfirm = false
        var people: [Named] = []
        /// how many repos other devices may read afterwards
        var repoCount: Int64 = 0
        /// the first of them
        var repos: [Repo] = []
        /// what an SSH rule names and lets nobody into
        var closedEnclaves: [TeamRulePart] = []
        /// nil where it changes no role
        var addresses: AddressMoves?
        /// why it can't be saved as it is
        var problems: [TeamRuleProblem] = []
        var failed: [FailedTest] = []
        var departed: [String] = []

        /// It has a page of its own; a switch asks in a sheet.
        var isOfDraft: Bool {
            [SdkSidecarTeamRulesEdits, SdkSidecarTeamRulesPeople, SdkSidecarTeamRulesStart].contains(changeId)
        }
    }

    struct RoleChange {
        let person: Subject?
        /// SdkSidecarTeamRole*
        let before: String
        let after: String
        /// their devices' names, and SdkSidecarTeamAddressUnconfirmed where the
        /// server doesn't confirm the address
        let devices: [String]
        let addressId: String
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
        var isCompromised: Bool
        /// of a recovery code: the person has one now, which it takes the place of
        var isReplacing = false
        let roles: [RoleChange]
        /// what a role of the Team's own may do before and after, what people
        /// gain and lose by it, and what it is called, "" where the policy has
        /// no such role
        let rightsBefore: [String]
        let rightsAfter: [String]
        let rights: [TeamOwnRoleScreen.Move]
        let roleName: String
        /// of a role that follows a group: whether it does from then on, and
        /// which, as the provider calls it
        var isFollowing = false
        var followGroup = ""
        /// what everyone may lose for good with it, as this device sees it. Who
        /// proposed the change said yes to that
        var losses: [InboxKeysLoss] = []
        /// how many admins a change takes, nil where that stays
        let needed: (before: Int64, after: Int64)?
        let signers: [Subject]
        let signedCount: Int64
        let neededCount: Int64
        /// with this person's own signature counted, no Owner has signed yet, and
        /// one has to
        let needsOwner: Bool
        let endsAt: Date?
        let waitsForTime: Bool
        /// it lets an Owner back in with their recovery code, which no admin stops
        var isOwnersRecovery = false
        /// why this person can't sign it here, "" where they can
        let reasonId: String
        /// of an enclave, which is `subject`'s: until when it is let in, and its
        /// key's SHA-256 in hex, "" for none
        var enclaveEndsAt: Date?
        var enclaveKey = ""

        var isEnclave: Bool { changeId == SdkSidecarTeamChangeEnclaveAdmit }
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
        /// how many it still takes after this one
        let missingAfterCount: Int64
        /// of a role that is to follow a group
        var losing = TeamGroupRolesScreen.Losing()
        /// how it went, an SdkSidecarTeamSignature*
        let signatureId: String
        let errorId: String
        let presenceId: String

        /// the provider's groups are read first: nothing can be signed meanwhile
        var isChecking: Bool { stateId == SdkSidecarTeamStepChecking }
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
    /// nil for none, and for a person who may not change the rules
    var taken: Taken?
    var ownSessions: OwnSessions?
    var computerUnlock: ComputerUnlock?
    var change: Change?
    /// why the rules can't be changed here, "" where they can
    var editReasonId = SdkSidecarViewNotBuilt
    var draft = TeamRulesDraft()
    /// the rule that is open to be made or changed
    var editor: TeamRuleEditor?
    /// a rule of the draft's own that the person took back: its page goes with it
    var droppedRuleId: String?
    /// who saved the policy, nil where that isn't known
    var savedBy: Subject?
    /// parts of the policy that no page draws, by their keys, and its tests
    var keptKeys: [String] = []
    var testCount: Int64 = 0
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

extension TeamRulesScreen {
    /// How the list calls a rule, nil for one that isn't in it.
    func title(ofRule id: String) -> String? {
        rules.rows.first { $0.id == id }?.title
    }
}

extension TeamRulesScreen.Choice {
    init(_ choice: SdkSidecarTeamAccessChoice) {
        self.init(
            id: choice.key, kindId: choice.kindId, roleId: choice.roleId, name: choice.name,
            email: choice.email, address: choice.address
        )
    }

    static func list(_ choices: SdkSidecarTeamAccessChoiceList?) -> [Self] {
        sidecarValues(choices?.len(), { choices?.get($0) }) { Self($0) }
    }
}

final class TeamRulesController: SidecarScreenController, TeamRulesDrafting {
    private let rules: SdkSidecarTeamRulesViewController

    // the page's acts are on the main thread, and the reads aren't
    private let lock = NSLock()
    /// whose rules the list was asked for, "" for all
    private var roleKey: String
    /// the review that is shown, and whether a rule is open, for Back from them
    private var reviewId: Int64?
    private var isEditing = false
    private var droppedRuleId: String?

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
        let (roleKey, droppedRuleId) = lock.withLock { (self.roleKey, self.droppedRuleId) }
        let screen = sidecarRead(
            after: held, from: TeamRulesScreen(), since: rules.getSnapshotSince
        ) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.signedAt = sidecarDate(millis: snapshot.asOfMillis)
            next.hasPolicy = snapshot.hasPolicy
            next.taken = snapshot.taken.map(Self.taken)
            next.ownSessions = snapshot.ownSessions.map { .init(stateId: $0.stateId, reasonId: $0.editReasonId) }
            next.computerUnlock = snapshot.computerUnlock.map {
                .init(stateId: $0.stateId, reasonId: $0.editReasonId, ruleCount: $0.ruleCount)
            }
            next.change = snapshot.change.map(Self.change)
            next.editReasonId = snapshot.editReasonId
            next.draft = TeamRulesDraft(snapshot.draft)
            next.editor = snapshot.editor.map(TeamRuleEditor.init)
            next.droppedRuleId = droppedRuleId
            next.savedBy = snapshot.savedBy.map(Self.subject)
            next.keptKeys = snapshot.keptKeys.map(sidecarStrings) ?? []
            next.testCount = snapshot.testCount
            next.check = snapshot.check.map(Self.check) ?? .init()
            next.query = snapshot.query
            next.role = snapshot.role.map(Self.choice)
            next.isRoleGone = !roleKey.isEmpty && next.role == nil && next.shown.body == .content
            next.waiting = sidecarValues(snapshot.waiting?.len(), { snapshot.waiting?.get($0) }, Self.waiting)
            next.sign = snapshot.sign.map {
                .init(
                    id: $0.id_, key: $0.key, stateId: $0.stateId, isCompleting: $0.completes,
                    missingAfterCount: $0.missingAfter,
                    losing: .init(people: TeamGroupRolesController.people($0.losing), isBySignIn: $0.bySignIn),
                    signatureId: $0.signatureId, errorId: $0.errorId, presenceId: $0.presenceId
                )
            }
            next.neededCount = snapshot.neededCount
            next.adminCount = snapshot.adminCount
            return next.rules.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(TeamRule.init)
            }
        }
        lock.withLock {
            reviewId = screen?.change.flatMap { $0.isOfDraft ? $0.id : nil }
            isEditing = screen?.editor != nil
        }
        return screen
    }

    private static func choice(_ choice: SdkSidecarTeamAccessChoice) -> TeamRulesScreen.Choice {
        TeamRulesScreen.Choice(choice)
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

    private static func records(_ list: SdkSidecarTeamLeftOutList?) -> [TeamRulesScreen.LeftOut] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            .init(recordId: $0.recordId, signer: $0.signer.map(subject))
        }
    }

    private static func taken(_ taken: SdkSidecarTeamRulesTaken) -> TeamRulesScreen.Taken {
        .init(
            key: taken.key, moreCount: taken.moreCount, beforeAt: sidecarDate(millis: taken.beforeMillis),
            takenAt: sidecarDate(millis: taken.takenMillis), signer: taken.signedBy.map(subject),
            isCompared: taken.compared, gains: effects(taken.gains), moreGainCount: taken.moreGainCount,
            stepId: taken.stepId
        )
    }

    /// A group's page has the same.
    static func change(_ change: SdkSidecarTeamRulesChange) -> TeamRulesScreen.Change {
        // each by itself: the compiler gives up on all of it at once
        let items: [TeamRulesScreen.Item] = sidecarValues(change.items?.len(), { change.items?.get($0) }) {
            .init(
                markId: $0.markId, before: $0.before, after: $0.after, group: $0.group, email: $0.email,
                followsGroup: $0.followsGroup
            )
        }
        let people: [TeamRulesScreen.Named] = sidecarValues(change.people?.len(), { change.people?.get($0) }) {
            .init(email: $0.email, roleId: $0.roleId, deviceCount: $0.deviceCount)
        }
        let problems: [TeamRuleProblem] = sidecarValues(
            change.problems?.len(), { change.problems?.get($0) }, TeamRuleProblem.init
        )
        let failed: [TeamRulesScreen.FailedTest] = sidecarValues(
            change.failed?.len(), { change.failed?.get($0) }
        ) {
            .init(
                id: $0.key, asker: $0.asker.map(TeamRulePart.init), check: $0.check,
                wantsAllowed: $0.wantsAllowed, isUnknown: $0.unknown
            )
        }
        let repos: [TeamRulesScreen.Repo] = sidecarValues(change.repos?.len(), { change.repos?.get($0) }) {
            .init(id: $0.repoId, addedCount: $0.addedCount, removedCount: $0.removedCount)
        }
        return .init(
            id: change.id_,
            changeId: change.changeId,
            stateId: change.stateId,
            added: change.added.map(sidecarStrings) ?? [],
            removed: change.removed.map(sidecarStrings) ?? [],
            leftOut: records(change.leftOut),
            pending: records(change.pending),
            errorId: change.errorId,
            presenceId: change.presenceId,
            items: items,
            gains: effects(change.gains),
            loses: effects(change.loses),
            moreEffectCount: change.moreEffectCount,
            warnings: warnings(change.warnings),
            needsUnderstood: change.needsUnderstood,
            isUnderstood: change.understood,
            canConfirm: change.canConfirm,
            people: people,
            repoCount: change.repoCount,
            repos: repos,
            closedEnclaves: TeamRulePart.all(change.closedEnclaves),
            addresses: change.addresses.map(addresses),
            problems: problems,
            failed: failed,
            departed: change.departed.map(sidecarStrings) ?? []
        )
    }

    /// The sheet of a role that follows a group has the same.
    static func warnings(_ list: SdkSidecarTeamRulesWarningList?) -> [TeamRulesScreen.Warning] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            .init(
                id: $0.warningId, isHard: $0.hard, subjects: subjects($0.subjects),
                subjectCount: $0.subjectCount, parts: TeamRulePart.all($0.parts)
            )
        }
    }

    private static func effects(_ list: SdkSidecarTeamRulesEffectList?) -> [TeamRulesScreen.Effect] {
        sidecarValues(list?.len(), { list?.get($0) }) { effect in
            .init(
                kindId: effect.kindId, who: subjects(effect.who), whoCount: effect.whoCount,
                to: subjects(effect.to), toCount: effect.toCount, what: effect.what.map(TeamRulePart.init),
                ways: effect.ways.map(sidecarStrings) ?? [], ports: effect.ports.map(sidecarStrings) ?? []
            )
        }
    }

    /// Of a person's devices, those that have one.
    static func addresses(_ addresses: SdkSidecarTeamAddressMoves) -> TeamRulesScreen.AddressMoves {
        .init(
            stateId: addresses.stateId,
            updates: subjects(addresses.updates),
            hasMoreUpdates: addresses.moreUpdates,
            moves: sidecarValues(addresses.moves?.len(), { addresses.moves?.get($0) }) {
                .init(
                    device: $0.device.map(subject), address: $0.address, roleId: $0.roleId, roleName: $0.role,
                    range: $0.range, isWaiting: $0.waits
                )
            },
            moveCount: addresses.moveCount
        )
    }

    static func names(_ devices: SdkSidecarTeamAccessSubjectList?) -> [String] {
        subjects(devices).map(\.deviceName).filter { !$0.isEmpty }
    }

    static func subjects(_ list: SdkSidecarTeamAccessSubjectList?) -> [TeamRulesScreen.Subject] {
        sidecarValues(list?.len(), { list?.get($0) }, subject)
    }

    static func waiting(_ change: SdkSidecarTeamAccessChange) -> TeamRulesScreen.Waiting {
        .init(
            id: change.key,
            changeId: change.changeId,
            subject: change.subject.map(subject),
            roleId: change.roleId,
            tags: change.tags.map(sidecarStrings) ?? [],
            isCompromised: change.compromised,
            isReplacing: change.replaces,
            roles: sidecarValues(change.roles?.len(), { change.roles?.get($0) }) {
                .init(
                    person: $0.person.map(subject), before: $0.beforeRoleId, after: $0.afterRoleId,
                    devices: names($0.devices), addressId: $0.addressId
                )
            },
            rightsBefore: change.rightsBefore.map(sidecarStrings) ?? [],
            rightsAfter: change.rightsAfter.map(sidecarStrings) ?? [],
            rights: TeamOwnRoleController.moves(change.people),
            roleName: change.roleName,
            isFollowing: change.follows,
            followGroup: change.followGroup,
            losses: InboxKeysLoss.all(change.inboxKeys),
            needed: change.neededBefore == change.neededAfter ? nil : (change.neededBefore, change.neededAfter),
            signers: sidecarValues(change.signers?.len(), { change.signers?.get($0) }, subject),
            signedCount: change.signedCount,
            neededCount: change.neededCount,
            needsOwner: change.needsOwner,
            endsAt: sidecarDate(millis: change.endsMillis),
            waitsForTime: change.recoveryWait,
            isOwnersRecovery: change.recoveryOwner,
            reasonId: change.reasonId,
            enclaveEndsAt: sidecarDate(millis: change.enclaveEndsMillis),
            enclaveKey: change.enclaveKeySha256
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { rules.refresh() }
    func seeRulesTaken(_ taken: TeamRulesScreen.Taken) { rules.seeRulesTaken(taken.key) }
    func loadOlder() { rules.loadOlder() }
    func search(_ query: String) { rules.setQuery(query) }
    /// nil for every role's
    func list(rulesOf role: TeamRulesScreen.Choice?) {
        let roleKey = role?.id ?? ""
        lock.withLock { self.roleKey = roleKey }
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
    func askComputerUnlock(isOn: Bool) { rules.openComputerUnlock(isOn) }
    func confirm(_ change: TeamRulesScreen.Change) { rules.confirmChange(change.id) }
    func close(_ change: TeamRulesScreen.Change) { rules.closeChange(change.id) }

    // MARK: the draft. Nothing of it is signed or sent before Save

    /// SdkSidecarTeamAccessRuleGrant or SdkSidecarTeamAccessRuleRequest
    func newRule(kindId: String) { rules.addRule(kindId) }
    func edit(_ rule: TeamRule) { rules.editRule(rule.id) }
    func remove(_ rule: TeamRule) {
        drop(rule)
        rules.removeRule(rule.id)
    }
    /// Takes back whatever the draft does to it.
    func undo(_ rule: TeamRule) {
        drop(rule)
        rules.undoRule(rule.id)
    }
    /// The person's version of a rule that somebody else changed becomes one of
    /// its own.
    func keepAsNew(_ rule: TeamRule) {
        lock.withLock { droppedRuleId = rule.id }
        rules.keepConflict(rule.id)
    }
    func moveUp(_ rule: TeamRule) { rules.moveRuleUp(rule.id) }
    func moveDown(_ rule: TeamRule) { rules.moveRuleDown(rule.id) }

    /// One that only the draft has is gone with it, and so is a conflict.
    private func drop(_ rule: TeamRule) {
        if [SdkSidecarTeamRulesMarkAdded, SdkSidecarTeamRulesMarkConflict].contains(rule.markId) {
            lock.withLock { droppedRuleId = rule.id }
        }
    }

    func startPolicy() { rules.startPolicy() }
    func discardDraft() { rules.discardDraft() }
    func review() { rules.review() }
    func understand(_ change: TeamRulesScreen.Change, isUnderstood: Bool) {
        rules.setChangeUnderstood(change.id, understood: isUnderstood)
    }
    func removeTest(_ id: String, from change: TeamRulesScreen.Change) { rules.removeCheck(change.id, key: id) }
    func dropDeparted(from change: TeamRulesScreen.Change) { rules.dropDeparted(change.id) }

    // MARK: the rule that is open

    func name(rule name: String) { rules.setRuleName(name) }
    func note(rule note: String) { rules.setRuleNote(note) }
    /// One of what is offered, or what the person wrote.
    func add(_ text: String, to field: TeamRuleField) { rules.addRulePart(field.fieldId, text: text) }
    func remove(_ part: TeamRulePart, from field: TeamRuleField) { rules.removeRulePart(field.fieldId, text: part.id) }
    func allow(_ way: TeamRuleEditor.Way, isOn: Bool) { rules.setRuleWay(way.id, on: isOn) }
    func allow(atMost millis: Int64) { rules.setRuleMaxDuration(millis) }
    func need(approvals count: Int64) { rules.setRuleApproverCount(count) }
    /// nil for never
    func end(rule date: Date?) { rules.setRuleExpires(date.map { Int64($0.timeIntervalSince1970 * 1000) } ?? 0) }
    func offer(for field: TeamRuleField, query: String) { rules.setRuleChoices(field.fieldId, query: query) }
    func offerNothing() { rules.setRuleChoices("", query: "") }
    /// Into the draft.
    func keepRule() { rules.keepRule() }
    /// Forgets what was changed in it.
    func closeRule() { rules.closeRule() }

    /// Back from the review, or from a new rule.
    func closeOpen() {
        let (reviewId, isEditing) = lock.withLock { (self.reviewId, self.isEditing) }
        if let reviewId {
            rules.closeChange(reviewId)
        }
        if isEditing {
            rules.closeRule()
        }
    }

    // MARK: an admins' change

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
