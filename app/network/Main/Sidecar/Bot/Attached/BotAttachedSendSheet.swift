//
//  BotAttachedSendSheet.swift
//  URnetwork
//
//  What a task needs before it goes to an open session: which one, where
//  several have the model (DESIGN-UI T20), and its harness's disclosure, whole,
//  where the person has not read it (T22). One that couldn't be sent says why.
//

import SwiftUI
import URnetworkSdk

struct BotAttachedSendSheet: View {
    let send: BotAttachedScreen.Send
    let controller: BotAttachedController?

    @State private var query = ""

    var body: some View {
        let isNotice = send.stepId == SdkSidecarAttachedSendDisclosure
        KitSheet(heading: title, request: isNotice ? send.disclosure?.asked : nil) {
            if !send.failedId.isEmpty {
                KitPageNote(BotAttachedWords.failure(send.failedId))
                    .onAppear { KitAnnouncement.say(BotAttachedWords.failure(send.failedId)) }
            }
            switch send.stepId {
            case SdkSidecarAttachedSendChoose: sessions
            case SdkSidecarAttachedSendDisclosure: disclosure
            case SdkSidecarAttachedSendNoSession:
                KitSection { KitMessage(text: sidecarText("attached_no_session")) }
                if !send.harnesses.isEmpty {
                    KitSection {
                        KitGroup {
                            ForEach(send.harnesses, id: \.self) { KitRow(title: $0) }
                        }
                    }
                }
            default:
                KitSection { KitPlainText(text: send.task) }
            }
        } foot: {
            foot
        }
        .onChange(of: query) { controller?.searchSessions($0) }
    }

    private var title: String {
        if send.stepId == SdkSidecarAttachedSendDisclosure, !send.harness.isEmpty {
            return send.harness
        }
        let title = sidecarText("attached_title")
        // more than are listed: the search finds the others
        return send.hasMore ? sidecarText("bot_sessions_group_count", title, send.sessionCount) : title
    }

    @ViewBuilder
    private var sessions: some View {
        KitSection {
            if send.canSearch {
                KitSearch(text: $query, label: sidecarText("bot_sessions_search_action"))
                    .padding(.bottom, KitSpace.s)
            }
            if send.sessions.isEmpty {
                KitMessage(text: sidecarText("bot_agents_no_match"))
            } else {
                KitGroup {
                    ForEach(send.sessions) { session in
                        BotAttachedSessionRow(
                            session: session,
                            onChoose: controller.map { controller in { controller.choose(session, of: send) } }
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var disclosure: some View {
        if let text = send.disclosure {
            DisclosureSections(text: text)
        } else if send.disclosureShown.body == .skeleton {
            KitSection { KitSkeleton(count: 4) }
        } else {
            KitSection {
                KitMessage(
                    text: sidecarText("something_went_wrong"),
                    action: KitAction(label: String(localized: "Retry")) { controller?.retryDisclosure() }
                )
            }
        }
    }

    @ViewBuilder
    private var foot: some View {
        let cancel = KitAction(label: String(localized: "Cancel")) { controller?.cancelSend() }
        switch send.stepId {
        case SdkSidecarAttachedSendDisclosure:
            KitButtonPair(secondary: cancel, primary: KitAction(
                label: sidecarText("bot_run_understand"), isEnabled: send.disclosure != nil && controller != nil,
                needsAll: true
            ) { controller?.understand(send) })
        case SdkSidecarAttachedSendFailed:
            KitButtonPair(secondary: cancel, primary: KitAction(
                label: String(localized: "Try again"), isEnabled: send.canResend && controller != nil
            ) { controller?.resend(send) })
        default:
            KitButton(action: cancel, isFullWidth: true)
        }
    }
}

/// A session to choose. The permission says what the run may do there, so no
/// part of the row is cut.
struct BotAttachedSessionRow: View {
    let session: BotAttachedScreen.Session
    let onChoose: (() -> Void)?

    var body: some View {
        KitRow(
            title: KitRules.facts([
                session.deviceName, session.project.isEmpty ? session.session : session.project,
            ]) ?? "",
            supporting: KitRules.facts([session.harness, session.model, session.effort, session.permission]),
            end: session.isBusy
                ? .status(.working, sidecarText("attached_busy"))
                : .status(.idle, sidecarText("bot_agent_status_idle")),
            isEnabled: onChoose != nil,
            isWhole: true,
            action: onChoose
        )
    }
}

/// Whether a task that was given to a controller has ended. The controller says
/// nothing more of it once the session took it or the person cancelled it. One
/// that closed, as while the app is away, takes the task with it: then nothing
/// was sent, and the person has it still.
struct BotAttachedGiven {
    private var isGiven = false

    /// `hasSend` is nil while there is no controller.
    mutating func hasEnded(_ hasSend: Bool?) -> Bool {
        let wasGiven = isGiven
        isGiven = hasSend == true
        return wasGiven && hasSend == false
    }
}

/// A task for the one open session that a list of models (T4) offers: an open
/// harness takes a whole task, so its row chooses no model. `offerId` is never
/// saved. It ends when the session has the task or the person left it.
struct BotAttachedTask: View {
    @StateObject private var runs = BotHolder(BotAttachedController.init)
    @State private var task = ""
    @State private var given = BotAttachedGiven()

    let offerId: String
    let onDone: () -> Void

    var body: some View {
        let send = runs.screen?.send
        let isBusy = send?.stepId == SdkSidecarAttachedSendReading || send?.stepId == SdkSidecarAttachedSendSending
        Group {
            if let send, send.needsPerson {
                BotAttachedSendSheet(send: send, controller: runs.controller)
            } else {
                KitSheet(heading: sidecarText("attached_title")) {
                    KitSection {
                        BotAnswerField(label: sidecarText("bot_run_ask"), held: task, isEnabled: !isBusy) { task = $0 }
                    }
                } foot: {
                    KitButtonPair(
                        secondary: KitAction(
                            label: String(localized: "Cancel"),
                            isEnabled: send?.stepId != SdkSidecarAttachedSendSending, run: onDone
                        ),
                        primary: KitAction(
                            label: String(localized: "Send"),
                            isEnabled: !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                && runs.controller != nil
                        ) { runs.controller?.send(offerId: offerId, task: task) },
                        isBusy: isBusy
                    )
                }
            }
        }
        .modifier(BotPlaceFollowing { host, isShown, _ in
            runs.follow(host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: isShown)
        })
        .onChange(of: runs.screen.map { $0.send != nil }) { hasSend in
            if given.hasEnded(hasSend) {
                onDone()
            }
        }
    }
}
