//
//  TeamWaitingController.swift
//  URnetwork
//
//  The devices that wait to be let in, and the request of the one the person
//  opened (DESIGN-UI TM3), as the sdk's controller has them
//  (sidecar_team_waiting_view_controller.go).
//

import Foundation
import URnetworkSdk

/// Whom letting a device in lets into the Team with it: the person whose
/// invitation this device sent, never one whom the request only names.
struct TeamInvited: Equatable {
    /// as the inviting person typed it
    let email: String
    /// what they are in the Team then, an SdkSidecarTeamRole*
    let roleId: String
    /// they are in it already
    let isInTeam: Bool

    /// What a yes to the device says of them.
    var asked: [String] { [email, roleId, "\(isInTeam)"] }
}

struct TeamWaitingScreen: SidecarScreenValue {
    struct Device: SidecarRow {
        /// its request's
        let id: String
        let version: Int64
        let memberId: String
        /// "" for not known
        let memberEmail: String
        /// it would be the person's own, and not a colleague's
        let isMine: Bool
        let raisedAt: Date?
        let signatureCount: Int64
        /// 0 where one is enough
        let signaturesNeeded: Int64
        /// "" where the person may approve it
        let reasonId: String
        let isBrowser: Bool
        /// the first device of a person this device invited, nil for any other
        var invited: TeamInvited?
    }

    struct Request: Identifiable {
        /// another one once the device changed: what is drawn is what an act
        /// names
        let id: Int64
        let device: Device
        /// 12 groups of 5 digits, none where no number is known
        let safetyNumber: [String]
        /// what a browser can do once it is let in, "" for every other device: its
        /// id for approval_note_<id>, and the core's English
        let browserNoteId: String
        let browserNoteText: String
        /// the browsers that a yes signs out as well, of the same person
        var signsOut = SignsOut()
        /// false until the page has said that it shows what stands above
        let canApprove: Bool
        /// what the device can read then, an SdkSidecarTeamDeviceReads*, "" for
        /// a colleague's
        let readsId: String
        /// an SdkSidecarTeamStep*
        let stateId: String
        let refusal: TeamRefusal?
        /// the person may refuse it: it leaves the list and gets no access
        var canRefuse = false
        /// what is on its way, or failed, is the refusal and not the approval
        var isRefusing = false
        /// The number was another one before the person was asked whether to
        /// refuse it, which the step no longer says then.
        var wasMismatch = false

        struct SignsOut {
            struct Browser {
                let name: String
                let lastUseMillis: Int64
            }

            /// an SdkSidecarApprovalNote*, "" for none, and the core's English
            var noteId = ""
            var noteText = ""
            /// for how many days they weren't used
            var days: Int64 = 0
            var browsers: [Browser] = []

            var asked: [String] {
                noteId.isEmpty
                    ? [] : [noteId, noteText, "\(days)"] + browsers.flatMap { [$0.name, "\($0.lastUseMillis)"] }
            }
        }

        var isSending: Bool { stateId == SdkSidecarTeamStepSending }
        /// the device shows another number: the page warns, and it still waits
        var isMismatch: Bool { stateId == SdkSidecarTeamStepMismatch || wasMismatch }
        /// the question whether to refuse it is open, or its yes is on its way
        var asksRefusal: Bool { stateId == SdkSidecarTeamStepRefuse || isSending && isRefusing }
        /// It is the person's to approve, and they haven't said the numbers
        /// differ.
        var isOffered: Bool { device.reasonId.isEmpty && !isMismatch }

        /// All that is approved, which has to have been on the screen: the
        /// device, the number that is compared, whom it lets into the Team, what it
        /// could read then, what a browser could do and which ones are signed out.
        /// Nil where nothing is asked.
        var asked: [String]? {
            guard isOffered else { return nil }
            return [
                "\(id)", device.id, device.memberId, device.memberEmail, "\(device.isMine)",
                "\(device.signatureCount)", "\(device.signaturesNeeded)", readsId,
                "\(device.isBrowser)", browserNoteId, browserNoteText,
            ] + signsOut.asked + (device.invited?.asked ?? []) + safetyNumber
        }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var devices = SidecarRows<Device>()
    var request: Request?
    /// what the last approval did, an SdkSidecarTeamApproved*, "" for none
    var approvedId = ""
    /// the last request was refused, until the next one opens
    var isRefused = false
    /// why the open request's device can't be refused here, "" where it can
    var refuseReasonId = ""
    /// what the people this device invited wait with wasn't read: some may be
    /// missing
    var isInvitedUnread = false
    /// the read that a device asked for by its id waits for, nil once its
    /// request is there
    var opening: KitShown?
}

final class TeamWaitingController: SidecarScreenController {
    private let waiting: SdkSidecarTeamWaitingViewController
    /// the one device this page is for, nil for the list
    private let device: (approvalId: String, sidecarId: String)?

