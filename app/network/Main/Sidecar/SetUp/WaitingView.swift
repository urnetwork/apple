//
//  WaitingView.swift
//  URnetwork
//
//  A device that waits to be let into its network: who lets it in, the number
//  both devices show, and the person's own way in by their recovery code.
//

import SwiftUI
import URnetworkSdk

struct WaitingView: View {
    /// leaves the page
    let close: () -> Void

    var body: some View {
        SidecarScreen(pageId: "", on: .opened(WaitingController.init)) { screen, controller in
            WaitingPage(screen: screen, controller: controller, close: close)
                // what was typed is one person's
                .id(controller.map { ObjectIdentifier($0) })
        }
    }
}

private struct WaitingPage: View {
    @EnvironmentObject private var host: SidecarHost
    @Environment(\.sidecarEnter) private var enter

    let screen: WaitingScreen?
    let controller: WaitingController?
    let close: () -> Void

    /// the person asked for the field
    @State private var isOpened = false
    /// A secret: this field alone has it, and it goes once it was used.
    @State private var code = ""

    private var isFieldShown: Bool {
        screen.map { $0.isKnown && $0.showsField(isOpened: isOpened) } ?? false
    }

    var body: some View {
        page
            .kitPage(title: String(localized: "Waiting for approval"))
            .kitFoot(isShown: isFieldShown) { foot }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: close)
                }
            }
            .onAppear {
                controller?.setOffline(host.help.isOffline)
                leaveOnceIn(host.state)
            }
            .onChange(of: host.help.isOffline) { controller?.setOffline($0) }
            .onChange(of: host.state) { leaveOnceIn($0) }
            // the entry was used up. A typing mistake stays to be corrected
            .kitOnChange(of: screen?.codesUsed) { _ in code = "" }
            .onChange(of: screen.flatMap(said)) { line in
                if let line {
                    KitAnnouncement.say(line)
                }
            }
    }

    @ViewBuilder
    private var page: some View {
        if let screen, screen.isKnown {
            KitColumn { content(screen) }
        } else if isOnItsWay {
            KitColumn {
                KitSection { KitSkeleton(count: 1) }
                KitPageNote(screen?.isOffline == true ? sidecarText("sidecar_state_no_connection") : nil)
            }
        } else {
            // nobody started the network, or this device was removed: the host
            // says it, and what to do
            SidecarHostStateView()
        }
    }

    /// The host's own line for this state leads here.
    private var isOnItsWay: Bool {
        switch host.state {
        case .online:
            return true
        case .waiting(let by, _):
            return by != SidecarEntryName.removed
        default:
            return false
        }
    }

    @ViewBuilder
    private func content(_ screen: WaitingScreen) -> some View {
        if screen.isKeyRefused {
            KitSection { KitMessage(text: sidecarText("device_key_refused"), isInCard: true) }
        }
        if let line = screen.line {
            KitSection { KitPlainText(text: line) }
        }
        if screen.hasNumber {
            KitPageNote(screen.numberNote(settings: String(localized: "Settings")))
            if !screen.safetyNumber.isEmpty {
                KitSection {
                    KitGroup { KitCardText(text: screen.safetyNumber, isCode: true) }
                        .accessibilityLabel(Text(verbatim: sidecarText("team_wait_number")))
                }
                if screen.byId == SidecarEntryName.byDevice, !screen.urCommand.isEmpty {
                    KitPageNote(sidecarText("waiting_or_ur"))
                    KitSection { KitCode(text: screen.urCommand) }
                }
            }
        }
        // an invited person's first device is let in with their invitation
        if screen.stateId == WaitingName.toBeLetIn, screen.byId == SidecarEntryName.byAdmin, let enter {
            KitSection {
                KitGroup {
                    KitRow(title: sidecarText("team_ask"), end: .go(), action: { enter(.askTeam) })
                }
            }
        }
        code(screen)
        if screen.hasOldDevice, let enter {
            KitSection {
                KitButton(action: KitAction(label: sidecarText("take_back_title")) { enter(.takeBack()) }, weight: .text)
            }
        }
        KitPageNote(screen.isOffline ? sidecarText("sidecar_state_no_connection") : nil)
    }

    /// Where the person's recovery code stands, and the field for it once they
    /// ask for it or the page does.
    @ViewBuilder
    private func code(_ screen: WaitingScreen) -> some View {
        if let line = codeLine(screen) {
            KitSection { KitPlainText(text: line) }
        }
        if screen.canLookAgain {
            KitSection {
                KitButton(
                    action: KitAction(label: sidecarText("waiting_look_again"), isEnabled: !screen.isOffline) {
                        controller?.lookAgain()
                    },
                    isBusy: screen.isLooking
                )
                if screen.errorId == WaitingName.errorUnread {
                    EntryError(text: String(localized: "Couldn't load. Check your connection and try again."))
                        .padding(.top, KitSpace.gap(.tight))
                }
            }
        }
        if screen.showsField(isOpened: isOpened) {
            ForEach(screen.codeNotes, id: \.self) { KitPageNote($0) }
            KitSection {
                EntryField(
                    label: sidecarText("recovery_code"), text: $code, isEnabled: !screen.isTrying,
                    useCount: screen.codesUsed
                )
                error(screen)
            }
        } else {
            error(screen)
            if screen.canEnterCode {
                KitSection {
                    KitButton(action: KitAction(label: sidecarText("recovery_code_use")) { isOpened = true }, weight: .text)
                }
            }
        }
    }

    @ViewBuilder
    private func error(_ screen: WaitingScreen) -> some View {
        if let error = screen.codeError {
            EntryError(text: error)
                .padding(.top, KitSpace.gap(.tight))
        }
    }

    private var foot: some View {
        KitButton(
            action: KitAction(
                label: String(localized: "Continue"),
                isEnabled: controller != nil && screen?.isOffline == false
                    && !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ) { controller?.enter(code: code) },
            weight: .primary,
            isFullWidth: true,
            isBusy: screen?.isTrying == true
        )
    }

    private func codeLine(_ screen: WaitingScreen) -> String? {
        screen.codeLine(
            sending: String(localized: "Sending…"),
            at: screen.codeAt.map { $0.formatted(.dateTime.month(.abbreviated).day().hour().minute()) } ?? "",
            until: screen.codeUntil.map { $0.formatted(.dateTime.month(.abbreviated).day()) } ?? ""
        )
    }

    /// What the page says now, for a screen reader as it changes.
    private func said(_ screen: WaitingScreen) -> String? {
        screen.isKnown ? codeLine(screen) ?? screen.line : nil
    }

    /// It runs: back to the page that waited for it.
    private func leaveOnceIn(_ state: SidecarHostState) {
        if state == .online {
            close()
        }
    }
}
