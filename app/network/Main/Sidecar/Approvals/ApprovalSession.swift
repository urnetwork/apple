//
//  ApprovalSession.swift
//  URnetwork
//
//  What a teammate asks for (sdk, sidecar_approvals_agent.go): the use of one of
//  the person's sessions, for a time and up to a limit. It is a yes or a
//  no to what was asked, and nothing of it can be chosen here. The names and the
//  reason are the teammate's own words.
//

import SwiftUI
import URnetworkSdk

struct ApprovalSession: Equatable {
    /// "" where the network has none
    var personName = ""
    var deviceName = ""
    /// as this very device calls it, "" for one that isn't here
    var sessionName = ""
    /// an SdkSidecarAgentLevel*
    var levelId = ""
    var limitText = ""
    var until: Date?
    var reason = ""
    /// what they have there now, which an approval ends
    var replaces = false
    var replacesUntil: Date?
    /// how their tasks are worked on and what bounds them, nil for a level that
    /// has no tasks
    var way: TeamSessionsScreen.Way?

    var isPrompt: Bool { levelId == SdkSidecarAgentLevelPrompt }

    /// All of it: there is nothing here for the person to choose.
    var asked: [String] {
        [
            personName, deviceName, sessionName, levelId, limitText, reason,
            until?.timeIntervalSince1970.description ?? "", replaces.description,
            replacesUntil?.timeIntervalSince1970.description ?? "",
        ] + ApprovalSessionWords.bounds(self)
    }
}

extension ApprovalSession {
    init(_ agent: SdkSidecarApprovalAgent) {
        self.init(
            personName: agent.personName,
            deviceName: agent.deviceName,
            sessionName: agent.agentName,
            levelId: agent.levelId,
            limitText: agent.limitText,
            until: sidecarDate(millis: agent.untilMillis),
            reason: agent.reason,
            replaces: agent.replaces,
            replacesUntil: sidecarDate(millis: agent.replacesUntilMillis),
            way: agent.way.map { TeamSessionsScreen.Way($0) }
        )
    }
}

enum ApprovalSessionWords {
    /// Who wants what, as the page's first line; nil for a session that isn't
    /// on this device, of which the facts warn.
    static func wants(_ session: ApprovalSession) -> String? {
        guard !session.sessionName.isEmpty else { return nil }
        return sidecarText(
            "agent_access_wants", TeamSessionsWords.who(session.personName, session.deviceName),
            sidecarName(session.sessionName)
        )
    }

    /// In place of the request's own lines, which are in the log's words.
    static func facts(_ session: ApprovalSession) -> [KitFact] {
        [
            session.sessionName.isEmpty
                ? KitFact(
                    label: sidecarText("agent_access_agent"), value: sidecarText("agent_access_agent_unknown"),
                    tone: .caution
                )
                : KitFact(label: sidecarText("agent_access_agent"), value: sidecarName(session.sessionName)),
            session.deviceName.isEmpty
                ? nil : KitFact(label: sidecarText("approval_field_device"), value: sidecarName(session.deviceName)),
            KitFact(
                label: sidecarText("approval_field_access"),
                // a level that this build has no words for is named all the same
                value: TeamSessionsWords.level(session.levelId) ?? sidecarName(session.levelId)
            ),
            session.isPrompt && !session.limitText.isEmpty ? KitFact(label: sidecarText("agent_access_limit"), value: session.limitText) : nil,
            session.until.map {
                KitFact(label: sidecarText("approval_field_until"), value: TeamProjectsWords.date($0))
            },
        ].compactMap { $0 }
    }

    /// The request's lines that nothing else on the page says: who it is for
    /// too, where the person has no name. A reason is somebody else's words: in a
    /// box, as text.
    static func lines(_ session: ApprovalSession, _ lines: [ApprovalLine]) -> [ApprovalLine] {
        let said = [SdkSidecarApprovalFieldTarget, SdkSidecarApprovalFieldAccess, SdkSidecarApprovalFieldUntil]
            + (session.personName.isEmpty ? [] : [SdkSidecarApprovalFieldFor])
        return lines.filter { !said.contains($0.id) }.map { line in
            guard line.id == SdkSidecarApprovalFieldReason else { return line }
            return ApprovalLine(
                id: line.id, name: line.name, values: line.values, text: line.text, isOutside: true,
                entryNumber: line.entryNumber, before: line.before, isChange: line.isChange
            )
        }
    }

    /// What bounds the tasks that it lets them give, and whose sign-in works on
    /// them: each said again here, though the person agreed to it before.
    static func bounds(_ session: ApprovalSession) -> [String] {
        guard session.isPrompt else { return [] }
        guard let way = session.way, !way.id.isEmpty else { return [sidecarText("agent_access_limit_note_yours")] }
        return [
            way.boundId == SdkSidecarAgentBoundSpend ? sidecarText("agent_access_limit_note_yours") : nil,
            TeamSessionsWords.bound(way),
            way.id == SdkSidecarAgentWayProgram
                ? sidecarText("agent_access_way_program_terms", sidecarName(way.harnessName)) : nil,
        ].compactMap { $0 }
    }

    /// What an approval ends; nil for nothing.
    static func replaces(_ session: ApprovalSession) -> String? {
        guard session.replaces else { return nil }
        return sidecarText("agent_access_replaces_theirs", session.replacesUntil.map(TeamProjectsWords.date) ?? "")
    }
}

/// What an approval ends, and what the teammate gets and doesn't get by it. Both
/// stand directly over Approve, whole.
struct ApprovalSessionPromise: View {
    let session: ApprovalSession

    var body: some View {
        if let replaces = ApprovalSessionWords.replaces(session) {
            KitPlainText(text: replaces)
        }
        ForEach(ApprovalSessionWords.bounds(session), id: \.self) { KitPlainText(text: $0) }
        if session.isPrompt {
            KitPlainText(text: sidecarText("agent_access_cant_yours"))
        }
    }
}
