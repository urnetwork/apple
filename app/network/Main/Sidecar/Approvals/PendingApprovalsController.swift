//
//  PendingApprovalsController.swift
//  URnetwork
//
//  Settings > Pending approvals over the sdk's SidecarApprovalsViewController.
//

import Foundation
import URnetworkSdk

struct PendingApprovalsScreen: SidecarScreenValue {
    struct Row: SidecarRow {
        let id: String
        let version: Int64
        /// an SdkSidecarApprovalKind*, and a request's act
        let kindId: String
        let actionId: String
        let deviceName: String
        /// what it is about, in somebody's own words, whole: "" for none
        let subject: String
        let at: Date?
        /// this device takes no approval of it: it refuses it, or another of
        /// the person's devices decides it
        let isRefused: Bool
        /// nobody waits for the answer any more
        var isRetired = false
        /// answered here, and the answer has not gone out
        var isUnsent = false
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var rows = SidecarRows<Row>()
    var detail: PendingApproval?
    /// answers to teammates' tasks, which wait for the person to send them or not
    var answers: [TeamSessionsScreen.Outgoing] = []
    /// why the item that was open closed by itself, an SdkSidecarApprovalsClosed*
    var closedId = ""
    /// the decision that is out, "" for none
    var decidingId = ""
    /// what came of the last one, an SdkSidecarApprovalsOutcome*
    var outcomeId = ""
    var outcomeText = ""
    /// why the person's storage can't take one that was refused, an
    /// SdkSidecarVault* or SdkSidecarStorage* value
    var outcomeReasonId = ""
    /// why the person's check did not pass, an SdkSidecarPresenceKey*
    var outcomePresenceId = ""
    /// why this Mac was not unlocked for it, an SdkSidecarUnlock*
    var outcomeUnlockId = ""
    /// what the person can do then, SdkSidecarUnlockWay* values, the nearest
    /// first; none for what their next try answers
    var outcomeUnlockWays: [String] = []
    /// the removal to open for an alarm whose answer would have lost files, nil
    /// for none: nothing was signed yet
    var removal: OtherDevicesView.Alarm?
}

/// One item whole, as a decision signs it.
struct PendingApproval {
    /// an event of a calendar write
    struct Event: Identifiable {
        let id: Int64
        let isOn: Bool
        let operationId: String
        let title: String
        let lines: [ApprovalLine]
        let warnings: [ApprovalNote]
    }

    /// Each is empty where nothing is known.
    struct Claimed: Equatable {
        /// the name that the device gave itself
        var deviceName = ""
        /// whose it is said to be
        var memberEmail = ""
        var isMine = false
    }

    /// one of the old browser devices a cleanup removes
    struct OldDevice: Identifiable {
        let id: String
        let addedAt: Date?
    }

    /// what a decision names, so that it is of what the person read
    let version: Int64
    let key: String
    let kindId: String
    let actionId: String
    let approvalId: String
    let deviceName: String
    let deviceId: String
    let memberId: String
    /// what the request to let a device in says of it, which nobody has checked
    var claimed = Claimed()
    /// whom letting this device in lets into the Team with it, by the invitation that this device sent; nil for nobody
    var invited: TeamInvited?
    let at: Date?
    /// lines of digit groups, "" for none
    let safetyNumber: String
    /// the core's own rendering of the act, with what an agent wrote in it, ""
    /// where `meanings` and `lines` say all of it, in words that this build
    /// has: shown, never followed
    let text: String
    let useCount: Int64
    let isTemplate: Bool
    /// why this device takes no approval of it. One keeps Approve away, also one
    /// that this build has no words for
    let reasons: [ApprovalNote]
    /// what the person can do here in place of approving it, at most one
    var instead: [ApprovalNote] = []
    /// why this device can't sign its answer, an SdkSidecarPresenceKey*, so
    /// that another of the person's devices decides it; "" where this one does
    var elsewhereId = ""
    /// what an agent on this Mac asks, which its unlock approves: the code that
    /// the system's prompt shows too, "" where approving asks for no unlock
    var unlockCode = ""
    /// what approving does
    let meanings: [ApprovalNote]
    let warnings: [ApprovalNote]
    let lines: [ApprovalLine]
    /// what only support asks for
    let supportLines: [ApprovalLine]
    /// what a teammate asks for, nil for every other item
    var access: ApprovalAccess?
    /// the use of a session that a teammate asks for, nil for every other item
    var session: ApprovalSession?
    /// of a message to support, each to be seen whole before a yes; nil for
    /// every other item
    var files: ApprovalFiles?
    let events: [Event]
    let oldDevices: [OldDevice]
    let asksPresence: Bool
    /// a device is let in only once the person says they compared its number
    let asksCompare: Bool
    let isCompared: Bool
    /// this device takes an approval of it, and whether it does as it stands
    var mailSession = false
    let offersApprove: Bool
    let canApprove: Bool
    let canDeny: Bool
    let canRevoke: Bool
    /// what revoking the device does to its app, an SdkSidecarSignOutHint*
    var signOutHintId = ""
    /// The run that asked has ended, so an approval would do nothing. The
    /// request stays the same one.
    var isRetired = false

