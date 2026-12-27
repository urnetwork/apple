//
//  TeamProjectsController.swift
//  URnetwork
//
//  The repositories that the Team's people show each other, and who may open
//  one of the person's own (sdk, sidecar_team_projects_view_controller.go). What
//  may be asked, by whom and for how long is decided there. Names, descriptions
//  and reasons are other people's words: text, and never a link.
//

import Foundation
import URnetworkSdk

struct TeamProjectsScreen: SidecarScreenValue {
    struct Project: Identifiable, Equatable {
        let id: String
        var name = ""
        /// the owner's own words
        var about = ""
        /// whose it is, "" where the network has no address of them
        var personName = ""
        /// the device where requests are answered
        var answeredOnName = ""
        /// an SdkSidecarTeamProject*
        var stateId = SdkSidecarTeamProjectNone
        /// an SdkSidecarAccess*, and until when, nil for no end
        var accessId = ""
        var until: Date?
        var answerUntil: Date?
        var canAsk = false
        var isClosed = false
        var canTakeBack = false
        var isTakingBack = false

        /// They can read it now, and so see its rules for folders.
        var isOpen: Bool { [SdkSidecarTeamProjectAllowed, SdkSidecarTeamProjectOwn].contains(stateId) }
    }

    /// The sheet that asks. `id` is this opening's own, which each of its calls
    /// names.
    struct Ask: Identifiable, Equatable {
        let id: Int64
        /// nil once it isn't shown any more
        var project: Project?
        /// an SdkSidecarTeamStep*
        var stateId = SdkSidecarTeamStepEdit
        var accessIds: [String] = []
        var accessId = ""
        var hourChoices: [Int64] = []
        var hours: Int64 = 0
        var reason = ""
        var isReasonTooLong = false
        var canSend = false
        /// a yes takes the place of the access that they have, until then, nil
        /// for no end
        var replaces = false
        var replacesUntil: Date?
        /// an SdkSidecarTeamProjectError*, "" for none
        var errorId = ""

        var isSending: Bool { stateId == SdkSidecarTeamStepSending }
    }

    /// Whether the Team sees one repository, and who may open it.
    struct Page: Equatable {
        let id: String
        /// an SdkSidecarRead*
        var readId = SdkSidecarReadLoading
        /// this device decides about it; else `answeredOnName` does
        var canManage = false
        var answeredOnName = ""
        var isShown = false
        var canShow = false
        var isChanging = false
        var access: [Access] = []
        /// the question before one ends
        var end: End?
    }

    struct Access: Identifiable, Equatable {
        let id: String
        var personName = ""
        var deviceName = ""
        var isOneDevice = false
        var accessId = ""
        var until: Date?
        var isEnding = false
    }

    struct End: Identifiable, Equatable {
        let id: Int64
        let access: Access
    }

    /// What came of the last act: `errorId` "" where it was done.
    struct Notice: Equatable {
        /// an SdkSidecarTeamProjectAct*, and an SdkSidecarTeamProjectError*
        let actId: String
        var errorId = ""
        var personName = ""
        var answeredOnName = ""

        var isDone: Bool { errorId.isEmpty }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var projects: [Project] = []
    var hasMore = false
    var offersSearch = false
    /// nothing is like what was searched
    var hasNoMatch = false
    var ask: Ask?
    var page: Page?
    var notice: Notice?

    /// The Team has none of this any more, or the person isn't in it.
    var isGone: Bool { shown.body == .unavailable || shown.body == .notAllowed }
}

/// Each act here is the person's own tap: no link, no notification, no intent
/// and no agent leads to one.
final class TeamProjectsController: SidecarScreenController {
    private let projects: SdkSidecarTeamProjectsViewController

    init?(_ source: SidecarSource) {
        guard let projects = source.sidecar.openTeamProjectsViewController(source.api) else { return nil }
        self.projects = projects
    }

    /// For one repository's own page. `name` is what the Team reads once it is
    /// shown to them: the name that the page has.
    convenience init?(_ source: SidecarSource, repositoryId: String, name: String) {
        self.init(source)
        projects.openPage(repositoryId, name: name)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = projects.add(TeamProjectsChanges(changed))
        return { sub?.close() }
    }

    func start() { projects.start() }
    func stop() { projects.stop() }
    func close() { projects.close() }

    func read(after held: TeamProjectsScreen?) -> TeamProjectsScreen? {
        guard let snapshot = projects.getSnapshot(), snapshot.version != held?.version else { return nil }
        return TeamProjectsScreen(snapshot)
    }

    // MARK: what the person does. Each returns at once