    // the request that was read last, for the page's Back
    private let lock = NSLock()
    private var requestId: Int64 = 0

    init?(_ source: SidecarSource, device: (approvalId: String, sidecarId: String)? = nil) {
        guard let waiting = source.sidecar.openTeamWaitingViewController(source.api) else { return nil }
        self.waiting = waiting
        self.device = device
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = waiting.add(TeamWaitingChanges(changed))
        return { sub?.close() }
    }

    func start() {
        waiting.start()
        // the sdk forgets the device with each stop, so that a number is
        // compared while it shows
        if let device {
            waiting.openDevice(device.approvalId, sidecarId: device.sidecarId)
        }
    }

    func stop() { waiting.stop() }
    func close() { waiting.close() }

    func read(after held: TeamWaitingScreen?) -> TeamWaitingScreen? {
        let next = sidecarRead(
            after: held, from: TeamWaitingScreen(), since: waiting.getSnapshotSince
        ) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.approvedId = snapshot.approvedId
            next.isRefused = snapshot.refused
            next.refuseReasonId = snapshot.refuseReasonId
            next.isInvitedUnread = !snapshot.invitedErrorId.isEmpty
            next.opening = snapshot.opening.map { KitShown($0) }
            next.request = snapshot.request.flatMap { request in
                request.row.map {
                    .init(
                        id: request.id_,
                        device: Self.device($0),
                        safetyNumber: request.safetyNumber.map(sidecarStrings) ?? [],
                        browserNoteId: request.browserNoteId,
                        browserNoteText: request.browserNoteText,
                        signsOut: .init(
                            noteId: request.signsOutNoteId, noteText: request.signsOutNoteText,
                            days: request.signsOutDays,
                            browsers: sidecarValues(
                                request.signsOutBrowsers?.len(), { request.signsOutBrowsers?.get($0) }
                            ) { .init(name: $0.name, lastUseMillis: $0.lastUseMillis) }
                        ),
                        canApprove: request.canApprove,
                        readsId: request.readsId,
                        stateId: request.stateId,
                        refusal: TeamRefusal(id: request.errorId, message: request.errorMessage),
                        canRefuse: request.canRefuse,
                        isRefusing: request.refusing,
                        wasMismatch: TeamWaitingWords.wasMismatch(
                            held?.request, id: request.id_, stateId: request.stateId
                        )
                    )
                }
            }
            return next.devices.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(Self.device)
            }
        }
        if let next {
            lock.withLock { requestId = next.request?.id ?? 0 }
        }
        return next
    }

    private static func device(_ row: SdkSidecarTeamWaitingRow) -> TeamWaitingScreen.Device {
        .init(
            id: row.key,
            version: row.version,
            memberId: row.memberId,
            memberEmail: row.memberEmail,
            isMine: row.mine,
            raisedAt: sidecarDate(millis: row.raisedMillis),
            signatureCount: row.signatureCount,
            signaturesNeeded: row.signaturesNeeded,
            reasonId: row.reasonId,
            isBrowser: row.browser,
            invited: row.invited
                ? .init(email: row.invitedEmail, roleId: row.givesRoleId, isInTeam: row.inTeam) : nil
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { waiting.refresh() }
    func loadOlder() { waiting.loadOlder() }
    func loadNewer() { waiting.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { waiting.setAtNewest(isAtNewest) }
    func open(_ device: TeamWaitingScreen.Device) { waiting.openRequest(device.id) }
    func closeRequest() { waiting.closeRequest(lock.withLock { requestId }) }
    /// What a browser can do and which ones it signs out is drawn, whole. Until
    /// then nothing can be approved.
    func sayBrowserNoteShown(_ request: TeamWaitingScreen.Request) { waiting.sayBrowserNoteShown(request.id) }
    /// "It matches. Approve": the person's word that they compared the numbers.
    func approve(_ request: TeamWaitingScreen.Request) { waiting.approve(request.id) }
    func sayMismatch(_ request: TeamWaitingScreen.Request) { waiting.sayMismatch(request.id) }
    /// Asks whether to refuse the device. Nothing is refused before `refuse`.
    func askRefusal(_ request: TeamWaitingScreen.Request) { waiting.openRefusal(request.id) }
    func leaveRefusal(_ request: TeamWaitingScreen.Request) { waiting.cancelRefusal(request.id) }
    func refuse(_ request: TeamWaitingScreen.Request) { waiting.refuse(request.id) }
}

/// The controller's listener, on an sdk thread.
private final class TeamWaitingChanges: NSObject, SdkSidecarTeamWaitingViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamWaitingChanged() {
        changed()
    }
}
