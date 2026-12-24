//
//  BotProgramsTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
import UserNotifications
@testable import URnetwork

/** The Bot's programs, templates and skills (DESIGN-UI T13 to T18, T25, T27, T50 to T59, T69). */
struct BotProgramsTests {

    // MARK: a schedule (T18)

    private func time(_ everyId: String, days: [String] = [], date: String = "") -> BotScheduleTime {
        let form = SdkSidecarProgramScheduleForm()
        form.every = everyId
        form.hour = 23
        form.minute = 55
        form.date = date
        form.hours = 2
        let list = SdkStringList()
        for day in days {
            list?.add(day)
        }
        form.days = list
        return BotScheduleTime(form, zone: "UTC")
    }

    @Test func aScheduleSaysItsDaysInTheWeeksOwnOrder() throws {
        let words = BotScheduleWords.time(time(SdkSidecarScheduleWeekly, days: ["fri", "mon"]))
        let labels = Dictionary(uniqueKeysWithValues: BotDayTime.weekDays.map { ($0.id, $0.label) })
        let monday = try #require(labels["mon"])
        let friday = try #require(labels["fri"])
        let first = try #require(words.range(of: monday))
        let second = try #require(words.range(of: friday))
        #expect(first.lowerBound < second.lowerBound)
        #expect(words.contains(BotDayTime.clock(hour: 23, minute: 55)))
    }

    @Test func aTimeTheControlsCannotShowIsSaid() {
        #expect(BotScheduleWords.time(time("")) == sidecarText("programs_time_other"))
    }

    @Test func whatTheFormNeedsIsNamedAsItsRowIs() throws {
        let needs = try #require(BotScheduleWords.needs([SdkSidecarScheduleNeedsRunBudget, SdkSidecarScheduleNeedsDays]))
        #expect(needs.contains(sidecarText("programs_run_budget")))
        #expect(needs.contains(sidecarText("programs_day")))
        #expect(BotScheduleWords.needs([]) == nil)
        // said under its own field, so not again
        #expect(BotScheduleWords.needs([SdkSidecarScheduleMonthUnderRun]) == nil)
    }

    // MARK: what an export or a link takes (T15, T16)

    @Test func theChoicesStayOverAReviewedProgramUntilItIsSent() {
        var screen = BotArchiveScreen()
        #expect(screen.isChoosing)
        screen.contents = contents()
        screen.review.stageId = SdkSidecarReviewStageReview
        #expect(screen.isChoosing)
        screen.review.stageId = SdkSidecarReviewStagePending
        #expect(!screen.isChoosing)
        screen.review.stageId = SdkSidecarReviewStageDone
        #expect(!screen.isChoosing)
    }

    @Test func aSmallerProgramLeavesItsGoalBehind() {
        var screen = BotArchiveScreen()
        screen.isForGoal = true
        #expect(screen.isChoosing)
        screen.editorTerms = .init(goal: "a goal", model: "a model", allowsHistory: false)
        #expect(!screen.isChoosing)
        screen.editorTerms = nil
        screen.contents = contents()
        #expect(!screen.isChoosing)
    }

    /// The core's own names of what a file's history holds.
    @Test(arguments: [
        "messages", "untrusted", "omitted", "private runs", "files", "binary files", "outside mail", "calendar events",
        "fetched pages", "file reads", "web searches", "connected services",
    ])
    func eachKindThatIsCountedHasItsWords(kindId: String) {
        #expect(BotArchiveWords.count(kindId) != kindId)
    }

    @Test func aKindOfALaterVersionKeepsItsName() {
        #expect(BotArchiveWords.count("a later kind") == "a later kind")
    }

    // MARK: whom a link is for (T16)

    @Test func aLinkForTheNetworkSaysOnlyMembersCanOpenIt() throws {
        let audience = try #require(BotShareAudience(SdkSidecarShareTeam))
        #expect(audience == .team)
        #expect(BotArchiveWords.link(for: audience) == sidecarText("programs_link_warning"))
        #expect(BotArchiveWords.name(of: audience) == String(localized: "Your network"))
        #expect(BotArchiveWords.notice(for: audience) == nil)
        #expect(BotArchiveWords.history(for: audience) == nil)
        #expect(canShare(for: audience))
    }

