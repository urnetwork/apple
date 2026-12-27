//
//  TeamSessionsController.swift
//  URnetwork
//

import Foundation
import URnetworkSdk

/// Each act here is the person's own tap: no link, no notification, no intent
/// and no agent leads to one. A task that nobody is sure of isn't sent again
/// by itself, and an answer goes to nobody by itself.
final class TeamSessionsController: SidecarScreenController {
    private let sessions: SdkSidecarTeamAgentsViewController

    init?(_ source: SidecarSource) {
        guard let sessions = source.sidecar.openTeamAgentsViewController(source.api) else { return nil }
        self.sessions = sessions
    }

    /// For the page of one of the person's own.
    convenience init?(_ source: SidecarSource, name: String) {
        self.init(source)
        sessions.openPage(name)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = sessions.add(TeamSessionsChanges(changed))
        return { sub?.close() }
    }

    func start() { sessions.start() }
    func stop() { sessions.stop() }
    func close() { sessions.close() }

    func read(after held: TeamSessionsScreen?) -> TeamSessionsScreen? {
        guard let snapshot = sessions.getSnapshot(), snapshot.version != held?.version else { return nil }
        return TeamSessionsScreen(snapshot)
    }

    // MARK: what the person does. Each returns at once

    func refresh() { sessions.refresh() }
    func loadMore() { sessions.loadMore() }
    func search(_ query: String) { sessions.setQuery(query) }
    func startAsk(_ session: TeamSessionsScreen.Session) { sessions.startAsk(session.id) }
    func setLevel(_ levelId: String, of ask: TeamSessionsScreen.Ask) { sessions.setAskLevel(ask.id, levelId: levelId) }
    func setHours(_ hours: Int64, of ask: TeamSessionsScreen.Ask) { sessions.setAskHours(ask.id, hours: hours) }
    func setLimit(_ usd: Int64, of ask: TeamSessionsScreen.Ask) { sessions.setAskLimit(ask.id, limitUsd: usd) }
    func setReason(_ reason: String, of ask: TeamSessionsScreen.Ask) { sessions.setAskReason(ask.id, reason: reason) }
    func send(_ ask: TeamSessionsScreen.Ask) { sessions.sendAsk(ask.id) }
    func closeAsk() { sessions.closeAsk() }
    func takeBack(_ session: TeamSessionsScreen.Session) { sessions.takeBack(session.id) }
    func openUse(_ session: TeamSessionsScreen.Session) { sessions.openUse(session.id) }
    func closeUse() { sessions.closeUse() }
    func sendTask(_ text: String, to use: TeamSessionsScreen.Use) { sessions.sendTask(use.id, text: text) }
    func stopTask(_ use: TeamSessionsScreen.Use) { sessions.stopTask(use.id) }
    /// To whoever asked for it, all of it.
    func sendAnswer(_ outgoing: TeamSessionsScreen.Outgoing) { sessions.sendAnswer(outgoing.id) }
    func keepAnswer(_ outgoing: TeamSessionsScreen.Outgoing) { sessions.keepAnswer(outgoing.id) }
    func askGiveUp(_ session: TeamSessionsScreen.Session) { sessions.askGiveUp(session.id) }
    /// Turning it on agrees to the way that is picked.
    func setShown(_ isShown: Bool) { sessions.setShown(isShown) }
    func set(_ way: TeamSessionsScreen.Way) { sessions.setWay(way.id) }
    func askEnd(of access: TeamSessionsScreen.Access) { sessions.askEnd(access.id) }
    func cancelEnd() { sessions.cancelEnd() }
    func confirm(_ end: TeamSessionsScreen.End) { sessions.confirmEnd(end.id) }
    func dismissNotice() { sessions.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class TeamSessionsChanges: NSObject, SdkSidecarTeamAgentsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamAgentsChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension TeamSessionsScreen {
    init(_ snapshot: SdkSidecarTeamAgentsSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        sessions = sidecarValues(snapshot.agents?.len(), { snapshot.agents?.get($0) }, Session.init)
        hasMore = snapshot.moreAgents
        offersSearch = snapshot.sizeId == SdkSidecarSizeMedium || snapshot.sizeId == SdkSidecarSizeLarge
        hasNoMatch = snapshot.matchCount == 0 && !snapshot.query.isEmpty
        isClosedByRules = snapshot.rulesId == SdkSidecarTeamAgentRulesClosed
        canChangeRules = snapshot.canChangeRules
        ask = snapshot.ask.map(Ask.init)
        use = snapshot.use.flatMap(Use.init)
        page = snapshot.page.map(Page.init)
        end = snapshot.end.map {
            End(id: $0.id_, isOwnAccess: $0.isOwnAccess, personName: $0.personName, deviceName: $0.deviceName)
        }
        outgoing = snapshot.page.map { page in
            sidecarValues(page.answers?.len(), { page.answers?.get($0) }, Outgoing.init)
        } ?? []
        notice = snapshot.notice.map {
            Notice(
                actId: $0.actId, errorId: $0.errorId, personName: $0.personName, answeredOnName: $0.answeredOnName
            )
        }
    }
}

private extension TeamSessionsScreen.Session {
    init(_ agent: SdkSidecarTeamAgent) {
        self.init(
            id: agent.key,
            name: agent.name,
            groupId: agent.groupKey,
            harnessName: agent.harnessName,
            personName: agent.personName,
            deviceName: agent.deviceName,
            stateId: agent.stateId,
            workId: agent.workId,
            levelId: agent.levelId,
            until: sidecarDate(millis: agent.untilMillis),
            limitText: agent.limitText,
            answerUntil: sidecarDate(millis: agent.answerUntilMillis),
            isClosed: agent.closed,
            canAsk: agent.canAsk,
            canOpen: agent.canOpen,
            canTakeBack: agent.canTakeBack,
            isTakingBack: agent.isTakingBack,
            isOfOtherHarness: agent.otherHarness
        )
    }
}

extension TeamSessionsScreen.Way {
    init(_ way: SdkSidecarTeamAgentWay) {
        self.init(
            id: way.id_, boundId: way.boundId, taskCount: way.taskCount, taskMinutes: way.taskMinutes,
            harnessName: way.harnessName
        )
    }
}

private extension TeamSessionsScreen.Ask {
    init(_ ask: SdkSidecarTeamAgentAsk) {
        self.init(
            id: ask.id_,
            session: ask.agent.map(TeamSessionsScreen.Session.init),
            stateId: ask.stateId,
            levelIds: ask.levelIds.map(sidecarStrings) ?? [],
            levelId: ask.levelId,
            hourChoices: (0..<(ask.hourChoices?.len() ?? 0)).compactMap { ask.hourChoices?.get($0) },
            hours: ask.hours,
            limitChoices: (0..<(ask.limitChoices?.len() ?? 0)).compactMap { ask.limitChoices?.get($0) },
            limitUsd: ask.limitUsd,
            reason: ask.reason,
            isReasonTooLong: ask.reasonTooLong,
            canSend: ask.canSend,
            replaces: ask.replaces,
            replacesUntil: sidecarDate(millis: ask.replacesUntilMillis),
            errorId: ask.errorId
        )
    }
}

private extension TeamSessionsScreen.Use {
    init?(_ use: SdkSidecarTeamAgentUse) {
        guard let agent = use.agent else { return nil }
        self.init(
            id: use.id_,
            session: TeamSessionsScreen.Session(agent),
            stateId: use.stateId,
            canSend: use.canSend,
            isSending: use.isSending,
            canStop: use.canStop,
            isStopping: use.isStopping,
            sentCount: use.sentCount,
            heldId: use.heldId,
            way: use.way.map { TeamSessionsScreen.Way($0) },
            answer: use.answer.map { TeamSessionsScreen.Answer(stateId: $0.stateId, text: $0.text) }
        )
    }
}

private extension TeamSessionsScreen.Page {
    init(_ page: SdkSidecarTeamAgentPage) {
        self.init(
            harnessName: page.harnessName,
            readId: page.readId,
            canManage: page.canManage,
            answeredOnName: page.answeredOnName,
            isShown: page.shown,
            canShow: page.canShow,
            showReasonId: page.showReasonId,
            isChanging: page.isChanging,
            ways: sidecarValues(page.ways?.len(), { page.ways?.get($0) }) { TeamSessionsScreen.Way($0) },
            wayId: page.wayId,
            canChooseWay: page.canChooseWay,
            isWayChanged: page.wayChanged,
            access: sidecarValues(page.access?.len(), { page.access?.get($0) }) {
                TeamSessionsScreen.Access(
                    id: $0.key, personName: $0.personName, deviceName: $0.deviceName, levelId: $0.levelId,
                    until: sidecarDate(millis: $0.untilMillis), spentText: $0.spentText, limitText: $0.limitText,
                    boundId: $0.boundId, taskUsedCount: $0.taskUsedCount, taskCount: $0.taskCount,
                    isWorking: $0.isWorking, isEnding: $0.isEnding
                )
            }
        )
    }
}

extension TeamSessionsScreen.Outgoing {
    init(_ answer: SdkSidecarTeamAgentWaitingAnswer) {
        self.init(
            id: answer.id_,
            sessionName: answer.agentName,
            personName: answer.personName,
            task: answer.taskText,
            text: answer.text,
            until: sidecarDate(millis: answer.untilMillis),
            canSend: answer.canSend && answer.blockedId.isEmpty,
            blockedId: answer.blockedId,
            isSending: answer.isSending,
            isKeeping: answer.isKeeping
        )
    }
}
