//
//  TeamWaitingView.swift
//  URnetwork
//
//  The devices that wait to be let in (DESIGN-UI TM3), and one's request: whose
//  it is, its safety number, whether the device shows the same, what it can read
//  once it is approved, and what a browser can do then. One that the person
//  doesn't know is refused there, after a question.
//

import SwiftUI
import URnetworkSdk

struct TeamWaitingView: View {
    var body: some View {
        SidecarDetailScreen(
            open: { TeamWaitingController($0) },
            detailId: { $0.request.map { "\($0.id)" } },
            // while it is on its way there is no way back
            canClose: { $0.request?.isSending != true },
            onCloseDetail: { $0.closeRequest() }
        ) { screen, controller in
            TeamWaitingList(screen: screen ?? TeamWaitingScreen(), controller: controller)
        } detail: { screen, controller in
            if let request = screen.request {
                TeamWaitingRequestPage(
                    request: request, refuseReasonId: screen.refuseReasonId, controller: controller
                )
            }
        }
    }
}

/// The request of the person's own new device, opened from Other devices: the
/// waiting list's page for one of its rows. It leaves once the device is
/// approved.
struct DeviceApprovalView: View {
    let approvalId: String
    let sidecarId: String
    let open: SidecarAccountOpen

    var body: some View {
        SidecarScreen(open: { TeamWaitingController($0, device: (approvalId, sidecarId)) }) { screen, controller in
            Group {
                if let screen, let request = screen.request {
                    TeamWaitingRequestPage(
                        request: request, refuseReasonId: screen.refuseReasonId, controller: controller,
                        onDone: open.back
                    )
                } else {
                    let shown = screen?.opening ?? .loading
                    KitScreen(title: String(localized: "Waiting for approval")) {
                        KitSection {
                            KitRead(
                                shown: shown,
                                words: TeamWords.read(shown),
                                skeletonCount: 2,
                                onRetry: { controller?.refresh() }
                            ) {}
                        }
                    }
                }
            }
            .kitOnChange(of: screen?.approvedId.isEmpty == false) { isApproved in
                if isApproved {
                    KitAnnouncement.say(TeamWaitingWords.approved(screen?.approvedId ?? "")?.title ?? "")
                    open.back()
                }
            }
            .kitOnChange(of: screen?.isRefused == true) { isRefused in
                if isRefused {
                    KitAnnouncement.say(sidecarText("team_wait_refused"))
                    open.back()
                }
            }
        }
    }
}

