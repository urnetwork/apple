//
//  TeamWaitingView.swift
//  URnetwork
//
//  The devices that wait to be let in (DESIGN-UI TM3), and one's request: whose
//  it is, its safety number, whether the device shows the same, what it can read
//  once it is approved, and what a browser can do then. Nothing can refuse a device yet, and one line says
//  so.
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
                TeamWaitingRequestPage(request: request, canRefuse: screen.canRefuse, controller: controller)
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
                        request: request, canRefuse: screen.canRefuse, controller: controller, onDone: open.back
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
            KitRead(shown: screen.shown, words: words, skeletonCount: 2, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: String(localized: "Waiting for approval"))
    }
}

private struct TeamWaitingRequestPage: View {
    let request: TeamWaitingScreen.Request
    let canRefuse: Bool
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
            KitPageNote((isOffered || request.isMismatch) && !canRefuse ? sidecarText("team_wait_leave") : nil)
            if room.isTight, isOffered, TeamWaitingWords.browser(request) != nil {
                browserNote
                    .padding(.top, KitSpace.gap(.block))
            }
            KitRequestEnd()
        }
        .kitFoot(
            isShown: isOffered || request.isMismatch,
            request: request.asked.map { AnyHashable($0) }
        ) {
            if request.isMismatch {
                TeamDone {
                    if let onDone {
                        onDone()
                    } else {
                        controller?.closeRequest()
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    if let refusal = request.refusal {
                        KitNote(text: refusal.words)
                            .onAppear { KitAnnouncement.say(refusal.words) }
                    }
                    if !room.isTight {
                        browserNote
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
                        isBusy: request.isSending
                    )
                }
            }
        }
        .privacySensitive()
    }

    /// What a browser can do once it is let in: directly over the two buttons or,
    /// where the foot has no room, the last that is read before them. Never folded
    /// away, and nothing can be approved until it was drawn.
    @ViewBuilder
    private var browserNote: some View {
        if let note = TeamWaitingWords.browser(request) {
            KitPlainText(text: note)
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
        case SdkSidecarTeamApprovedSigned:
            return Approved(dot: .waiting, title: sidecarText("other_device_pending"))
        default:
            return nil
        }
    }

    /// A person's own device is called that where no address is known, never
    /// that the address is missing.
    static func name(of device: TeamWaitingScreen.Device) -> String {
        device.isMine && device.memberEmail.isEmpty
            ? sidecarText("team_wait_own_device")
            : TeamWords.person(device.memberEmail)
    }

    static func facts(of device: TeamWaitingScreen.Device, reason: String?) -> String? {
        KitRules.facts([
            device.isMine && !device.memberEmail.isEmpty ? sidecarText("team_people_you") : nil,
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

    /// What a browser can do once it is let in, in English where the app has no
    /// words for it; nil for every other device.
    static func browser(_ request: TeamWaitingScreen.Request) -> String? {
        guard !request.browserNoteId.isEmpty else { return nil }
        return ApprovalNoteWords.words("approval_note_" + request.browserNoteId) ?? request.browserNoteText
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
