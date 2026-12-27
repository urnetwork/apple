//
//  BotAgentAccess.swift
//  URnetwork
//
//  On the page of a session of the person's own: what waits to go to a
//  teammate, whether the Team sees the session, and who may use it. Nothing
//  goes to anybody by itself.
//

import SwiftUI
import URnetworkSdk

struct BotAgentAccess: View {
    /// the session's, on whichever of the person's devices it is
    let name: String

    var body: some View {
        SidecarScreen(isPart: true, open: { TeamSessionsController($0, name: name) }) { screen, controller in
            BotAgentAccessParts(screen: screen, controller: controller)
        }
        // the access of another one has a controller of its own
        .id(name)
    }
}

private struct BotAgentAccessParts: View {
    let screen: TeamSessionsScreen?
    let controller: TeamSessionsController?

    var body: some View {
        // a part of a page has to draw a view at all times
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: 0)
                .accessibilityHidden(true)
            if let screen, let page = screen.page {
                TeamSessionNotice(notice: screen.notice) { controller?.dismissNotice() }
                if page.readId == SdkSidecarReadContent {
                    ForEach(screen.outgoing) { outgoing in
                        BotAgentOutgoing(
                            outgoing: outgoing,
                            answeredOn: TeamSessionsWords.answeredOn(page),
                            controller: controller
                        )
                    }
                    if page.canManage {
                        managed(page)
                    } else if let answered = TeamSessionsWords.answeredOn(page) {
                        KitSection(title: sidecarText("approval_field_access")) {
                            KitGroup {
                                KitRow(title: sidecarText("agent_access_for_team"), supporting: answered, isWhole: true)
                            }
                        }
                    }
                }
            }
        }
        .teamSessionEnd(screen?.end, controller: controller)
    }

    @ViewBuilder
    private func managed(_ page: TeamSessionsScreen.Page) -> some View {
        if page.canShow {
            KitSection(title: sidecarText("approval_field_access")) {
                KitGroup {
                    KitRow(
                        title: sidecarText("agent_access_for_team"),
                        supporting: sidecarText(page.isShown ? "agent_access_for_team_on" : "agent_access_for_team_off"),
                        end: page.isChanging ? .busy : .toggle(isOn: page.isShown) { controller?.setShown($0) },
                        isEnabled: controller != nil,
                        isWhole: true
                    )
                }
                // turning the switch on agrees to it, so all of it stands here
                if let copy = TeamSessionsWords.copy(page) {
                    KitPlainNote(text: copy)
                }
                if let copied = TeamSessionsWords.copied(page) {
                    KitPlainNote(text: copied)
                }
            }
        } else if let unshown = TeamSessionsWords.unshown(page) {
            KitSection(title: sidecarText("approval_field_access")) {
                KitPlainNote(text: unshown)
            }
        }
        KitSection(title: sidecarText("repo_access_who")) {
            if page.access.isEmpty {
                KitPlainNote(text: sidecarText("repo_access_nobody"))
            } else {
                KitRows(rows: page.access) { access in
                    KitRow(
                        title: TeamSessionsWords.who(access.personName, access.deviceName),
                        supporting: TeamSessionsWords.facts(access),
                        end: access.isEnding
                            ? .busy
                            : .act(KitAction(label: sidecarText("repo_access_end"), isDanger: true) {
                                controller?.askEnd(of: access)
                            }),
                        titleLines: 2
                    )
                    .privacySensitive()
                }
            }
        }
    }
}

/// The answer to a teammate's task. The person reads all of it, to the letter
/// as it would go out, and says whether it does: neither is chosen for them.
private struct BotAgentOutgoing: View {
    let outgoing: TeamSessionsScreen.Outgoing
    /// where it is decided, nil for this device
    let answeredOn: String?
    let controller: TeamSessionsController?

    private var person: String { TeamSessionsWords.person(outgoing.personName) }
    private var isIdle: Bool { !outgoing.isSending && !outgoing.isKeeping && controller != nil }

    var body: some View {
        KitSection(title: TeamSessionsWords.ready(outgoing)) {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    KitPlainNote(text: sidecarText("agent_access_task"))
                    KitCode(text: outgoing.task, isWords: true)
                }
                // whole, and never behind a "more"
                KitCode(text: outgoing.text, isWords: true)
                if let until = outgoing.until {
                    KitPlainNote(text: sidecarText("agent_access_answer_until", TeamProjectsWords.date(until)))
                }
                if let blocked = TeamSessionsWords.blocked(outgoing) {
                    KitNote(text: blocked, tone: .caution)
                }
                if let answeredOn {
                    KitPlainNote(text: answeredOn)
                } else {
                    answers
                }
            }
        }
        .privacySensitive()
    }

    private var answers: some View {
        let send = KitButton(
            action: KitAction(
                label: sidecarText("agent_access_answer_send", person),
                isEnabled: outgoing.canSend && isIdle
            ) { controller?.sendAnswer(outgoing) },
            isFullWidth: true, isBusy: outgoing.isSending
        )
        let keep = KitButton(
            action: KitAction(
                label: sidecarText("agent_access_answer_keep"), isEnabled: isIdle
            ) { controller?.keepAnswer(outgoing) },
            isFullWidth: true, isBusy: outgoing.isKeeping
        )
        return ViewThatFits(in: .horizontal) {
            KitEqualColumns(gap: KitSpace.s) {
                keep
                send
            }
            VStack(spacing: KitSpace.s) {
                send
                keep
            }
        }
    }
}