    @Test func aLinkForAnyAccountSaysThatStrangersReadIt() throws {
        let audience = try #require(BotShareAudience(SdkSidecarShareAnyone))
        #expect(audience == .anyone)
        #expect(BotArchiveWords.link(for: audience) == sidecarText("programs_link_warning_accounts"))
        #expect(BotArchiveWords.name(of: audience) == sidecarText("bridge_visitor_accounts"))
        #expect(BotArchiveWords.notice(for: audience) == sidecarText("programs_share_accounts_notice"))
        #expect(BotArchiveWords.history(for: audience) == sidecarText("programs_share_accounts_history"))
        #expect(canShare(for: audience))
    }

    /// Not said yet, or a word of a later version.
    @Test(arguments: ["", "members", "Team", "team ", "everyone"])
    func aLinkForNobodyKnownSaysNothingAndIsNotMade(id: String) {
        let audience = BotShareAudience(id)
        #expect(audience == nil)
        #expect(BotArchiveWords.history(for: audience) == nil)
        #expect(!canShare(for: audience))
    }

    @Test func noLinkIsMadeOfWhatIsNotReviewed() {
        var screen = BotArchiveScreen()
        screen.review.canAct = true
        #expect(!screen.shareReview.canAct)
        // nor of what the sdk says can't be sent yet
        screen.contents = contents(for: .team)
        screen.review.canAct = false
        #expect(!screen.shareReview.canAct)
    }

    @Test func whomALinkIsForIsChosenOnlyWhereThereIsAChoice() {
        var screen = BotArchiveScreen()
        screen.audience = .team
        screen.audiences = [.team]
        #expect(!screen.isChoosingAudience)
        screen.audiences = [.team, .anyone]
        #expect(screen.isChoosingAudience)
        // the sdk has neither once a review names one that isn't known
        screen.audience = nil
        screen.audiences = []
        #expect(!screen.isChoosingAudience)
        screen.audiences = [.team, .anyone]
        // and what was sent stands
        screen.audience = .anyone
        screen.review.stageId = SdkSidecarReviewStageDone
        #expect(!screen.isChoosingAudience)
    }

    @Test func aLinkThatWasMadeSaysWhomItIsForAndWhatStandsNow() {
        let team = SdkSidecarShareTeam
        let anyone = SdkSidecarShareAnyone
        #expect(BotArchiveWords.audience(team, now: team) == BotArchiveWords.name(of: .team))
        #expect(BotArchiveWords.audience(anyone, now: anyone) == BotArchiveWords.name(of: .anyone))
        #expect(BotArchiveWords.audience(anyone, now: team)?.contains(sidecarText("programs_share_held")) == true)
        #expect(BotArchiveWords.audience(anyone, now: "")?.contains(sidecarText("programs_share_closed")) == true)
        // nothing is said of who can open one that this version doesn't know
        #expect(BotArchiveWords.audience("later", now: team) == nil)
        #expect(BotArchiveWords.audience(anyone, now: "later") == nil)
        #expect(BotArchiveWords.audience(team, now: anyone) == nil)
    }

    private func canShare(for audience: BotShareAudience?) -> Bool {
        var screen = BotArchiveScreen()
        screen.review.stageId = SdkSidecarReviewStageReview
        screen.review.canAct = true
        screen.contents = contents(for: audience)
        return screen.shareReview.canAct
    }

    private func contents(for audience: BotShareAudience? = nil) -> BotArchiveScreen.Contents {
        .init(
            name: "a program", about: "", goal: "", agents: [], hasHistory: false, counts: [], binary: [], removed: [],
            removedCount: 0, byteCount: 0, audience: audience, link: "", warningId: "", isUntilIndexer: false,
            lines: [], servers: []
        )
    }

    // MARK: a plan (T25)

