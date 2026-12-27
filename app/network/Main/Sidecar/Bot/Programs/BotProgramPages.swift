//
//  BotProgramPages.swift
//  URnetwork
//
//  The pages of the Bot's programs, templates and skills (DESIGN-UI T13 to
//  T18, T25, T50 to T59), and where each opens.
//

import SwiftUI
import URnetworkSdk

/// The ones that open over the list, or over what another area shows.
enum BotProgramPage: Hashable {
    /// one program (T14), from outside the list
    case program(String)
    /// the plan of its run (T25)
    case plan(programId: String, runId: String)
    case schedule(programId: String)
    case export(programId: String)
    case share(programId: String)
    case importFile
    /// the model, the mentor and the fallback of its next version (T4)
    case model(programId: String)
    /// who reviews its deliveries (T69)
    case reviewer(programId: String)
    /// the same of one agent, "" for all of them
    case agentReviewer(name: String)
    /// what went wrong with it, among what is left open (T35)
    case problem(programId: String, itemId: String)
    // of the template it was installed from
    case templateChecks(programId: String)
    case templateReport(programId: String)
    case templateUpdate(programId: String)
    case templateDrafts(programId: String)
    /// a skill from a link, "" for one that is typed there (T56)
    case skillLink(String)
    /// an import with other values, as a copy of it (T56)
    case skillCopy(name: String)
    /// one import (T57)
    case skillImport(String)
    // Go apps, by a row's key, a folder or a file in it
    /// all of them, where the programs fill the page
    case goApps
    case goApp(String)
    /// its source and its build (T73)
    case goAppSource(key: String)
    /// what it printed on one device, "" for this one (T76)
    case goAppLog(key: String, deviceId: String, deviceName: String)
}

/// Where the pages of programs lead beyond themselves.
struct BotProgramLinks {
    var open: (BotRoute) -> Void = { _ in }
    /// T1 with this run
    var run: (_ runId: String, _ name: String) -> Void = { _, _ in }
    /// T1 with this session
    var session: (_ agentId: String) -> Void = { _ in }
    /// what the Bot remembers (T30)
    var memory: () -> Void = {}
}

struct BotProgramsArea: View {
    /// a run opens T1 by its session
    @StateObject private var sessions = BotHolder(BotSessionsController.init)

    let route: BotRoute
    let open: (BotRoute) -> Void
    /// leaves this page, for the ones that end, with what comes in its place
    let onClose: (_ next: BotRoute?) -> Void
    /// T1 with this session
    let onSession: (_ agentId: String) -> Void
    let onMemory: () -> Void
    let onPrivacy: () -> Void
    /// a page of Account, in its own tab
    let onAccount: (SidecarAccountRoute) -> Void

    var body: some View {
        page
            .modifier(BotSessionOpening(screen: sessions.screen, controller: sessions.controller, onOpen: onSession))
            .modifier(BotPlaceFollowing { host, isShown, _ in
                sessions.follow(host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: isShown)
            })
    }

    private var links: BotProgramLinks {
        BotProgramLinks(
            open: open,
            run: { sessions.controller?.openRun($0, label: $1) },
            session: onSession,
            memory: onMemory
        )
    }

    private var goAppLinks: GoAppLinks {
        GoAppLinks(
            open: open, approvals: { onAccount(.approvals(.pending)) }, moveStorage: { onAccount(.storage(.move)) }
        )
    }

    /// In the place of the page that made it.
    private func openImport(_ id: String) {
        onClose(.programPage(.skillImport(id)))
    }

    @ViewBuilder
    private var page: some View {
        switch route {
        case .programs:
            BotProgramsView(links: links)
        case .templates:
            BotTemplatesView(onAccount: { open(.account($0)) }) { onClose(.programPage(.program($0))) }
        case .skills:
            BotSkillsView(links: links)
        case .plan(let agentId, let runId):
            BotPlanView(of: .run(agentId: agentId, runId: runId), onRun: nil)
        case .programPage(let page):
            self.page(page)
        default:
            // drawn by BotArea
            EmptyView()
        }
    }

    @ViewBuilder
    private func page(_ page: BotProgramPage) -> some View {
        switch page {
        case .program(let programId):
            BotProgramView(programId: programId, links: links)
        case .plan(let programId, let runId):
            BotPlanView(of: .program(programId: programId, runId: runId)) { links.run(runId, $0) }
        case .problem(let programId, let itemId):
            BotLeftOpenView(
                at: BotLeftOpenAt(programId: programId, itemId: itemId), onPrivacy: onPrivacy,
                onDraft: { links.open(.file($0)) }, onSession: onSession, onUnsaved: { links.open(.unsavedWork) },
                onGitName: { links.open(.account(.agents(.git(isAskingName: true)))) }
            )
        case .schedule(let programId):
            BotScheduleView(programId: programId, onDone: { onClose(nil) })
        case .export(let programId):
            BotArchiveView(programId: programId, isSharing: false, onDone: { onClose(nil) })
        case .share(let programId):
            BotArchiveView(programId: programId, isSharing: true, onDone: { onClose(nil) })
        case .importFile:
            BotImportView(onAdded: { onClose(.programPage(.program($0))) }, onImported: openImport)
        case .model(let programId):
            BotProgramModelView(programId: programId, links: links, onDone: { onClose(nil) })
        case .reviewer(let programId):
            BotReviewerView(of: .program(programId))
        case .agentReviewer(let name):
            BotReviewerView(of: name.isEmpty ? .everyone : .agent(name))
        case .templateChecks(let programId):
            BotTemplateResultsView(programId: programId, isReport: false)
        case .templateReport(let programId):
            BotTemplateResultsView(programId: programId, isReport: true)
        case .templateUpdate(let programId):
            BotTemplateChangeView(
                of: .update(programId: programId), onAccount: { open(.account($0)) }, onDone: { onClose(nil) }
            )
        case .templateDrafts(let programId):
            BotTemplateChangeView(
                of: .drafts(programId: programId), onAccount: { open(.account($0)) }, onDone: { onClose(nil) }
            )
        case .skillLink(let link):
            BotSkillGetView(of: .link(link), onOpen: openImport)
        case .skillCopy(let name):
            BotSkillGetView(of: .copy(name: name, isFeatured: false), onOpen: openImport)
        case .skillImport(let id):
            BotSkillImportView(id: id, links: links) { onClose(nil) }
        case .goApps:
            GoAppsView { open(.programPage(.goApp($0))) }
        case .goApp(let key):
            GoAppView(key: key, links: goAppLinks)
        case .goAppSource(let key):
            GoAppSourceView(key: key, links: goAppLinks)
        case .goAppLog(let key, let deviceId, let deviceName):
            GoAppLogView(key: key, deviceId: deviceId, deviceName: deviceName)
        }
    }
}
