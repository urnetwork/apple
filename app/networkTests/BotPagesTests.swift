//
//  BotPagesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/** The Bot's pages over the run (DESIGN-UI T3, T5, T19 to T22, T24, T35 to T39, T42). */
struct BotPagesTests {

    // MARK: a message to the agents (T5)

    @Test func theCursorStandsAfterWhatIsNew() {
        #expect(BotDraft.cursor(from: "", to: "@re") == 3)
        #expect(BotDraft.cursor(from: "ask @r about it", to: "ask @re about it") == 7)
        #expect(BotDraft.cursor(from: "ask @re about it", to: "ask @r about it") == 6)
        #expect(BotDraft.cursor(from: "same", to: "same") == 4)
        // in UTF-16, as the sdk counts
        #expect(BotDraft.cursor(from: "", to: "👋@") == 3)
    }

    // MARK: a question (T32)

    /// "Use the recommended answer" waits until the end of the question was on
    /// the screen (decision 1156), and what the person sets starts nothing
    /// again.
    @Test func aQuestionIsAnotherByWhatItAsksAlone() {
        func question(_ about: String, version: Int64 = 1, isChosen: Bool = false, other: String = "")
            -> BotQuestionsScreen.Question {
            .init(
                id: "q", version: version, stateId: SdkSidecarRunQuestionWaiting, isTainted: false, isWorking: false,
                deadlineAt: nil,
                parts: [.init(
                    header: "", question: "Which database?", isMultiple: false,
                    options: [.init(
                        option: 0, label: "Postgres", about: about, preview: "", isRecommended: true, isChosen: isChosen
                    )],
                    other: other
                )],
                isOneTap: false, canSend: isChosen, canSendRecommended: true, failedReasonId: "", answers: [], why: ""
            )
        }
        let asked = question("Keeps the data").asked
        #expect(question("Keeps the data", version: 2, isChosen: true).asked == asked)
        #expect(question("Keeps the data", version: 3, other: "SQLite").asked == asked)
        #expect(question("Drops the data").asked != asked)
    }

    // MARK: what stands in the place of an answer

    @Test func anApprovalNamesTheDevicesThatCanAnswerIt() {
        func words(_ devices: [String], hasMore: Bool = false) -> String {
            BotApprovalWords.elsewhere(devices, hasMore: hasMore)
        }
        let names = ["Laptop", "Phone", "Tablet"]
        #expect(words([]) == sidecarText("bot_run_request_elsewhere"))
        #expect(words([names[0]]) == sidecarText("bot_run_answer_on_one", sidecarName(names[0])))
        for (devices, hasMore) in [(Array(names.prefix(2)), false), (names, false), (Array(names.prefix(2)), true)] {
            let said = words(devices, hasMore: hasMore)
            #expect(devices.allSatisfy { said.contains($0) })
        }
        #expect(words(Array(names.prefix(2)), hasMore: true) != words(Array(names.prefix(2))))
    }