    @Test func whyThereIsNoPlanIsSaid() {
        #expect(BotPlanWords.unavailable(errorId: SdkSidecarPlanRunNotHere) == sidecarText("bot_work_not_here"))
        #expect(BotPlanWords.unavailable(errorId: "not_known") == sidecarText("bot_work_not_known"))
        #expect(BotPlanWords.unavailable(errorId: "") == sidecarText("bot_work_unavailable"))
        #expect(BotPlanWords.unavailable(errorId: "one of a later version") == sidecarText("bot_work_unavailable"))
    }

    // MARK: the notification of a finish (T14)

    @MainActor
    @Test func aNotificationGoesWithItsMember() {
        var kept: [String] = []
        let owner = BotNoticeOwner { kept.append($0) }
        // as the app starts, before the sign-in is read
        owner.follow(.off)
        owner.follow(.starting)
        #expect(kept.isEmpty)
        owner.follow(networkId: "network", memberId: "one")
        let one = owner.id
        #expect(kept == [one])
        // it is away, and is told of nothing to forget
        owner.follow(.paused)
        owner.follow(.offline(reason: ""))
        #expect(kept == [one])
        owner.follow(networkId: "network", memberId: "two")
        #expect(owner.id != one)
        #expect(kept == [one, owner.id])
        owner.follow(.revoked)
        #expect(kept.last == "")
        #expect(owner.id.isEmpty)
    }

    /// What the sdk calls Forgets: nothing of one person stays for the next.
    @MainActor
    @Test func aNotificationGoesWhereTheSidecarIsAnotherPersons() {
        let gone: [SidecarHostState] = [
            .unenrolled(reason: SidecarPhoneName.unenrolledSessionEnded),
            .unavailable(code: SidecarPhoneName.unavailablePersonUnknown),
            .unavailable(code: SidecarPhoneName.unavailableOtherSignIn),
        ]
        let stays: [SidecarHostState] = [
            .unenrolled(reason: SidecarPhoneName.unenrolledExpired),
            .unavailable(code: SidecarPhoneName.unavailableOpenFailed), .locked(), .starting,
        ]
        #expect(gone.allSatisfy(BotNoticeOwner.forgets))
        #expect(!stays.contains(where: BotNoticeOwner.forgets))
    }

    @MainActor
    @Test func aNotificationHoldsNoIdOfItsMember() {
        let id = BotNoticeOwner.id(networkId: "network", memberId: "member")
        #expect(id.count == 64)
        let content = BotProgramNotice.content(
            .init(id: "key", programId: "program", name: "Nightly", reasonId: SdkSidecarProgramNoticeDone), ownerId: id
        )
        #expect(content.title == "Nightly")
        #expect(content.body == sidecarText("program_status_completed"))
        #expect(!content.userInfo.values.contains { ($0 as? String)?.contains("member") == true })
    }

    // MARK: a review

    @Test func eachWayAReviewStopsHasItsWords() {
        #expect(BotReviewWords.problem("") == nil)
        for problemId in [
            SdkSidecarReviewProblemRefused, SdkSidecarReviewProblemExpired, SdkSidecarReviewProblemOffline,
            SdkSidecarReviewProblemUnavailable, SdkSidecarReviewProblemNotAllowed, "one of a newer core",
        ] {
            #expect(BotReviewWords.problem(problemId)?.isEmpty == false)
        }
    }

    /// Nobody can install one yet (D-UI-131).
    @Test func whatNobodyCanDoYetIsSaidSo() {
        #expect(BotReviewWords.problem(SdkSidecarReviewProblemNotYet) == sidecarText("not_available_yet"))
        var review = BotReview()
        #expect(!review.isNotYet)
        review.problemId = SdkSidecarReviewProblemNotYet
        #expect(review.isNotYet)
    }

    @Test func whatIsAcceptedNamesItsAgents() {
        let ask = BotReview.Ask(
            id: "one", kindId: SdkSidecarReviewAskModel, agents: ["builder", "critic"], disclosure: nil,
            isUnread: false, isAccepted: false
        )
        #expect(BotReviewWords.ask(ask).contains("builder"))
        #expect(BotReviewWords.ask(ask).contains("critic"))
    }