    /// All that it asks, without what the person sets on it: while this is the
    /// same it is the same request. What the device says of itself is no part
    /// of it, since the number is what is decided by.
    var asked: [String] {
        var asked = [key, kindId, actionId, text, safetyNumber]
        for note in meanings + warnings + reasons {
            asked += note.asked
        }
        for line in lines {
            asked += line.asked
        }
        for event in events {
            asked += [event.id.description, event.operationId, event.title]
            asked += event.warnings.flatMap(\.asked) + event.lines.flatMap(\.asked)
        }
        return asked + oldDevices.map(\.id) + (invited?.asked ?? []) + (access?.asked ?? []) + (session?.asked ?? [])
            + (files?.asked ?? [])
    }
}

final class PendingApprovalsController: SidecarScreenController {
    private let approvals: SdkSidecarApprovalsViewController

    /// `approvalId` is the one that the page opens at, once it is read; "" for
    /// the list. What waits no more opens nothing.
    init?(_ source: SidecarSource, approvalId: String = "") {
        guard let approvals = source.sidecar.openApprovalsViewController(source.api) else { return nil }
        self.approvals = approvals
        if !approvalId.isEmpty {
            approvals.openApproval(approvalId)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = approvals.add(PendingApprovalsChanges(changed))
        return { sub?.close() }
    }

    func start() { approvals.start() }
    func stop() { approvals.stop() }
    func close() { approvals.close() }

    func read(after held: PendingApprovalsScreen?) -> PendingApprovalsScreen? {
        sidecarRead(after: held, from: PendingApprovalsScreen(), since: approvals.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            if next.detail?.version != snapshot.detail?.version {
                next.detail = snapshot.detail.map(PendingApproval.init)
            }
            next.answers = sidecarValues(
                snapshot.answers?.len(), { snapshot.answers?.get($0) }, TeamSessionsScreen.Outgoing.init
            )
            next.closedId = snapshot.closedId
            next.decidingId = snapshot.decidingId
            next.outcomeId = snapshot.outcomeId
            next.outcomeText = snapshot.outcomeText
            next.outcomeReasonId = snapshot.outcomeReasonId
            next.outcomePresenceId = snapshot.outcomePresenceId
            next.outcomeUnlockId = snapshot.outcomeUnlockId
            next.outcomeUnlockWays = snapshot.outcomeUnlockWays.map(sidecarStrings) ?? []
            next.removal = PendingApprovalWords.removal(
                outcomeId: snapshot.outcomeId, alarmId: snapshot.outcomeAlarmId, deviceKey: snapshot.outcomeDeviceKey
            )
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map {
                    .init(
                        id: $0.key,
                        version: $0.version,
                        kindId: $0.kindId,
                        actionId: $0.actionId,
                        deviceName: $0.deviceName,
                        subject: $0.subject,
                        at: sidecarDate(millis: $0.atMillis),
                        isRefused: $0.refused || !$0.elsewhereId.isEmpty,
                        isRetired: $0.retired,
                        isUnsent: $0.answerUnsent
                    )
                }
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { approvals.refresh() }
    func loadOlder() { approvals.loadOlder() }
    func loadNewer() { approvals.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { approvals.setAtNewest(isAtNewest) }
    func open(_ key: String) { approvals.open(key) }
    func closeDetail() { approvals.closeDetail() }

    func setCompared(_ approval: PendingApproval, _ isCompared: Bool) {
        approvals.setCompared(approval.version, compared: isCompared)
    }

    func setEvent(_ event: PendingApproval.Event, isOn: Bool) {
        approvals.setEventOn(event.id, on: isOn)
    }

    /// For how many hours a teammate gets it, 0 for as asked: never more.
    func setHours(_ hours: Int64, of approval: PendingApproval) {
        approvals.setAccessHours(approval.version, hours: hours)
    }

    func approve(_ approval: PendingApproval) {
        approvals.decide(approval.version, decision: SdkSidecarDecisionApprove)
    }

    func sendForSession(_ approval: PendingApproval) {
        guard approval.mailSession, approval.canApprove else { return }
        approvals.decide(approval.version, decision: SdkSidecarDecisionMailSession)
    }

    func deny(_ approval: PendingApproval) {
        approvals.decide(approval.version, decision: SdkSidecarDecisionDeny)
    }

    func revoke(_ approval: PendingApproval) {
        approvals.decide(approval.version, decision: SdkSidecarDecisionRevoke)
    }
}

/// The controller's listener, on an sdk thread.
private final class PendingApprovalsChanges: NSObject, SdkSidecarApprovalsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func approvalsViewChanged() {
        changed()
    }
}

extension PendingApproval {
    init(_ detail: SdkSidecarApprovalDetail) {
        version = detail.version
        key = detail.key
        kindId = detail.kindId
        actionId = detail.actionId
        approvalId = detail.approvalId
        deviceName = detail.deviceName
        deviceId = detail.deviceId
        memberId = detail.memberId
        at = sidecarDate(millis: detail.atMillis)
        safetyNumber = detail.safetyNumber
        text = detail.worded ? "" : detail.text
        useCount = detail.useCount
        isTemplate = detail.template
        reasons = ApprovalNote.list(detail.reasons)
        instead = detail.instead.map { [ApprovalNote($0)] } ?? []
        elsewhereId = detail.elsewhereId
        unlockCode = detail.asksUnlock ? detail.unlockCode : ""
        meanings = ApprovalNote.list(detail.meanings)
        warnings = ApprovalNote.list(detail.warnings)
        lines = ApprovalLine.list(detail.fields)
        supportLines = ApprovalLine.list(detail.supportFields)
        access = detail.access.map(ApprovalAccess.init)
        session = detail.agent.map(ApprovalSession.init)
        files = detail.files.map(ApprovalFiles.init)
        events = sidecarValues(detail.events?.len(), { detail.events?.get($0) }) {
            Event(
                id: $0.index,
                isOn: $0.on,
                operationId: $0.operationId,
                title: $0.title,
                lines: ApprovalLine.list($0.fields),
                warnings: ApprovalNote.list($0.warnings)
            )
        }
        oldDevices = sidecarValues(detail.workers?.len(), { detail.workers?.get($0) }) {
            OldDevice(
                id: $0.deviceId,
                addedAt: sidecarDate(millis: $0.admittedAtMillis)
            )
        }
        claimed = Claimed(
            deviceName: detail.claimedDeviceName, memberEmail: detail.claimedMemberEmail, isMine: detail.claimedMemberMine
        )
        if detail.invited {
            invited = TeamInvited(email: detail.invitedEmail, roleId: detail.givesRoleId, isInTeam: detail.inTeam)
        }
        asksPresence = detail.asksPresence
        asksCompare = detail.asksCompare
        isCompared = detail.compared
        mailSession = detail.mailSession
        offersApprove = detail.offersApprove && reasons.isEmpty
        canApprove = detail.canApprove && reasons.isEmpty
        canDeny = detail.canDeny
        canRevoke = detail.canRevoke
        signOutHintId = detail.signOutHintId
        isRetired = detail.retired
    }

    /// What a run asks, as its transcript has it: shown, never decided from
    /// there.
    init(_ approval: SdkSidecarThreadApprovalView) {
        version = 0
        key = approval.approvalId
        kindId = SdkSidecarApprovalKindRequest
        actionId = approval.approvalKind
        approvalId = approval.approvalId
        deviceName = ""
        deviceId = ""
        memberId = ""
        at = nil
        safetyNumber = ""
        text = approval.worded ? "" : approval.text
        useCount = approval.useCount
        isTemplate = approval.template
        reasons = ApprovalNote.list(approval.reasons)
        meanings = ApprovalNote.list(approval.meanings)
        warnings = ApprovalNote.list(approval.warnings)
        lines = ApprovalLine.list(approval.fields)
        supportLines = ApprovalLine.list(approval.supportFields)
        events = []
        oldDevices = []
        asksPresence = false
        asksCompare = false
        isCompared = false
        offersApprove = false
        canApprove = false
        canDeny = false
        canRevoke = false
    }
}