private struct TeamWaitingList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: TeamWaitingScreen
    let controller: TeamWaitingController?

    var body: some View {
        let words = TeamWords.read(screen.shown, empty: sidecarText("team_wait_empty"))
        KitWindowList(
            rows: screen.devices,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { device in
            KitRow(
                title: TeamWaitingWords.name(of: device),
                supporting: TeamWaitingWords.facts(of: device, reason: TeamWaitingWords.reason(device.reasonId)),
                end: .go(device.raisedAt.map { sidecarWhen($0) }),
                isSelected: besideId != nil && screen.request?.device.id == device.id,
                action: { controller?.open(device) }
            )
            .privacySensitive()
        } head: {
            // a card of its own: words alone would head the list of those who
            // still wait
            if let approved = TeamWaitingWords.approved(screen.approvedId) {
                KitSection {
                    KitGroup {
                        KitRow(title: approved.title, supporting: approved.next, isWhole: true) {
                            KitDotMark(dot: approved.dot)
                        }
                    }
                }
                .onAppear { KitAnnouncement.say(approved.title) }
            }
            if screen.isRefused {
                KitSection {
                    KitGroup { KitRow(title: sidecarText("team_wait_refused"), isWhole: true) }
                }
                .onAppear { KitAnnouncement.say(sidecarText("team_wait_refused")) }
            }
            KitPageNote(screen.isInvitedUnread ? sidecarText("team_failed") : nil)
            KitRead(shown: screen.shown, words: words, skeletonCount: 2, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: String(localized: "Waiting for approval"))
    }
}

private struct TeamWaitingRequestPage: View {
    let request: TeamWaitingScreen.Request
    /// why the device can't be refused here, "" where it can
    let refuseReasonId: String
    let controller: TeamWaitingController?
    /// leaves a page that is this request's alone, nil beside the list
    var onDone: (() -> Void)?
    var room = KitFootRoom()

    private var device: TeamWaitingScreen.Device { request.device }
    private var isOffered: Bool { request.isOffered }

    var body: some View {
        KitScreen(title: String(localized: "Waiting for approval")) {
            KitSection {
                KitGroup {
                    KitRow(
                        title: TeamWaitingWords.name(of: device),
                        supporting: TeamWaitingWords.facts(of: device, reason: nil),
                        end: device.raisedAt.map { .value(sidecarWhen($0)) } ?? .none,
                        // whose it is, and never the start of it alone
                        isWhole: true
                    )
                }
            }
            if request.isMismatch {
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("team_wait_no_match_warning"), isWhole: true) {
                            KitDotMark(dot: .caution)
                        }
                    }
                }
            } else {
                KitPageNote(TeamWaitingWords.reason(device.reasonId))
                if !request.safetyNumber.isEmpty {
                    KitSection(title: sidecarText("team_wait_number")) {
                        KitGroup {
                            KitCardText(text: TeamSafetyNumber.lines(of: request.safetyNumber), isCode: true)
                        }
                    }
                }
            }
            if isOffered {
                KitSection { KitPlainText(text: sidecarText("team_wait_question")) }
                // a colleague's device is on a screen this person can't see
                KitPageNote(device.isMine ? nil : sidecarText("team_wait_compare_person"))
                KitPageNote(TeamWaitingWords.reads(request.readsId))
            }
            KitPageNote(TeamWaitingWords.refusesElsewhere(refuseReasonId))
            if room.isTight, isOffered, invitedNote != nil || TeamWaitingWords.saysBefore(request) {
                VStack(alignment: .leading, spacing: KitSpace.s) { approves }
                    .padding(.top, KitSpace.gap(.block))
            }
            KitRequestEnd()
        }
        .kitFoot(
            isShown: isOffered || request.isMismatch || request.canRefuse || request.refusal != nil,
            request: request.asked.map { AnyHashable($0) }
        ) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if let words = TeamWaitingWords.refusal(request) {
                    KitNote(text: words)
                        .onAppear { KitAnnouncement.say(words) }
                }
                if request.isMismatch {
                    refuse
                    TeamDone {
                        if let onDone {
                            onDone()
                        } else {
                            controller?.closeRequest()
                        }
                    }
                } else if isOffered {
                    if !room.isTight {
                        approves
                    }
                    KitButtonPair(
                        secondary: KitAction(
                            label: sidecarText("team_wait_no_match"),
                            isEnabled: request.canApprove && controller != nil
                        ) { controller?.sayMismatch(request) },
                        primary: KitAction(
                            label: sidecarText("team_wait_matches"),
                            isEnabled: request.canApprove && controller != nil,
                            needsAll: true
                        ) { controller?.approve(request) },
                        isBusy: request.isSending && !request.isRefusing
                    )
                    refuse
                } else {
                    refuse
                }
            }
        }
        .sidecarSheet(
            request.asksRefusal ? request : nil, id: { "\($0.id)" }, onClose: { controller?.leaveRefusal(request) }
        ) { asked in
            SidecarQuestion(
                title: sidecarText("team_wait_refuse_title"),
                message: sidecarText("team_wait_refuse_effect"),
                confirm: KitAction(label: sidecarText("team_wait_refuse"), isDanger: true) { controller?.refuse(asked) },
                isBusy: asked.isSending,
                onCancel: { controller?.leaveRefusal(asked) }
            )
            .interactiveDismissDisabled(asked.isSending)
        }
        .privacySensitive()
    }

    /// Never the page's first button: it asks before it does anything.
    @ViewBuilder
    private var refuse: some View {
        if request.canRefuse {
            KitButton(
                action: KitAction(
                    label: sidecarText("team_wait_refuse"), isDanger: true, isEnabled: controller != nil
                ) { controller?.askRefusal(request) },
                weight: .secondary,
                isFullWidth: true
            )
        }
    }

    private var invitedNote: String? { TeamWaitingWords.invited(device.invited) }

    /// What a yes gives beside the device's access: directly over the two buttons
    /// or, where the foot has no room, the last that is read before them. Never
    /// folded away.
    @ViewBuilder
    private var approves: some View {
        if let invitedNote {
            KitPlainText(text: invitedNote)
        }
        browserNote
    }

    /// What a browser can do once it is let in, and which ones it signs out.
    /// Nothing can be approved until all of it was drawn.
    @ViewBuilder
    private var browserNote: some View {
        if TeamWaitingWords.saysBefore(request) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if let note = TeamWaitingWords.browser(request) {
                    KitPlainText(text: note)
                }
                if let note = TeamWaitingWords.signsOut(request) {
                    KitPlainText(text: note)
                }
                ForEach(Array(TeamWaitingWords.signedOut(request).enumerated()), id: \.offset) { _, browser in
                    KitPlainText(text: browser)
                }
            }
            .onAppear { controller?.sayBrowserNoteShown(request) }
            // said again for a request that took this one's place
            .id(request.id)
        }
    }
}

