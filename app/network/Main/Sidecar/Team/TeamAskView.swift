//
//  TeamAskView.swift
//  URnetwork
//
//  Ask to be let in (DESIGN-UI TM2), for the first device of a person who
//  joined a Team: their invitation, and then this device's safety number, which
//  the person who invited them compares. It opens from the page of a device that
//  waits.
//

import SwiftUI
import URnetworkSdk

struct TeamAskView: View {
    /// to the page that led here
    let back: () -> Void
    /// leaves both
    let close: () -> Void

    var body: some View {
        SidecarScreen(pageId: "", on: .opened(TeamAskController.init)) { screen, controller in
            TeamAskPage(screen: screen ?? TeamAskScreen(), controller: controller, back: back, close: close)
                // the invitation is one person's
                .id(controller.map { ObjectIdentifier($0) })
        }
    }
}

private struct TeamAskPage: View {
    @EnvironmentObject private var host: SidecarHost
    @EnvironmentObject private var deviceManager: DeviceManager

    let screen: TeamAskScreen
    let controller: TeamAskController?
    let back: () -> Void
    let close: () -> Void

    /// a secret: it is in this field alone, and gone once it was used
    @State private var invite = ""
    /// a device that waits already asks once more, with another invitation
    @State private var isAskingAgain = false

    private var isFormShown: Bool { !screen.isIn && (!screen.isWaiting || isAskingAgain) }

    var body: some View {
        page
            .kitPage(title: sidecarText("team_ask"))
            .kitFoot(isShown: host.opened != nil && screen.shown.body == .content && isFormShown) {
                TeamFoot(
                    note: screen.refusal?.words,
                    action: KitAction(label: sidecarText("team_ask"), isEnabled: screen.canAsk, run: ask),
                    isBusy: screen.isAsking
                )
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back", action: back)
                }
            }
            .onAppear {
                takeHeld()
                leaveOnceIn(host.state)
            }
            .onChange(of: host.state) { leaveOnceIn($0) }
            .onChange(of: invite) { invite in
                // the field that was emptied after the use says nothing
                if !invite.isEmpty || !screen.isAsked {
                    controller?.set(invite: invite)
                }
            }
            .onChange(of: screen.isAsked) { isAsked in
                if isAsked {
                    TeamInvitationHeld.shared.forget()
                    invite = ""
                    isAskingAgain = false
                }
            }
            .onChange(of: screen.isWaiting) { isWaiting in
                if isWaiting {
                    KitAnnouncement.say(sidecarText("team_ask_waits"))
                }
            }
    }

    @ViewBuilder
    private var page: some View {
        if host.opened == nil {
            SidecarHostStateView()
        } else {
            KitColumn {
                KitRead(
                    shown: screen.shown,
                    words: TeamWords.read(
                        screen.shown,
                        failed: String(localized: "Couldn't load. Check your connection and try again.")
                    ),
                    skeletonCount: 2,
                    onRetry: { controller?.refresh() }
                ) {
                    content
                }
                .padding(.top, screen.shown.body == .content ? 0 : KitSpace.gap(.block))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if screen.isIn {
            KitSection { KitPlainText(text: sidecarText("team_ask_in")) }
        } else {
            if screen.isWaiting {
                waiting
            }
            if isFormShown {
                form
            } else {
                KitSection {
                    KitButton(
                        action: KitAction(label: sidecarText("team_ask_again")) { isAskingAgain = true }, weight: .text
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var waiting: some View {
        KitSection {
            KitGroup {
                KitRow(title: sidecarText("team_ask_waits"), isWhole: true) {
                    KitDotMark(dot: .waiting)
                }
            }
        }
        if screen.safetyNumber.isEmpty {
            KitPageNote(sidecarText("waiting_no_number"))
        } else {
            KitSection(title: sidecarText("team_wait_number"), note: sidecarText("team_ask_compare")) {
                KitGroup {
                    KitCardText(text: TeamSafetyNumber.lines(of: screen.safetyNumber), isCode: true)
                }
            }
        }
    }

    @ViewBuilder
    private var form: some View {
        if !screen.isWaiting {
            KitSection { KitPlainText(text: sidecarText("team_ask_about")) }
        }
        KitSection {
            TeamField(
                label: sidecarText("team_join_invitation"),
                text: $invite,
                kind: .address,
                error: screen.inviteError,
                isEnabled: !screen.isAsking,
                onSubmit: ask
            )
            .privacySensitive()
        }
    }

    private func ask() {
        if screen.canAsk {
            controller?.ask(with: invite)
        }
    }

    /// The invitation they joined with a moment ago, where this is that sign-in.
    private func takeHeld() {
        guard let controller, invite.isEmpty else { return }
        let jwt = deviceManager.parsedJwt
        let signIn = TeamInvitationHeld.SignIn(networkId: jwt?.networkId?.idStr, userId: jwt?.userId?.idStr)
        if let held = TeamInvitationHeld.shared.invitation(for: signIn) {
            invite = held.text
            controller.set(invite: held.text)
        }
    }

    /// It runs: back to the page that waited for it.
    private func leaveOnceIn(_ state: SidecarHostState) {
        if state == .online {
            close()
        }
    }
}