    @Test func aCallSaysWhatItWaitsForAndNothingItCannotSay() {
        #expect(BotRunWords.needs("", of: "", deviceName: "") == nil)
        #expect(BotRunWords.needs("a later one", of: "x", deviceName: "") == nil)
        #expect(BotRunWords.needs(SdkSidecarThreadNeedsFile, of: "", deviceName: "") == nil)
        #expect(BotRunWords.needs(SdkSidecarThreadNeedsFile, of: "src/a.go", deviceName: "")?.contains("a.go") == true)
        #expect(BotRunWords.needs(SdkSidecarThreadNeedsPrivateInput, of: "", deviceName: "Laptop")?
            .contains("Laptop") == true)
    }

    // MARK: where agents run (T2)

    @Test func aDeviceThatTheNetworkKeepsApartSaysWhy() {
        #expect(BotHarnessWords.denied(SdkSidecarHarnessDeniedByFeature) == sidecarText("bot_harnesses_denied_feature"))
        #expect(BotHarnessWords.denied(SdkSidecarHarnessDeniedByPolicy) == sidecarText("bot_harnesses_denied_policy"))
        #expect(BotHarnessWords.denied(SdkSidecarErrorUnsupported) == sidecarText("ur_older_than_app"))
        #expect(BotHarnessWords.denied(SdkSidecarUnlockUnsupported) == sidecarText("unlock_unsupported"))
        #expect(BotHarnessWords.denied("") == nil)
        #expect(BotHarnessWords.denied("a later one") == nil)
        // helpers are told of, a session of one agent isn't counted
        #expect(BotHarnessWords.agents(1) == nil)
        #expect(BotHarnessWords.agents(2) == sidecarText("bot_harnesses_agents", 2))
    }

    @Test func aJoinedSessionThatShowsNothingSaysWhy() {
        func ended(_ errorId: String, device: String = "desk") -> String? {
            BotRemoteWords.followed(
                BotThreadScreen(shown: KitShown(body: .empty), isEnded: true, linkErrorId: errorId),
                holder: BotRemoteSession(harnessId: "desk", holderName: device).holder
            )
        }
        #expect(ended("") == sidecarText("bot_agents_live_unavailable"))
        #expect(ended("a later one") == sidecarText("bot_agents_live_unavailable"))
        #expect(ended(SdkSidecarHarnessDeniedByPolicy) == sidecarText("bot_harnesses_denied_policy"))
        #expect(ended(SdkSidecarReadNotAllowed) == sidecarText("sidecar_thread_link_denied", sidecarName("desk")))
        // of a device that nobody can name
        #expect(ended(SdkSidecarReadNotAllowed, device: "") == sidecarText("sidecar_thread_link_denied", BotSessionWords.unnamed(isHere: false)))
    }

    // MARK: a notice's title

    @Test func aNoticeIsTitledByWhatItIsAbout() {
        #expect(DisclosureText.subject(ofId: "search:brave") == sidecarText("compute_service_web_search"))
        #expect(DisclosureText.subject(ofId: "search:parallel") == sidecarText("compute_service_web_search"))
        #expect(DisclosureText.subject(ofId: "support:urnetwork") == sidecarText("support_urnetwork"))
        // no name is made up
        #expect(DisclosureText.subject(ofId: "inference:chutes") == nil)
        #expect(DisclosureText.subject(ofId: "") == nil)
    }

    // MARK: the feed beside the run (T1, T5)

    @Test func theFeedStandsBesideTheRunFromTheWidthOfTwoPanes() throws {
        #expect(BotHomePanes.panes(size: CGSize(width: 839, height: 900), fold: nil) == nil)
        let panes = try #require(BotHomePanes.panes(size: CGSize(width: 1000, height: 900), fold: nil))
        #expect(panes.firstEnd == 600)
        #expect(panes.secondStart == 600)
    }

    // MARK: a remote harness (T3)

    @Test func aMachinesPriceIsExact() {
        let seller = ComputePlansScreen.Seller(
            id: "akash", provider: "akash", providerName: "Akash", label: "", regionClaim: "", hourNanoUsd: 23_456_789,
            moreNanoUsd: 0, isChosen: false, cloud: "", cloudHolder: "", cloudLineId: "", tierId: "",
            isTierOff: false
        )
        let exact = KitMoney.text(nanoUsd: 23_456_789, form: .exact)
        #expect(ComputePlanWords.seller(seller)?.contains(exact) == true)
        // who could read what is on it is said before it is chosen
        #expect(ComputePlanWords.seller(seller)?.contains(ComputePlanWords.holder("akash")) == true)
    }

    @Test func theTermsAreThoseTheDeviceAnswered() {
        let terms = ComputePlansScreen.Terms(
            name: "work", shape: "cpu-1", provider: "akash", providerName: "Akash", label: "a1", regionClaim: "",
            hourNanoUsd: 23_456_789, isReserved: true, reserveNanoUsd: 16_888_888_080, isIndexer: false,
            tierId: SdkSidecarModelTierNotPrivate
        )
        let values = ComputePlanWords.facts(terms).map(\.value)
        #expect(values.contains { $0.contains("Akash") })
        // who could read what runs there is said by the pill
        #expect(ComputePlanWords.facts(terms).contains { $0.pill == ModelTierWords.pill(SdkSidecarModelTierNotPrivate) })
        #expect(values.last == KitMoney.text(nanoUsd: 16_888_888_080, form: .exact))
        #expect(values.contains { $0.contains(KitMoney.text(nanoUsd: 23_456_789, form: .exact)) })
    }

    // MARK: runs in other harnesses (T19 to T22)

    private func run(
        _ stateId: String, isAway: Bool = false, tool: String = "", promptId: String? = nil, canStop: Bool = true,
        failedId: String = "", reason: String = ""
    ) -> BotAttachedScreen.Run {
        .init(
            id: "run", version: 1, deviceName: "dana-laptop", session: "session", project: "sidecar",
            harness: "Claude Code", model: "Opus", effort: "high", task: "Fix the test", sentAt: nil, stateId: stateId,
            position: 2, isAway: isAway, startsAfterTurn: false, reason: reason, tool: tool, lastWords: "", result: "",
            stopReason: "",
            prompt: promptId.map {
                .init(id: "prompt", text: "Run npm test?", deviceName: "dana-laptop", stateId: $0, canAnswer: true)
            },
            canStop: canStop, canSteer: false, switchId: "", sendingId: "", failedId: failedId, unsentText: "",
            tierId: ""
        )
    }

    @Test func aRunAsksOnlyWhereItIsAnsweredHere() {
        #expect(run(SdkSidecarAttachedWaiting, promptId: SdkSidecarAttachedPromptAnswer).isAsking)
        #expect(!run(SdkSidecarAttachedWaiting, promptId: SdkSidecarAttachedPromptThere).isAsking)
        #expect(!run(SdkSidecarAttachedWaiting).isAsking)
    }

    @Test func aRunsStateIsADotAndAWord() {
        #expect(BotAttachedWords.dot(run(SdkSidecarAttachedWorking)) == .working)
        #expect(BotAttachedWords.dot(run(SdkSidecarAttachedWaiting)) == .caution)
        #expect(BotAttachedWords.dot(run(SdkSidecarAttachedQueued, isAway: true)) == .caution)
        #expect(BotAttachedWords.dot(run(SdkSidecarAttachedFailed, isAway: true)) == .failed)
        #expect(BotAttachedWords.state(run("one this app doesn't know")) == sidecarText("bot_agent_status_unknown"))
    }

    @Test func aRunSaysWhyItWaitsAndWhatCannotBeDone() {
        let queued = BotAttachedWords.notes(run(SdkSidecarAttachedQueued, isAway: true, reason: "The plan is used up."))
        #expect(queued.count == 3)
        #expect(queued.last == "The plan is used up.")
        #expect(BotAttachedWords.notes(run(SdkSidecarAttachedWorking, canStop: false)) == [sidecarText("attached_no_stop")])
        // one that ended is not said to be stuck
        #expect(BotAttachedWords.notes(run(SdkSidecarAttachedFinished, canStop: false)).isEmpty)
        #expect(
            BotAttachedWords.notes(run(SdkSidecarAttachedWorking, failedId: SdkSidecarAttachedFailedUnsure))
                == [sidecarText("attached_failed")]
        )
    }

    @Test func aFilterIsThereOnlyForWhatThereIs() {
        var screen = BotAttachedScreen()
        screen.needsYouCount = 1
        screen.endedCount = 4
        #expect(BotAttachedWords.filters(screen).map(\.id) == [SdkSidecarAttachedFilterNeedsYou, SdkSidecarAttachedFilterEnded])
    }

    // MARK: a delivery that waits (T71)

    @Test func onlySendAnywayWaitsForTheEndOfADelivery() {
        let delivery = BotDeliveriesScreen.Delivery(
            id: "delivery", revision: 1, runId: "run", review: nil, text: "a request", expiresAt: nil, canSend: true,
            canRefuse: true, isActing: false, problemId: ""
        )
        let actions = BotDeliveryCard(delivery: delivery, controller: nil, onOpenRun: { _ in }).actions
        #expect(actions.map(\.label) == [
            sidecarText("delivery_review_dont_send"), sidecarText("delivery_review_send_anyway"),
            sidecarText("delivery_review_open"), sidecarText("delivery_request"),
        ])
        #expect(actions.filter(\.needsAll).map(\.label) == [sidecarText("delivery_review_send_anyway")])
    }

    // MARK: what is left open (T35 to T37)

    private func item(_ kindId: String, isLate: Bool = false) -> BotLeftOpenScreen.Row {
        .init(
            id: "item", version: 1, revision: "1", groupId: "group", kindId: kindId, stateId: SdkSidecarLeftOpenStateOpen,
            title: "Retry twice", isUntrusted: false, isLate: isLate, waitsSince: Date(timeIntervalSince1970: 0),
            closedAt: nil, restoreUntil: nil, repository: "sidecar", branch: "retry", deviceName: "dana-laptop",
            fromName: "", agentId: "", runCount: 3, canFinish: true, canDrop: true, canRestore: false,
            canRecommend: false, pageId: ""
        )
    }

    @Test func whatWaitedTooLongSaysSoWithItsDot() {
        guard case .goStatus(.caution, _) = BotLeftOpenWords.end(item(SdkSidecarLeftOpenQuestion, isLate: true)) else {
            Issue.record("no dot")
            return
        }
        guard case .go(let when) = BotLeftOpenWords.end(item(SdkSidecarLeftOpenQuestion)) else {
            Issue.record("a dot")
            return
        }
        #expect(when != nil)
    }

    @Test func aDroppedActionSaysWhatBecameOfIt() {
        var action = item(SdkSidecarLeftOpenWork)
        #expect(BotLeftOpenWords.closed(action) == nil)
        action.closedById = "taken_back"
        #expect(BotLeftOpenWords.row(action)?.contains(sidecarText("bot_thr_drop_taken")) == true)
        // it had begun by then, so nothing says that it was dropped
        action.closedById = "started"
        #expect(BotLeftOpenWords.row(action)?.contains(sidecarText("bot_thr_drop_late")) == true)
        #expect(BotLeftOpenWords.row(action)?.contains(sidecarText("bot_thr_drop_taken")) == false)
    }

    @Test func aProblemSaysHowManyRunsReportIt() {
        let words = BotLeftOpenWords.row(item(SdkSidecarLeftOpenProblem))
        #expect(words?.contains(sidecarText("bot_thr_run_reports", 3)) == true)
        #expect(BotLeftOpenWords.row(item(SdkSidecarLeftOpenWork))?.contains(sidecarText("bot_thr_run_reports", 3)) == false)
    }

    @Test func eachKindNamesItsOwnFinish() {
        let names = [SdkSidecarLeftOpenQuestion, SdkSidecarLeftOpenProblem, SdkSidecarLeftOpenWork].map(BotLeftOpenWords.finish)
        #expect(names == [sidecarText("bot_thr_reply"), sidecarText("bot_thr_fixed"), sidecarText("bot_thr_finish")])
    }

    @Test func aReviewCountsWhatItTakesAndNothingElse() {
        var review = BotLeftOpenReview()
        #expect(BotLeftOpenReviewWords.facts(review).isEmpty)
        // one branch is the title's
        review.stepCount = 1
        #expect(BotLeftOpenReviewWords.facts(review).isEmpty)
        review.stepCount = 2
        review.conflictCount = 1
        review.ignoredCount = 5
        review.ignoredByteCount = 2_000_000
        let facts = BotLeftOpenReviewWords.facts(review)
        #expect(facts.count == 3)
        #expect(facts.first?.tone == .caution)
        #expect(facts.last?.tone == .caution)
    }

    @Test func aNoteThisAppCannotSayIsNotLeftOut() {
        #expect(BotLeftOpenReviewWords.note(.init(id: "some_new_fact", text: "sidecar", count: 0)) == "some new fact · sidecar")
    }

    @Test func whyAReviewCannotBeConfirmedIsSaid() {
        let ids = [
            "approval", "returning", "enclave", "other_device", "needs_branch", "changed", "unreadable", "other_first",
        ]
        let said = ids.map { id in
            var review = BotLeftOpenReview()
            review.blockedId = id
            review.blockedText = "laptop"
            return BotLeftOpenReviewWords.said(review)
        }
        #expect(!said.contains(nil) && !said.contains(sidecarText("sidecar_state_unavailable")))
        #expect(Set(said).count == ids.count)
    }

    @Test func aDeviceWithoutANameIsAnotherDevice() {
        for id in ["open_harness", "returning", "other_device"] {
            var review = BotLeftOpenReview()
            review.blockedId = id
            #expect(BotLeftOpenReviewWords.said(review)?.contains(sidecarText("burner_provider_other_device")) == true)
        }
    }

    @Test func aReviewIsTheSameWhileItIsReadAgain() {
        var review = BotLeftOpenReview()
        review.verbId = SdkSidecarLeftOpenDrop
        review.itemId = "item"
        let id = review.id
        review.version = 7
        review.canConfirm = true
        #expect(review.id == id)
        review.verbId = SdkSidecarLeftOpenFinish
        #expect(review.id != id)
    }

    // MARK: secrets (T38, T39, T42)

    @Test func theSelectedTextGoesExactly() throws {
        let text = "key=sk-é👋 end"
        let range = (text as NSString).range(of: "sk-é👋")
        let secret = try #require(PrivateBytes.selected(range, of: text))
        #expect(secret.data == Data("sk-é👋".utf8))
        // nothing of an empty selection, or of half a character
        #expect(PrivateBytes.selected(NSRange(location: 0, length: 0), of: text) == nil)
        #expect(PrivateBytes.selected(NSRange(location: range.location, length: range.length - 1), of: text) == nil)
        #expect(PrivateBytes.selected(NSRange(location: 0, length: 400), of: text) == nil)
    }

    @Test func aSecretIsGoneOnceItWasTaken() {
        let secret = PrivateBytes("sk-1234")
        #expect(secret.count == 7)
        secret.clear()
        #expect(secret.count == 0)
        #expect(secret.data.isEmpty)
    }

    private func preview(isComplete: Bool, leavesCommits: Bool = true) -> PrivacyScreen.Preview {
        .init(
            version: 3, placeCount: 4, runCount: 2, exportCount: 1, isComplete: isComplete, repositories: ["ur/sidecar"],
            copies: [.init(provider: "A provider", model: "", label: "", at: nil, isExposed: true)],
            leavesCommits: leavesCommits
        )
    }

    @Test func aCountThatIsNotWholeSaysSo() {
        let whole = BotPrivacyWords.preview(preview(isComplete: true), isDeviceOnly: false)
        let part = BotPrivacyWords.preview(preview(isComplete: false), isDeviceOnly: false)
        #expect(!whole.contains(sidecarText("private_incomplete")))
        #expect(part.contains(sidecarText("private_incomplete")))
        // and what redacting does not reach is always said
        for words in [whole, part] {
            #expect(words.contains(sidecarText("private_copies")))
            #expect(words.contains(sidecarText("private_sent")))
            #expect(words.contains(sidecarText("private_commits")))
        }
        let other = BotPrivacyWords.preview(preview(isComplete: true, leavesCommits: false), isDeviceOnly: false)
        #expect(!other.contains(sidecarText("private_commits")))
    }

    // MARK: how a call leaves (T24)

    private func way(isChosen: Bool = false, isAway: Bool = false, canChoose: Bool = false, refusedId: String = "") -> ModelSettingsScreen.Way {
        .init(
            id: "way", kindId: SdkSidecarModelExitDevice, target: "", isChosen: isChosen, isAway: isAway,
            canChoose: canChoose, refusedId: refusedId, refusal: ""
        )
    }

    @Test func aWayThatCannotBeChosenSaysWhy() {
        #expect(ModelSettingsWords.refusal(way(canChoose: true)) == nil)
        #expect(ModelSettingsWords.refusal(way(isChosen: true)) == nil)
        #expect(ModelSettingsWords.refusal(way(refusedId: "page")) == sidecarText("models_exits_refused_page"))
        // never nothing
        #expect(ModelSettingsWords.refusal(way(refusedId: "a new one")) == sidecarText("models_exits_refused_policy"))
        #expect(ModelSettingsWords.refusal(way(isChosen: true, isAway: true)) != nil)
    }
}