enum TeamWaitingWords {
    /// What the last approval did, and what is left to do.
    struct Approved {
        let dot: KitDot
        let title: String
        var next: String?
    }

    static func approved(_ id: String) -> Approved? {
        switch id {
        case SdkSidecarTeamApprovedOwn:
            return Approved(dot: .good, title: sidecarText("bot_run_approved"))
        case SdkSidecarTeamApprovedColleague:
            return Approved(
                dot: .good, title: sidecarText("bot_run_approved"), next: sidecarText("team_wait_confirm_own")
            )
        case SdkSidecarTeamApprovedInvited:
            return Approved(dot: .good, title: sidecarText("bot_run_approved"))
        case SdkSidecarTeamApprovedSigned:
            return Approved(dot: .waiting, title: sidecarText("other_device_pending"))
        default:
            return nil
        }
    }

    /// A person's own device is called that where no address is known, never
    /// that the address is missing. An invited person's has the address that the
    /// invitation was written to.
    static func name(of device: TeamWaitingScreen.Device) -> String {
        if let invited = device.invited, !invited.email.isEmpty {
            return TeamWords.person(invited.email)
        }
        return device.isMine && device.memberEmail.isEmpty
            ? sidecarText("team_wait_own_device")
            : TeamWords.person(device.memberEmail)
    }

    /// Who the device is said to belong to, where that is another address than
    /// the invitation's.
    private static func signedInAs(_ device: TeamWaitingScreen.Device) -> String? {
        guard let invited = device.invited, !device.memberEmail.isEmpty,
              device.memberEmail.caseInsensitiveCompare(invited.email) != .orderedSame else { return nil }
        return sidecarAddress(device.memberEmail)
    }

    static func facts(of device: TeamWaitingScreen.Device, reason: String?) -> String? {
        KitRules.facts([
            device.isMine && !device.memberEmail.isEmpty ? sidecarText("team_people_you") : nil,
            // what letting it in makes of the person
            device.invited.flatMap { $0.isInTeam ? nil : TeamWords.role($0.roleId) },
            signedInAs(device),
            device.isMine ? nil : TeamWords.personId(device.memberEmail, id: device.memberId),
            device.isBrowser ? sidecarText("waiting_device_browser") : nil,
            1 < device.signaturesNeeded
                ? sidecarText("other_device_signatures")
                    + " \(device.signatureCount.formatted())/\(device.signaturesNeeded.formatted())"
                : nil,
            reason,
        ])
    }

    /// Who can approve a device this person can't, or what it waits for; nil
    /// where it is theirs to approve.
    static func reason(_ id: String) -> String? {
        switch id {
        case SdkSidecarTeamWaitingOther: return sidecarText("team_wait_other")
        case SdkSidecarTeamWaitingSigned: return sidecarText("other_device_pending")
        case SdkSidecarTeamWaitingNoNumber: return sidecarText("team_wait_no_number")
        case SdkSidecarTeamWaitingGone: return sidecarText("team_wait_gone")
        case SdkSidecarTeamWaitingAdmitted: return sidecarText("team_wait_admitted")
        default: return TeamWords.reason(id)
        }
    }