    /// What the act waits to see the end of (decision 1156).
    @Test func anotherReviewIsReadAgain() {
        func review(_ stageId: String, version: Int64, isUnread: Bool = false) -> BotReview {
            var review = BotReview()
            review.stageId = stageId
            review.version = version
            review.asks = [.init(
                id: "model", kindId: SdkSidecarReviewAskModel, agents: [], disclosure: nil, isUnread: isUnread,
                isAccepted: false
            )]
            return review
        }
        let first = review(SdkSidecarReviewStageReview, version: 1)
        var accepted = first
        accepted.asks = [.init(
            id: "model", kindId: SdkSidecarReviewAskModel, agents: [], disclosure: nil, isUnread: false,
            isAccepted: true
        )]
        // a switch on it doesn't send the person back to its end
        #expect(first.asked == accepted.asked)
        #expect(first.asked != review(SdkSidecarReviewStageReview, version: 2).asked)
        // a text that came later was not there to be read
        #expect(first.asked != review(SdkSidecarReviewStageReview, version: 1, isUnread: true).asked)
        // a form has no review's end, and what is done or waits elsewhere has no act
        #expect(review(SdkSidecarReviewStageForm, version: 0).asked != first.asked)
        #expect(review(SdkSidecarReviewStagePending, version: 1).asked == nil)
        #expect(review(SdkSidecarReviewStageDone, version: 1).asked == nil)
    }

    // MARK: the file between the person and the sdk (T15, T17)

    private func document(byteCount: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(repeating: 7, count: byteCount).write(to: url)
        return url
    }

    @Test func aPickedFileIsCopiedWholeAndGoesWithItsPage() throws {
        let document = try document(byteCount: 200_000)
        defer { try? FileManager.default.removeItem(at: document) }
        let file = try #require(BotProgramFile.copyNow(of: document))
        #expect(try Data(contentsOf: file.url) == Data(contentsOf: document))
        file.delete()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        // the person's own stays
        #expect(FileManager.default.fileExists(atPath: document.path))
    }

    @Test func aFileLargerThanAnyProgramsIsNotRead() throws {
        let document = try document(byteCount: 101)
        defer { try? FileManager.default.removeItem(at: document) }
        #expect(BotProgramFile.copyNow(of: document, maxByteCount: 100) == nil)
    }

    /// The sdk writes only where nothing stands.
    @Test func thePlaceForAnExportIsEmpty() throws {
        let file = try #require(BotProgramFile.empty())
        defer { file.delete() }
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let other = try #require(BotProgramFile.empty())
        defer { other.delete() }
        #expect(other.path != file.path)
    }

    @Test func theNextFileTakesTheLastOnesPlace() throws {
        let held = BotProgramFileHolder()
        let first = try #require(BotProgramFile.empty())
        held.file = first
        held.file = nil
        #expect(!FileManager.default.fileExists(atPath: first.url.deletingLastPathComponent().path))
    }

    // MARK: an import of a skill (T57)

    @Test func onlyAnActThatTakesInAnothersWordsWaitsForTheirEnd() {
        let acts = [
            SdkSidecarSkillActUpdate: true, SdkSidecarSkillActPull: true, SdkSidecarSkillActKeep: true,
            SdkSidecarSkillActStop: false, SdkSidecarSkillActRemove: false, SdkSidecarSkillActRetry: false,
            SdkSidecarSkillActRaise: false,
        ]
        for (actId, waits) in acts {
            #expect(BotSkillWords.waits(actId: actId) == waits)
        }
    }

    // MARK: a schedule that this Mac runs (T18, T14)

