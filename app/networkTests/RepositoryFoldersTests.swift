//
//  RepositoryFoldersTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Who may change files in which folders of a repository (owner decisions 1593
/// and 1595): a rule that says less than it does would mislead a person about
/// their own files.
struct RepositoryFoldersTests {
    typealias Screen = RepositoryFoldersScreen
    typealias Words = RepositoryFoldersWords

    private let ann = Screen.Who(id: "p", kindId: SdkSidecarFoldersWhoPerson, name: "Ann")

    // MARK: whom it is about

    /// Somebody who names themselves "Every server" is still a person.
    @Test func everyKindHasANameOfItsOwn() {
        let all = [
            SdkSidecarFoldersWhoEveryone, SdkSidecarFoldersWhoPeople, SdkSidecarFoldersWhoServers,
            SdkSidecarFoldersWhoTemporary,
        ].map { Words.name(.init(id: $0, kindId: $0)) }
        #expect(Set(all).count == all.count)
        #expect(Words.name(ann) == sidecarName("Ann"))
        #expect(Words.name(.init(id: "p", kindId: SdkSidecarFoldersWhoPerson)) == sidecarText("repo_folders_who_unnamed"))
        let owner = Screen.Who(id: "r", kindId: SdkSidecarFoldersWhoRole, name: "x", roleId: SdkSidecarTeamRoleOwner)
        #expect(Words.name(owner) == sidecarText("team_people_role_owner"))
        let own = Screen.Who(id: "r", kindId: SdkSidecarFoldersWhoRole, name: "Designers", roleId: "design")
        #expect(Words.name(own) == sidecarName("Designers"))
    }

    @Test func whatStandsBesideANameSaysHowManyAndWhoIsGone() throws {
        #expect(Words.facts(ann) == nil)
        var gone = ann
        gone.isGone = true
        gone.canChangeRules = true
        let facts = try #require(Words.facts(gone))
        #expect(facts.contains(sidecarText("repo_folders_who_gone")))
        #expect(facts.contains(sidecarText("repo_folders_who_changes_rules")))
        let role = Screen.Who(id: "r", kindId: SdkSidecarFoldersWhoRole, name: "Designers", peopleCount: 3)
        #expect(Words.facts(role) == sidecarText("repo_folders_who_people_count", Int64(3)))
    }

    // MARK: where they may change files

    @Test func everyFolderOfARuleIsNamed() {
        let folders = ["design/logos", "web"]
        let words = Words.row(.init(id: "1", who: ann, folders: folders))
        #expect(folders.allSatisfy { words.contains(sidecarAddress($0)) })
        #expect(Words.row(.init(id: "1", who: ann, isEverywhere: true)) == sidecarText("repo_folders_writes_all"))
    }

    /// Reading alone isn't the same as a rule that leaves no folder.
    @Test func theirOwnRightIsSaidAsItIs() {
        let own = { (writesId: String, whyId: String) in
            Words.own(.init(id: "p", name: "Ann", isOwn: true, writesId: writesId, folders: ["web"], whyId: whyId))
        }
        #expect(own(SdkSidecarFoldersWritesAll, "") == [sidecarText("repo_folders_own_all")])
        #expect(own(SdkSidecarFoldersWritesSome, "") == [sidecarText("repo_folders_own_some"), sidecarAddress("web")])
        #expect(own(SdkSidecarFoldersWritesNone, SdkSidecarFoldersWhyRule) == [sidecarText("repo_folders_own_none")])
        #expect(own(SdkSidecarFoldersWritesNone, SdkSidecarFoldersWhyReads) == [sidecarText("repo_folders_own_reads")])
    }

    @Test func everyNoteHasWords() {
        let ids = [
            SdkSidecarFoldersNoteReadsAll, SdkSidecarFoldersNoteChangesRules, SdkSidecarFoldersNoteRoleFollows,
            SdkSidecarFoldersNoteServers, SdkSidecarFoldersNoteAgents, SdkSidecarFoldersNoteOthersAll,
            SdkSidecarFoldersNoteOthersNone,
        ]
        #expect(Set(ids.compactMap(Words.note)).count == ids.count)
    }

    @Test func rulesThatCannotBeReadSayWhy() {
        #expect(Words.closed(SdkSidecarFoldersFree) == nil)
        #expect(Words.closed(SdkSidecarFoldersHeld) == nil)
        #expect(Words.closed(SdkSidecarFoldersWaiting) == sidecarText("repo_folders_waiting"))
        #expect(Words.closed(SdkSidecarFoldersUpdate) == sidecarText("repo_folders_update"))
        var screen = Screen(stateId: SdkSidecarFoldersUpdate)
        #expect(screen.isClosed)
        screen.stateId = SdkSidecarFoldersFree
        #expect(!screen.isClosed)
    }

    // MARK: branches and what went against the rules