    func refresh() { projects.refresh() }
    func loadMore() { projects.loadMore() }
    func search(_ query: String) { projects.setQuery(query) }
    func startAsk(_ project: TeamProjectsScreen.Project) { projects.startAsk(project.id) }
    func setAccess(_ accessId: String, of ask: TeamProjectsScreen.Ask) { projects.setAskAccess(ask.id, accessId: accessId) }
    func setHours(_ hours: Int64, of ask: TeamProjectsScreen.Ask) { projects.setAskHours(ask.id, hours: hours) }
    func setReason(_ reason: String, of ask: TeamProjectsScreen.Ask) { projects.setAskReason(ask.id, reason: reason) }
    func send(_ ask: TeamProjectsScreen.Ask) { projects.sendAsk(ask.id) }
    func closeAsk() { projects.closeAsk() }
    func takeBack(_ project: TeamProjectsScreen.Project) { projects.takeBack(project.id) }
    func setShown(_ isShown: Bool) { projects.setShown(isShown) }
    func askEnd(of access: TeamProjectsScreen.Access) { projects.askEnd(access.id) }
    func cancelEnd() { projects.cancelEnd() }
    func confirm(_ end: TeamProjectsScreen.End) { projects.confirmEnd(end.id) }
    func dismissNotice() { projects.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class TeamProjectsChanges: NSObject, SdkSidecarTeamProjectsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamProjectsChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension TeamProjectsScreen {
    init(_ snapshot: SdkSidecarTeamProjectsSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        projects = sidecarValues(snapshot.projects?.len(), { snapshot.projects?.get($0) }, Project.init)
        hasMore = snapshot.moreProjects
        offersSearch = snapshot.sizeId == SdkSidecarSizeMedium || snapshot.sizeId == SdkSidecarSizeLarge
        hasNoMatch = snapshot.matchCount == 0 && !snapshot.query.isEmpty
        ask = snapshot.ask.map(Ask.init)
        page = snapshot.page.map(Page.init)
        notice = snapshot.notice.map {
            Notice(
                actId: $0.actId, errorId: $0.errorId, personName: $0.personName, answeredOnName: $0.answeredOnName
            )
        }
    }
}

private extension TeamProjectsScreen.Project {
    init(_ project: SdkSidecarTeamProject) {
        self.init(
            id: project.key,
            name: project.name,
            about: project.description,
            personName: project.personName,
            answeredOnName: project.answeredOnName,
            stateId: project.stateId,
            accessId: project.accessId,
            until: sidecarDate(millis: project.untilMillis),
            answerUntil: sidecarDate(millis: project.answerUntilMillis),
            canAsk: project.canAsk,
            isClosed: project.closed,
            canTakeBack: project.canTakeBack,
            isTakingBack: project.isTakingBack
        )
    }
}

private extension TeamProjectsScreen.Ask {
    init(_ ask: SdkSidecarTeamProjectAsk) {
        self.init(
            id: ask.id_,
            project: ask.project.map(TeamProjectsScreen.Project.init),
            stateId: ask.stateId,
            accessIds: ask.accessIds.map(sidecarStrings) ?? [],
            accessId: ask.accessId,
            hourChoices: (0..<(ask.hourChoices?.len() ?? 0)).compactMap { ask.hourChoices?.get($0) },
            hours: ask.hours,
            reason: ask.reason,
            isReasonTooLong: ask.reasonTooLong,
            canSend: ask.canSend,
            replaces: ask.replaces,
            replacesUntil: sidecarDate(millis: ask.replacesUntilMillis),
            errorId: ask.errorId
        )
    }
}

private extension TeamProjectsScreen.Page {
    init(_ page: SdkSidecarTeamProjectPage) {
        self.init(
            id: page.key,
            readId: page.readId,
            canManage: page.canManage,
            answeredOnName: page.answeredOnName,
            isShown: page.shown,
            canShow: page.canShow,
            isChanging: page.isChanging,
            access: sidecarValues(page.access?.len(), { page.access?.get($0) }, TeamProjectsScreen.Access.init),
            end: page.end.flatMap { end in
                end.access.map { TeamProjectsScreen.End(id: end.id_, access: TeamProjectsScreen.Access($0)) }
            }
        )
    }
}

private extension TeamProjectsScreen.Access {
    init(_ access: SdkSidecarTeamProjectAccess) {
        self.init(
            id: access.key,
            personName: access.personName,
            deviceName: access.deviceName,
            isOneDevice: access.oneDevice,
            accessId: access.accessId,
            until: sidecarDate(millis: access.untilMillis),
            isEnding: access.isEnding
        )
    }
}