    @Test func aRunnerSaysWhyItCannotOrThatItIsThisOne() {
        func runner(_ unfitId: String, isHere: Bool) -> String? {
            BotScheduleWords.standing(.init(id: "a", name: "Desk", unfitId: unfitId, isHere: isHere))
        }
        #expect(runner(SdkSidecarRunnerFits, isHere: true) == sidecarText("bot_run_this_device"))
        #expect(runner(SdkSidecarRunnerFits, isHere: false) == nil)
        #expect(runner(SdkSidecarRunnerThisDevice, isHere: true) == sidecarText("programs_runner_this"))
        #expect(runner(SdkSidecarRunnerNotLive, isHere: false) == sidecarText("bot_agent_status_offline"))
    }

    @Test func onlyAMacWhoseSwitchIsOffNeedsTheAppOpen() {
        let ready = SidecarDaemonStanding(state: SidecarDaemonName.stateReady)
        func needs(_ stateId: String, isHere: Bool = true) -> Bool {
            BotScheduleWords.needsAppOpen(
                isHere: isHere, background: SidecarBackground(stateId: stateId, errorId: "", standing: ready)
            )
        }
        #expect(needs(SidecarDaemonName.backgroundOff))
        #expect(!needs(SidecarDaemonName.backgroundOff, isHere: false))
        #expect(!needs(SidecarDaemonName.backgroundOn))
        #expect(!needs(SidecarDaemonName.backgroundOwnUr))
        // no switch to turn on
        #expect(!needs(""))
    }

    // MARK: templates (T51 to T53)

    @Test func whyATemplateCannotBeInstalledIsSaid() {
        func plan(_ blockedId: String, missingPins: [String] = []) -> BotTemplatesScreen.Plan {
            .init(
                release: "1.2.0", repository: "acme/app", base: "0a1b", previous: "", blockedId: blockedId,
                languages: [], unsupported: [], missingPins: missingPins, checks: [], files: [], changes: [],
                instructions: "", hiddenCount: 0, prefix: "ur/", time: nil, runnerName: "", createNanoUsd: 0,
                model: "", agents: [], canDraft: false, draftModel: "", draftLabel: "", draftNanoUsd: 0,
                runBudgetNanoUsd: 0, monthBudgetNanoUsd: 0
            )
        }
        #expect(BotTemplateWords.blocked(plan(SdkSidecarTemplateNoRunner)) == sidecarText("templates_no_runner"))
        #expect(BotTemplateWords.blocked(plan(SdkSidecarTemplateMissingPins, missingPins: ["ruff"])).contains("ruff"))
        // one that this version has no word for
        #expect(BotTemplateWords.blocked(plan("new")) == sidecarText("templates_unavailable"))
    }

    @Test func aRulesVerdictSaysHowMuch() {
        func effect(_ verdictId: String, gain: Int) -> BotTemplateResultsScreen.Effect {
            .init(
                verdictId: verdictId, low: 0, high: 0, gainPoints: gain, upToPoints: 3, minimumPoints: 5, margin: 0,
                wordingSpread: 0
            )
        }
        let helps = BotTemplateResultWords.verdict(effect(SdkSidecarTemplateHelps, gain: 14))
        #expect(helps.contains(14.formatted(.number.sign(strategy: .always()))))
        let hurts = BotTemplateResultWords.verdict(effect(SdkSidecarTemplateHurts, gain: -9))
        #expect(hurts.contains((-9).formatted(.number.sign(strategy: .always()))))
        #expect(BotTemplateResultWords.verdict(effect(SdkSidecarTemplateNoDifference, gain: 0)).contains("3"))
    }

    // MARK: skills (T54 to T59)

    @Test func whatThisVersionHasNoWordForKeepsItsOwn() {
        #expect(BotSkillWords.category("Gardening") == "Gardening")
        #expect(BotSkillWords.kind("theme") == "theme")
        #expect(BotSkillWords.egress("a.example") == "a.example")
        #expect(BotSkillWords.day("soon") == "soon")
    }

    @Test func aPriceThatChangesIsSaidAsAPrice() {
        #expect(BotSkillWords.value(SdkSidecarSkillChangePrice, "120000000") == BotSkillWords.perHour(120_000_000))
        #expect(BotSkillWords.value(SdkSidecarSkillFieldModel, "120000000") == "120000000")
    }
}