    @Test func aStoppedBranchSaysWhoAndWhere() throws {
        var branch = Screen.Branch(
            id: "b", name: "main", stateId: SdkSidecarFoldersBranchStopped, personName: "Ben", path: "web", canReset: true
        )
        let words = try #require(Words.state(branch))
        #expect(words.contains("Ben") && words.contains("web"))
        #expect(!words.contains(sidecarText("repo_folders_reset_elsewhere")))
        branch.canReset = false
        // another act runs: it can be set back here, and not now
        #expect(Words.state(branch)?.contains(sidecarText("repo_folders_reset_elsewhere")) == false)
        branch.isResetElsewhere = true
        branch.path = ""
        branch.personName = ""
        let less = try #require(Words.state(branch))
        #expect(less.contains(sidecarText("repo_folders_branch_stopped_no_path", sidecarText("repo_folders_somebody"))))
        #expect(less.contains(sidecarText("repo_folders_reset_elsewhere")))
        #expect(Words.name(.init(id: "b", name: "", stateId: "")) == sidecarText("repo_folders_branch_files"))
    }

    @Test func theHeadingCountsWhatHasNoRow() {
        let breach = Screen.Breach(
            id: "1", path: "web/a", kindId: SdkSidecarFoldersBreachAdded, personName: "Ben", deviceName: "", at: nil
        )
        var screen = Screen(breaches: [breach], breachCount: 1)
        #expect(Words.breaches(screen) == sidecarText("repo_folders_breaches"))
        screen.breachCount = 40
        #expect(Words.breaches(screen).contains("40"))
    }

    // MARK: the questions

    /// Every act that asks first has its own words, and only letting everybody
    /// change files takes nothing away.
    @Test func everyQuestionSaysWhatItDoes() throws {
        let ids = [
            SdkSidecarFoldersActRemove, SdkSidecarFoldersActLift, SdkSidecarFoldersActOthersOn,
            SdkSidecarFoldersActOthersOff, SdkSidecarFoldersActReset,
        ]
        let asks = try ids.map { id in
            try #require(Words.asks(.init(id: 1, actId: id, who: ann, branchName: "main"), othersWrite: true))
        }
        #expect(Set(asks.map(\.title)).count == ids.count)
        #expect(Set(asks.map(\.yes)).count == ids.count)
        #expect(asks.filter { !$0.isDanger }.map(\.yes) == [sidecarText("repo_folders_others_on")])
        #expect(asks[0].title.contains("Ann"))
        #expect(asks[4].title.contains("main"))
        #expect(Words.asks(.init(id: 1, actId: SdkSidecarFoldersActPutBack), othersWrite: true) == nil)
    }

    /// Without its rule somebody can do everything here, or nothing.
    @Test func takingARuleAwaySaysWhatHoldsThen() throws {
        let question = Screen.Question(id: 1, actId: SdkSidecarFoldersActRemove, who: ann)
        let open = try #require(Words.asks(question, othersWrite: true))
        let shut = try #require(Words.asks(question, othersWrite: false))
        #expect(open.message == sidecarText("repo_folders_ask_remove_others_on"))
        #expect(shut.message == sidecarText("repo_folders_ask_remove_others_off"))
    }

    // MARK: what came of it

    @Test func aNoticeSaysWhatWasDoneOrWhyNot() {
        #expect(Words.notice(.init(actId: SdkSidecarFoldersActSave, who: ann))?.contains("Ann") == true)
        #expect(
            Words.notice(.init(actId: SdkSidecarFoldersActSave, errorId: SdkSidecarFoldersErrorOffline, who: ann))
                == sidecarText("repo_folders_error_offline")
        )
        #expect(Words.notice(.init(actId: SdkSidecarFoldersActPutBack)) == sidecarText("repo_folders_done_put_back_none"))
        let some = Words.notice(.init(actId: SdkSidecarFoldersActPutBack, count: 3, leftCount: 2)) ?? ""
        #expect(some.contains("3") && some.contains("2"))
        let done = [
            SdkSidecarFoldersActLift, SdkSidecarFoldersActOthersOn, SdkSidecarFoldersActOthersOff,
            SdkSidecarFoldersActRoles, SdkSidecarFoldersActReset,
        ].compactMap { Words.notice(.init(actId: $0)) }
        #expect(Set(done).count == 5)
    }

    @Test func aFolderThatCannotBeWrittenSaysWhy() {
        #expect(Words.pathError(SdkSidecarFoldersPathOk) == nil)
        let words = [SdkSidecarFoldersPathName, SdkSidecarFoldersPathDeep, SdkSidecarFoldersPathTwice]
            .compactMap(Words.pathError)
        #expect(Set(words).count == 3)
    }

    // MARK: looking into folders

    @Test func goingUpEndsAtTheTop() {
        #expect(repositoryFolderAbove("design/logos/old") == "design/logos")
        #expect(repositoryFolderAbove("design") == "")
        #expect(repositoryFolderAbove("") == nil)
        let top = Screen.Browse(path: "", readId: SdkSidecarReadContent, names: ["web"], hasMore: false)
        #expect(top.path(of: "web") == "web")
        let inside = Screen.Browse(path: "web", readId: SdkSidecarReadContent, names: ["a"], hasMore: false)
        #expect(inside.path(of: "a") == "web/a")
    }
}