#if os(iOS)
import UIKit

/** T42's fields: the values leave them once, in order, and nothing is chosen for the person. */
@MainActor
struct HumanInputEntryTests {

    private func goesTo(label: String = "", egress: String = "") -> String? {
        HumanInputForm.facts(request {
            $0.provider = "Example provider"
            $0.label = label
            $0.egress = egress
        })
    }

    /** Every level of evidence, on T38's card, on the page of one value and in T42. */
    @Test func howAMachineWasSeenIsSaidInWords() {
        let tee = sidecarText("bot_run_badge_tee")
        let holder = sidecarText("bot_run_badge_tee_holder")
        let provider = sidecarText("bot_run_badge_provider")
        let open = sidecarText("bot_run_badge_none")
        let here = sidecarText("bot_run_badge_local")
        let levels: [(label: String, card: String?, page: [String?], request: String?)] = [
            ("A2", tee, [holder, "A2"], holder),
            ("A1", tee, [tee, "A1"], tee),
            ("AP", provider, [provider, "AP"], provider),
            ("none", open, [open], open),
            ("local", here, [here], here),
            // one of a newer core
            ("Z9", "Z9", ["Z9"], "Z9"),
            ("", nil, [], nil),
        ]
        for level in levels {
            let copy = PrivacyScreen.Copy(
                provider: "Example provider", model: "Example model", label: level.label, at: nil, isExposed: false
            )
            let who = ["Example provider", "Example model"]
            let card = KitRules.facts(who + [level.card]).map { sidecarText("private_already_sent", $0) }
            #expect(BotPrivacyWords.copy(copy) == card, "\(level.label) on the card")
            #expect(PrivacyWords.who(copy) == KitRules.facts(who + level.page), "\(level.label) on its page")
            #expect(
                goesTo(label: level.label) == KitRules.facts(["Example provider", level.request]),
                "\(level.label) in a request"
            )
        }
        #expect(Set([tee, holder, provider, open, here]).count == 5)
    }

    @Test func howAMachineReachesTheInternetIsSaidInWords() {
        let ways: [(way: String, words: String?)] = [
            ("none", sidecarText("private_egress_none")),
            ("direct", sidecarText("private_egress_direct")),
            ("auto", sidecarText("private_egress_network")),
            ("exits", sidecarText("private_egress_network")),
            // no words would be true
            ("another", nil),
            ("", nil),
        ]
        for (way, words) in ways {
            #expect(goesTo(egress: way) == KitRules.facts(["Example provider", words]), "\(way)")
        }
        // a service's has none of them
        #expect(HumanInputForm.facts(request { _ in }) == nil)
    }

    @Test func anAddressThatLooksLikeAnotherNamesThatOne() {
        #expect(
            HumanInputForm.address(flagId: SdkSidecarHumanInputAddressLookalike, resembles: "example.com")
                == sidecarText("private_address_resembles", sidecarAddress("example.com"))
        )
        #expect(
            HumanInputForm.address(flagId: SdkSidecarHumanInputAddressLookalike) == sidecarText("private_address_lookalike")
        )
    }

    @Test func aSavedValueForAnotherPlaceIsSaidToBeUnused() {
        func field(_ savedFor: String) -> HumanInputScreen.Field {
            .init(label: "token", kindId: "", isSaved: false, canUseForRun: false, canSave: false, savedFor: savedFor)
        }
        #expect(HumanInputForm.savedElsewhere(field(""), destination: "https://a.example") == nil)
        #expect(
            HumanInputForm.savedElsewhere(field("https://b.example"), destination: "https://a.example")
                == sidecarText("private_saved_elsewhere", sidecarName("token"), sidecarAddress("https://b.example"))
        )
        #expect(
            HumanInputForm.savedElsewhere(field("https://a.example"), destination: "https://a.example")
                == sidecarText("private_saved_other_connection", sidecarName("token"), sidecarAddress("https://a.example"))
        )
    }

    @Test func aCheckThatDidNotPassIsSaidOnTheSameRequest() {
        #expect(HumanInputForm.unverified(request()) == nil)
        #expect(HumanInputForm.unverified(request { $0.isUnverified = true }) == sidecarText("private_unverified"))
    }

    private func request(_ change: (inout HumanInputScreen) -> Void = { _ in }) -> HumanInputScreen {
        var request = HumanInputScreen()
        request.version = 3
        request.requestId = "one"
        request.requestVersion = 1
        request.canSubmit = true
        request.agent = "scout"
        request.call = "ssh dana@example.com"
        request.destination = "https://example.com"
        request.notAfterMillis = 1_000
        request.fields = [.init(label: "Password", kindId: "password", isSaved: false, canUseForRun: true, canSave: true)]
        change(&request)
        return request
    }

    @Test func whatWaitsBehindARequestLeavesItAsItIs() {
        #expect(request { $0.version = 4 }.isSameRequest(as: request()))
        #expect(request { $0.pendingCount = 2 }.isSameRequest(as: request()))
        // its own words changed: what is typed stays, and only its new version
        // can be answered
        #expect(request { $0.requestVersion = 2 }.isSameRequest(as: request()))
        #expect(request { $0.endedId = SdkSidecarHumanInputExpired }.isSameRequest(as: request()))
    }

    @Test func anotherRequestIsAnotherEvenWhenItAsksTheSame() {
        let changes: [(inout HumanInputScreen) -> Void] = [
            { $0.requestId = "two" },
            { $0.requestId = "" },
            { $0.fields = [.init(label: "Password", kindId: "code", isSaved: false, canUseForRun: true, canSave: true)] },
            { $0.canSubmit = false },
        ]
        for change in changes {
            #expect(!request(change).isSameRequest(as: request()))
        }
    }

    @Test func submitTakesTheValuesAndEmptiesTheFields() {
        let entry = HumanInputEntry(count: 2)
        let field = UITextField()
        field.text = "s3cret é"
        entry.slots[0].field = field
        #expect(entry.uses == [.once, .once])
        entry.uses[0] = .run

        let taken = entry.take([
            .init(label: "Password", kindId: "password", isSaved: false, canUseForRun: true, canSave: true),
            .init(label: "User", kindId: "login", isSaved: true, canUseForRun: false, canSave: false),
        ])

        #expect(taken.count == 2)
        #expect(taken[0].bytes?.data == Data("s3cret é".utf8))
        #expect(taken[0].use == .run)
        #expect(taken[1].bytes == nil)
        #expect(taken[1].use == .once)
        #expect(field.text?.isEmpty != false)
    }
}
#endif
