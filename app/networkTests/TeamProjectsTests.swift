//
//  TeamProjectsTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The repositories that a Team's people show each other: finding one, asking
/// for access, answering, and ending it.
struct TeamProjectsTests {

    private let at = Date(timeIntervalSince1970: 1_800_000_000)

    private func project(_ stateId: String, _ change: (inout TeamProjectsScreen.Project) -> Void = { _ in }) -> TeamProjectsScreen.Project {
        var project = TeamProjectsScreen.Project(id: "0190a1", name: "notes", stateId: stateId)
        change(&project)
        return project
    }

    // MARK: the list

    @Test func eachStateHasItsWords() {
        #expect(TeamProjectsWords.state(project(SdkSidecarTeamProjectNone)) == nil)
        #expect(TeamProjectsWords.state(project(SdkSidecarTeamProjectNone) { $0.isClosed = true })
            == sidecarText("repo_access_closed"))
        #expect(TeamProjectsWords.state(project(SdkSidecarTeamProjectApproved)) == sidecarText("repo_access_approved"))
        #expect(TeamProjectsWords.state(project(SdkSidecarTeamProjectDenied)) == sidecarText("repo_access_denied"))
        #expect(TeamProjectsWords.state(project(SdkSidecarTeamProjectExpired)) == sidecarText("repo_access_expired"))
        #expect(TeamProjectsWords.state(project(SdkSidecarTeamProjectEnded)) == sidecarText("repo_access_ended"))
        #expect(TeamProjectsWords.state(project(SdkSidecarTeamProjectOwn)) == sidecarText("bot_file_yours"))
        #expect(TeamProjectsWords.state(project("a newer state")) == nil)
    }

    @Test func oneThatWaitsSaysUntilWhenAndWhereItIsAnswered() {
        let waits = project(SdkSidecarTeamProjectWaiting) {
            $0.answerUntil = at
            $0.answeredOnName = "Office Mac"
        }
        let asked = sidecarText("repo_access_waiting", TeamProjectsWords.date(at))
        let answered = sidecarText("repo_access_answered_on", sidecarName("Office Mac"))
        #expect(TeamProjectsWords.state(waits) == asked + " " + answered)
        // a device without a name is left out
        #expect(TeamProjectsWords.state(project(SdkSidecarTeamProjectWaiting) { $0.answerUntil = at }) == asked)
    }

    @Test func accessSaysWhatAndUntilWhen() {
        let reads = project(SdkSidecarTeamProjectAllowed) { $0.accessId = SdkSidecarAccessReader }
        #expect(TeamProjectsWords.state(reads) == sidecarText("team_rule_way_read"))
        let until = project(SdkSidecarTeamProjectAllowed) {
            $0.accessId = SdkSidecarAccessWriter
            $0.until = at
        }
        #expect(TeamProjectsWords.state(until)?.contains(sidecarText("team_rule_way_write")) == true)
        #expect(TeamProjectsWords.state(until)?.contains(TeamProjectsWords.date(at)) == true)
        #expect(TeamProjectsWords.access("a newer way") == nil)
    }

    /// What somebody else wrote takes one line, however they wrote it.
    @Test func aDescriptionTakesOneLine() {
        #expect(TeamProjectsWords.about("  \n ") == nil)
        #expect(TeamProjectsWords.about("one\ntwo") == sidecarName("one two"))
        let long = TeamProjectsWords.about(String(repeating: "a", count: 300))
        #expect(long?.contains("…") == true)
        #expect((long?.count ?? 0) < 100)
    }

    // MARK: the sheet that asks

    @Test func whatAYesReplacesIsAlwaysSaid() {
        var ask = TeamProjectsScreen.Ask(id: 1, project: project(SdkSidecarTeamProjectAllowed))
        #expect(TeamProjectsWords.replaces(ask) == nil)
        ask.replaces = true
        #expect(TeamProjectsWords.replaces(ask) == sidecarText("repo_access_replaces_yours_open"))
        ask.replacesUntil = at
        #expect(TeamProjectsWords.replaces(ask) == sidecarText("repo_access_replaces_yours", TeamProjectsWords.date(at)))
    }

    @Test func eachTimeThatIsOfferedHasItsWords() {
        #expect([1, 24, 168, 720].allSatisfy { TeamProjectsWords.hours($0) != nil })
        #expect(TeamProjectsWords.hours(2) == nil)
    }

    // MARK: what came of it

    /// Nobody knows whether it was done: it is neither done nor failed.
    @Test func anActThatNobodyIsSureOfIsNotDone() {
        let unsure = TeamProjectsScreen.Notice(
            actId: SdkSidecarTeamProjectActEnd, errorId: SdkSidecarTeamProjectErrorUnsure, personName: "ada@example.com"
        )
        #expect(!unsure.isDone)
        #expect(TeamProjectsWords.notice(unsure) == sidecarText("repo_access_error_unsure"))
        let done = TeamProjectsScreen.Notice(actId: SdkSidecarTeamProjectActEnd, personName: "ada@example.com")
        #expect(TeamProjectsWords.notice(done)
            == sidecarText("repo_access_end_done", TeamWords.person("ada@example.com")))
    }

    @Test func aRefusalSaysWhy() {
        #expect(TeamProjectsWords.error(SdkSidecarTeamProjectErrorElsewhere, answeredOnName: "Office Mac")
            == sidecarText("repo_access_error_elsewhere", sidecarName("Office Mac")))
        #expect(TeamProjectsWords.error(SdkSidecarTeamProjectErrorElsewhere, answeredOnName: "")
            == sidecarText("repo_access_error_gone"))
        #expect(TeamProjectsWords.error("a newer reason", answeredOnName: "") == sidecarText("filelink_error_failed"))
    }

    // MARK: a repository's own page

    @Test func theAccessOfAnotherRepositoryNeverShows() {
        var screen = TeamProjectsScreen()
        #expect(RepositoryAccess.screen(screen, of: "a") == nil)
        screen.page = TeamProjectsScreen.Page(id: "b")
        #expect(RepositoryAccess.screen(screen, of: "a") == nil)
        #expect(RepositoryAccess.screen(screen, of: "b") != nil)
    }

    @Test func aPersonsAccessSaysUntilWhenAndForWhichDevice() {
        var access = TeamProjectsScreen.Access(id: "k", personName: "ada@example.com", accessId: SdkSidecarAccessReader)
        #expect(TeamProjectsWords.facts(access)?.contains(sidecarText("approvals_lasting_no_end")) == true)
        access.isOneDevice = true
        access.deviceName = "Tablet"
        #expect(TeamProjectsWords.facts(access)?.contains(sidecarText("repo_access_one_device", sidecarName("Tablet"))) == true)
        #expect(TeamProjectsWords.who("", "Tablet") == sidecarName("Tablet"))
        #expect(TeamProjectsWords.who("ada@example.com", "Tablet") == TeamWords.person("ada@example.com"))
    }

    // MARK: the teammate's request

    private func asked(_ change: (inout ApprovalAccess) -> Void = { _ in }) -> ApprovalAccess {
        var access = ApprovalAccess(
            personName: "ada@example.com", deviceName: "Tablet", projectName: "notes", accessId: SdkSidecarAccessReader,
            askedUntil: at
        )
        change(&access)
        return access
    }

    private func line(_ id: String, _ text: String) -> ApprovalLine {
        ApprovalLine(id: id, name: "", values: [], text: text, isOutside: false, entryNumber: 0, before: "", isChange: false)
    }

    @Test func theFirstLineSaysWhoWantsWhat() {
        #expect(ApprovalAccessWords.wants(asked())
            == sidecarText("repo_access_wants", sidecarAddress("ada@example.com"), sidecarName("notes")))
        #expect(ApprovalAccessWords.wants(asked { $0.personName = "" })
            == sidecarText("repo_access_wants", sidecarName("Tablet"), sidecarName("notes")))
        // without the names the request's own lines say it
        for unnamed in [asked { $0.projectName = "" }, asked { $0.accessId = "a newer way" }] {
            #expect(ApprovalAccessWords.wants(unnamed) == nil)
            #expect(ApprovalAccessWords.facts(unnamed).isEmpty)
        }
    }

    /// Nothing of a request is left out but what the page says another way.
    @Test func everyOtherLineOfTheRequestStays() {
        let lines = [
            line(SdkSidecarApprovalFieldTarget, "notes"), line(SdkSidecarApprovalFieldAccess, "reader"),
            line(SdkSidecarApprovalFieldFor, "ada@example.com"), line(SdkSidecarApprovalFieldUntil, "1"),
            line(SdkSidecarApprovalFieldReason, "https://example.com"), line("a newer line", "x"),
        ]
        let named = ApprovalAccessWords.lines(asked(), lines)
        #expect(named.map(\.id) == [SdkSidecarApprovalFieldReason, "a newer line"])
        // somebody else wrote the reason: a box of its own, and no link
        #expect(named.first?.isOutside == true)
        // the device's name says nothing of who it is for
        let nobody = ApprovalAccessWords.lines(asked { $0.personName = "" }, lines)
        #expect(nobody.map(\.id) == [SdkSidecarApprovalFieldFor, SdkSidecarApprovalFieldReason, "a newer line"])
        let unnamed = ApprovalAccessWords.lines(asked { $0.projectName = "" }, lines)
        #expect(unnamed.count == lines.count - 1)
        #expect(!unnamed.contains { $0.id == SdkSidecarApprovalFieldUntil })
    }

    @Test func whatAnApprovalEndsIsAlwaysSaid() {
        #expect(ApprovalAccessWords.replaces(asked()) == nil)
        let writer = asked {
            $0.replaces = true
            $0.replacesAccessId = SdkSidecarAccessWriter
        }
        #expect(ApprovalAccessWords.replaces(writer)
            == sidecarText("repo_access_replaces_theirs_open", sidecarText("team_rule_way_write")))
        let unknown = asked {
            $0.replaces = true
            $0.replacesAccessId = "newer"
            $0.replacesUntil = at
        }
        #expect(ApprovalAccessWords.replaces(unknown)
            == sidecarText("repo_access_replaces_theirs", sidecarName("newer"), TeamProjectsWords.date(at)))
    }

    /// The person's own choice of less time is the same request, and what
    /// changes in it is not.
    @Test func lessTimeIsTheSameRequest() {
        #expect(asked { $0.hours = 1 }.asked == asked().asked)
        #expect(asked { $0.accessId = SdkSidecarAccessWriter }.asked != asked().asked)
        #expect(asked { $0.replaces = true }.asked != asked().asked)
    }
}
