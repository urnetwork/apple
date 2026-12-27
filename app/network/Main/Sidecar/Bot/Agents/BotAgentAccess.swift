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
        ways(page)
        if page.canShow {
            KitSection(title: page.ways.isEmpty ? sidecarText("approval_field_access") : nil) {
                KitGroup {
                    KitRow(
                        title: sidecarText("agent_access_for_team"),
                        supporting: sidecarText(page.isShown ? "agent_access_for_team_on" : "agent_access_for_team_off"),
                        end: page.isChanging ? .busy : .toggle(isOn: page.isShown) { controller?.setShown($0) },
                        isEnabled: controller != nil,
                        isWhole: true
                    )
                    if page.isWayChanged {
                        KitRow(
                            title: sidecarText("agent_access_way_again"),
                            isEnabled: controller != nil && !page.isChanging,
                            action: { controller?.setShown(true) }
                        )
                    }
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

private extension BotAgentAccessParts {
    /// How a teammate's tasks are worked on in a session of another maker's
    /// harness, and over the switch what bounds them. None of it is folded away:
    /// turning the switch on agrees to it.
    @ViewBuilder
    func ways(_ page: TeamSessionsScreen.Page) -> some View {
        if !page.ways.isEmpty {
            KitSection(title: sidecarText("agent_access_way")) {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    if page.isWayChanged {
                        KitNote(text: sidecarText("agent_access_way_changed"), tone: .caution)
                    }
                    KitGroup {
                        ForEach(page.canChooseWay ? page.ways : page.ways.filter { $0.id == page.wayId }) { way in
                            KitRow(
                                title: TeamSessionsWords.title(way),
                                supporting: TeamSessionsWords.note(way),
                                end: page.canChooseWay && 1 < page.ways.count
                                    ? .choice(isChosen: way.id == page.wayId) : .none,
                                isEnabled: controller != nil && !page.isChanging,
                                isWhole: true,
                                action: page.canChooseWay && 1 < page.ways.count ? { controller?.set(way) } : nil
                            )
                        }
                    }
                    if let bound = page.way.flatMap(TeamSessionsWords.bound) {
                        KitPlainText(text: bound)
                    }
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