    /// That approving the device lets the person into the Team too, and as what.
    /// Nil for one of somebody who is in it.
    static func invited(_ invited: TeamInvited?) -> String? {
        guard let invited, !invited.isInTeam else { return nil }
        return sidecarText(
            "team_waiting_invited_note", TeamWords.person(invited.email), TeamWords.role(invited.roleId)
        )
    }

    /// Who can refuse a device this person can't; nil where it is theirs to
    /// refuse, or where the page says already why nobody can.
    static func refusesElsewhere(_ reasonId: String) -> String? {
        reasonId == SdkSidecarTeamWaitingOther ? sidecarText("team_wait_refuse_other") : nil
    }

    /// Why the last approval or refusal didn't come about, nil for neither.
    static func refusal(_ request: TeamWaitingScreen.Request) -> String? {
        guard let refusal = request.refusal else { return nil }
        switch refusal.id {
        case SdkSidecarTeamErrorWaitingSettled: return sidecarText("team_wait_admitted")
        case SdkSidecarTeamErrorWaitingGone: return sidecarText("team_wait_gone")
        case SdkSidecarTeamErrorWaitingForbidden: return sidecarText("team_wait_refuse_other")
        default: return refusal.words
        }
    }

    /// Whether the number was another one when the person asked to refuse the
    /// request, by what the page had of it before. The approval stays away then,
    /// also after a refusal that failed.
    static func wasMismatch(_ held: TeamWaitingScreen.Request?, id: Int64, stateId: String) -> Bool {
        guard let held, held.id == id, held.isMismatch else { return false }
        return stateId != SdkSidecarTeamStepConfirm
    }

    /// What a browser can do once it is let in, in English where the app has no
    /// words for it; nil for every other device.
    static func browser(_ request: TeamWaitingScreen.Request) -> String? {
        guard !request.browserNoteId.isEmpty else { return nil }
        return ApprovalNoteWords.words("approval_note_" + request.browserNoteId) ?? request.browserNoteText
    }

    /// Whether something has to be drawn before a yes to a browser.
    static func saysBefore(_ request: TeamWaitingScreen.Request) -> Bool {
        browser(request) != nil || signsOut(request) != nil
    }

    /// Which browsers of the same person a yes signs out, in English where the
    /// app has no words for it; nil for none.
    static func signsOut(_ request: TeamWaitingScreen.Request) -> String? {
        let signsOut = request.signsOut
        guard !signsOut.noteId.isEmpty else { return nil }
        // its words take the only one, or how many there are
        let values = signsOut.browsers.count == 1
            ? signsOut.browsers.flatMap(values)
            : [count(Int64(signsOut.browsers.count)), count(signsOut.days)]
        return ApprovalNoteWords.sentence(
            .init(id: signsOut.noteId, fieldId: "", values: values, text: signsOut.noteText)
        )
    }

    /// Each of several, by its name and the day of its last use. The sentence
    /// names an only one.
    static func signedOut(_ request: TeamWaitingScreen.Request) -> [String] {
        let browsers = request.signsOut.browsers
        guard 1 < browsers.count else { return [] }
        return browsers.map { KitRules.facts(values($0).map(ApprovalNoteWords.value)) ?? "" }
    }

    private static func values(_ browser: TeamWaitingScreen.Request.SignsOut.Browser) -> [ApprovalValue] {
        [
            .init(id: "device", kindId: SdkSidecarApprovalValueDevice, text: browser.name, number: 0),
            .init(id: "day", kindId: SdkSidecarApprovalValueDay, text: "", number: browser.lastUseMillis),
        ]
    }

    private static func count(_ number: Int64) -> ApprovalValue {
        .init(id: "", kindId: SdkSidecarApprovalValueCount, text: "", number: number)
    }

    /// What the person's own device can read once it is approved; nil for a
    /// colleague's.
    static func reads(_ id: String) -> String? {
        switch id {
        case SdkSidecarTeamDeviceReadsAll: return sidecarText("team_wait_reads_all")
        case SdkSidecarTeamDeviceReadsMailAndPasswords: return sidecarText("team_wait_reads_mail")
        default: return nil
        }
    }
}
