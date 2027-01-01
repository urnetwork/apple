//
//  ScreenPressTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/**
 * The main things a person does, each on the app's own screen (owner decision
 * 1724): the press that the screen draws (ScreenPresses), the call it makes of
 * the screen's controller, here a stand-in that writes it down, and the words
 * in which the screen then says what came of it, or that nothing did.
 */
struct ScreenPressTests {

    private final class Calls: SetUpActs, WaitingActs, LostKeysActs, RestoreActs, StorageActs, DisclosureActs,
        OtherDevicesActs, ApprovalActs, MailHomeActs, MailInboxActs, MailSearchActs, MailComposeActs, MailSwitchActs,
        MailSenderActs, MailBlockActs, BotRunSending, BotQuestionActs, BotAttachedActs, BotLeftOpenActs,
        ComputeSpendActs, ComputeBuyActs, StorageMoveActs, StorageCopiesActs, StorageBringBackActs, OldVersionsActs,
        BotRequestAnswering, SidecarRetrying {
        var made: [String] = []
        private func note(_ call: String) { made.append(call) }

        func begin() { note("setUp") }
        func wroteDown() { note("wroteDown") }
        func enter(code: String) { note("enter \(code)") }
        func open(code: String) { note("open \(code)") }
        func startNew() { note("startNew") }
        func restore(words: String) -> Bool {
            note("restore \(words)")
            return true
        }
        func startExport(in folder: URL) { note("export \(folder.lastPathComponent)") }
        func saveCap(_ byteCount: Int64, of part: StorageScreen.Part) { note("cap \(part.id) \(byteCount)") }
        func acknowledge(_ detail: DisclosuresScreen.Detail) { note("acknowledge \(detail.version)") }
        func revoke(_ revocation: OtherDevicesScreen.Revocation) { note("revoke \(revocation.deviceName)") }
        func approve(_ approval: PendingApproval) { note("approve \(approval.version)") }
        func sendForSession(_ approval: PendingApproval) { note("session \(approval.version)") }
        func deny(_ approval: PendingApproval) { note("deny \(approval.version)") }
        func createAddress() { note("createAddress") }
        func save() { note("saveInbox") }
        func delete(_ address: String) { note("deleteInbox \(address)") }
        func setText(_ text: String) { note("search \(text)") }
        func sendMail() { note("sendMail") }
        func setSendWhenApproved(_ isOn: Bool) { note("sendWhenApproved \(isOn)") }
        func turnOn() { note("turnOnMail") }
        func blockSender(_ key: String) { note("block \(key)") }
        func unblock(_ key: String) { note("unblock \(key)") }
        func sendMessage() { note("sendMessage") }
        func stopTurn() { note("stopTurn") }
        func send(_ key: String) { note("answer \(key)") }
        func answer(_ run: BotAttachedScreen.Run, _ prompt: BotAttachedScreen.Prompt, isAllowed: Bool) {
            note("prompt \(run.id) \(prompt.id) \(isAllowed)")
        }
        func finish(_ row: BotLeftOpenScreen.Row) { note("finish \(row.id)") }
        func drop(_ row: BotLeftOpenScreen.Row) { note("drop \(row.id)") }
        func restore(_ row: BotLeftOpenScreen.Row) { note("bringBack \(row.id)") }
        func setChargesShown(_ isShown: Bool) { note("chargesShown \(isShown)") }
        func setWindow(_ windowId: String) { note("window \(windowId)") }
        func accept(_ terms: ComputeBalanceScreen.Terms) { note("acceptTerms \(terms.version)") }
        func choose(_ plan: ComputePlansScreen.Plan) { note("choose \(plan.id)") }
        func press(_ actionId: String, of move: StorageMoveScreen.Move) { note("move \(actionId) \(move.key)") }
        func choose(_ place: StorageMoveScreen.Place) { note("moveTo \(place.id)") }
        func keep(on row: StorageCopiesScreen.Row) { note("keepCopy \(row.id)") }
        func bringBack() { note("bringBack") }
        func canDelete(_ choice: OldVersionsScreen.Choice, name: String, word: String) -> Bool {
            name == choice.confirmName
        }
        func delete(_ choice: OldVersionsScreen.Choice, name: String, word: String) {
            note("deleteOld \(choice.path) \(name)")
        }
        func choose(_ key: String, _ option: String) { note("choose \(key) \(option)") }
        func confirm(_ key: String, _ isConfirmed: Bool) { note("confirm \(key) \(isConfirmed)") }
        func setText(_ key: String, _ text: String) { note("text \(key) \(text)") }
        func sendText(_ key: String) { note("sendText \(key)") }
        func cancel(_ key: String) { note("cancel \(key)") }
        func setAlwaysWait(plan: String, _ waits: Bool) { note("alwaysWait \(plan) \(waits)") }
        func setUserUnlocked(_ unlocked: Bool) { note("userUnlocked \(unlocked)") }
        func retry() { note("retry") }
    }

    /// The app as it opens again: its screen of the set-up, over a stand-in
    /// that holds where the set-up stood.
    private final class Reopened: SidecarScreenController {
        private(set) var calls: [String] = []
        func listen(_ changed: @escaping () -> Void) -> () -> Void {
            calls.append("listen")
            return {}
        }
        func start() { calls.append("start") }
        func stop() {}
        func close() {}
        func read(after held: SetUpScreen?) -> SetUpScreen? {
            calls.append(held == nil ? "read all" : "read on")
            return SetUpScreen(version: 1, stateId: SetUpName.words, words: SetUpWords(["abandon", "ability"]))
        }
    }

    private let storageRefused = SdkSidecarStorageNoticeRefused

    private var actRefused: String { sidecarText("storage_act_refused") }

    // MARK: start

    @Test func theSetUpPressBeginsAndARefusalIsSaid() throws {
        let calls = Calls()
        Press.setUp(SetUpScreen(), acts: calls) { $0(calls) }.run()
        #expect(calls.made == ["setUp"])
        #expect(SetUpScreen(errorId: "offline").error == sidecarText("sidecar_state_no_connection"))
        #expect(SetUpScreen(errorId: "a newer one").error == sidecarText("set_up_error_failed"))
    }

    @Test func theWordsAreShownAndWroteThemDownTellsTheSdk() {
        let calls = Calls()
        let screen = SetUpScreen(stateId: SetUpName.words, words: SetUpWords(["abandon", "ability"]))
        #expect(screen.words?.list == ["abandon", "ability"])
        let press = Press.wroteDown(screen) { $0(calls) }
        #expect(press.isEnabled)
        press.run()
        #expect(calls.made == ["wroteDown"])
        #expect(SetUpScreen(errorId: "presence").error == sidecarText("set_up_error_presence"))
    }

    @MainActor
    @Test func theAppOpenedAgainShowsTheSetUpWhereItStood() async {
        var opened: [Reopened] = []
        for id in [1, 2] {
            // the app quit in between: nothing of the first is handed on
            let holder = SidecarScreenHolder<Reopened, Reopened> { $0 }
            let controller = Reopened()
            holder.follow(controller, id: id, isShown: true)
            for _ in 0..<1000 where holder.screen == nil {
                await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
                await Task.yield()
            }
            #expect(holder.screen?.stateId == SetUpName.words)
            #expect(holder.screen?.words?.list == ["abandon", "ability"])
            opened.append(controller)
        }
        #expect(opened.map(\.calls) == [["listen", "start", "read all"], ["listen", "start", "read all"]])
    }

    @MainActor
    @Test func retrySaysThatTheDeviceIsUnlockedAndAsksAgain() {
        let calls = Calls()
        #expect(SidecarHostState.locked(canRetry: true).action == .retry)
        #expect(SidecarHostState.locked(canRetry: true).wordsId == "sidecar_state_locked")
        SidecarAppConnection.retryUnlocked(calls)
        #expect(calls.made == ["userUnlocked true", "retry"])
    }

    @Test func theYesToTheDisclosureIsOfTheWordsThatWereRead() {
        let calls = Calls()
        let detail = DisclosuresScreen.Detail(
            version: 7, key: "mail", groupId: "", standingId: "", text: DisclosureText(SdkSidecarDisclosureText()),
            canAcknowledge: true, isAcknowledging: false, acknowledgedAt: nil, acknowledgedDeviceName: ""
        )
        let press = Press.acknowledge(detail, label: "Yes", acts: calls)
        #expect(press.isEnabled && press.needsAll)
        press.run()
        #expect(calls.made == ["acknowledge 7"])
        #expect(DisclosuresWords.notice(SdkSidecarDisclosuresNoticeRefused) == sidecarText("disclosures_refused"))
    }

    // MARK: devices

    private func request(_ version: Int64) -> PendingApproval {
        .init(
            version: version, key: "one", kindId: "request", actionId: "mail_send", approvalId: "", deviceName: "",
            deviceId: "", memberId: "", at: nil, safetyNumber: "4831", text: "", useCount: 1, isTemplate: false,
            reasons: [], meanings: [], warnings: [], lines: [], supportLines: [], events: [], oldDevices: [],
            asksPresence: false, asksCompare: false, isCompared: false, offersApprove: true, canApprove: true,
            canDeny: true, canRevoke: false
        )
    }

    @Test func onlyTheSessionChoiceIncludesFutureMail() {
        let calls = Calls()
        var card = request(2)
        let single = Press.sendForSession(card, isIdle: true, acts: calls)
        #expect(!single.isEnabled)
        single.run()
        card.mailSession = true
        let once = Press.approve(card, isIdle: true, acts: calls)
        let session = Press.sendForSession(card, isIdle: true, acts: calls)
        #expect(once.label == sidecarText("approval_mail_send_one"))
        #expect(session.label == sidecarText("burner_send"))
        #expect(once.needsAll && session.needsAll && session.isEnabled)
        #expect(!Press.sendForSession(card, isIdle: false, acts: calls).isEnabled)
        once.run()
        session.run()
        #expect(calls.made == ["approve 2", "session 2"])
    }

    @Test func aDeviceIsLetInByTheYesToItsRequest() {
        let calls = Calls()
        Press.approve(request(3), isIdle: true, acts: calls).run()
        #expect(calls.made == ["approve 3"])
        #expect(!Press.approve(request(3), isIdle: false, acts: calls).isEnabled)
        #expect(PendingApprovalWords.outcome(id: SdkSidecarApprovalsOutcomeDone, text: "")
            == sidecarText("settings_approvals_recorded"))
        #expect(PendingApprovalWords.outcome(
            id: SdkSidecarApprovalsOutcomeNone, text: "", closedId: SdkSidecarApprovalsClosedChanged
        ) == sidecarText("settings_approvals_changed"))
    }

    @Test func anAgentIsToldYesOrNoByItsRequest() {
        let calls = Calls()
        Press.approve(request(4), isIdle: true, acts: calls).run()
        Press.deny(request(5), isIdle: true, acts: calls).run()
        Press.confirm("ask", true, canAnswer: true, acts: calls).run()
        Press.confirm("ask", false, canAnswer: true, acts: calls).run()
        #expect(calls.made == ["approve 4", "deny 5", "confirm ask true", "confirm ask false"])
        #expect(PendingApprovalWords.outcome(id: SdkSidecarApprovalsOutcomeDone, text: "")
            == sidecarText("settings_approvals_recorded"))
    }

    @Test func removingADeviceTellsTheSdkWhichAndSaysWhyNot() {
        let calls = Calls()
        var revocation = OtherDevicesScreen.Revocation()
        revocation.deviceName = "Old laptop"
        Press.revoke(revocation, label: "Remove", acts: calls).run()
        #expect(calls.made == ["revoke Old laptop"])
        revocation.refusalId = SdkSidecarCodeRevokeMoving
        #expect(OtherDevicesWords.refusal(revocation)
            == sidecarText("other_device_moving", sidecarName("Old laptop")))
    }

    @Test func theRecoveryCodeLetsThisDeviceBackIn() {
        let calls = Calls()
        #expect(!Press.enter(code: " ", isOffline: false, acts: calls).isEnabled)
        #expect(!Press.enter(code: "abandon", isOffline: true, acts: calls).isEnabled)
        Press.enter(code: "abandon ability", isOffline: false, acts: calls).run()
        #expect(calls.made == ["enter abandon ability"])
        #expect(WaitingScreen(errorId: "checksum").codeError == sidecarText("recovery_code_checksum"))
    }

    @Test func lostKeysOpenByTheCodeOrStartAnewAndSayWhyNot() {
        let calls = Calls()
        Press.openWithCode("abandon ability", acts: calls).run()
        let anew = Press.startNew(acts: calls)
        #expect(anew.isDanger)
        anew.run()
        #expect(calls.made == ["open abandon ability", "startNew"])
        #expect(LostKeysScreen(codeErrorId: "RECOVERY_UNLOCK_WRONG_CODE").codeError { _ in "" }
            == sidecarText("recovery_code_wrong"))
        #expect(LostKeysScreen(startErrorId: "START_OVER_RETRY").startError == sidecarText("lost_keys_start_failed"))
    }

    // MARK: the storage

    @Test func aChosenFolderStartsTheExportAndARefusalIsSaid() {
        let calls = Calls()
        Press.export(.success(URL(fileURLWithPath: "/disk/backup")), acts: calls)
        Press.export(.failure(CocoaError(.userCancelled)), acts: calls)
        #expect(calls.made == ["export backup"])
        #expect(StorageWords.notice(storageRefused, "") == actRefused)
    }

    @Test func theWordsOfAnExportRestoreItAndARefusalIsSaid() {
        let calls = Calls()
        #expect(Press.restore(acts: calls)("abandon ability"))
        #expect(!Press.restore(acts: nil)("abandon"))
        #expect(calls.made == ["restore abandon ability"])
        #expect(RestoreScreen.words(SdkSidecarStorageRestoreErrorNoWords)
            != RestoreScreen.words(SdkSidecarStorageRestoreErrorNoRoom))
    }

    @Test func saveSetsHowMuchThisDeviceKeeps() {
        let calls = Calls()
        let part = StorageScreen.Part(
            id: SdkSidecarStoragePartCache, usedByteCount: 1, capByteCount: 1 << 30, capChoices: [0, 1 << 30],
            diskByteCount: 0, diskFreeByteCount: 0
        )
        #expect(!Press.saveCap(1 << 30, of: part, acts: calls).isEnabled)
        Press.saveCap(2 << 30, of: part, acts: calls).run()
        #expect(calls.made == ["cap \(SdkSidecarStoragePartCache) \(2 << 30)"])
        #expect(StorageWords.notice(storageRefused, "no room") == "no room")
    }

    @Test func deletingFromTheStorageTakesTheNameAsTyped() {
        let calls = Calls()
        let given = SdkSidecarOldVersionsChoice()
        given.path = "Notes/plan.md"
        given.confirmName = "plan.md"
        let choice = OldVersionsScreen.Choice(given)
        #expect(!Press.deleteOld(choice, name: "plan", word: "", canType: true, acts: calls).isEnabled)
        let press = Press.deleteOld(choice, name: "plan.md", word: "", canType: true, acts: calls)
        #expect(press.isEnabled && press.isDanger)
        press.run()
        #expect(calls.made == ["deleteOld Notes/plan.md plan.md"])
        #expect(StorageWords.notice(storageRefused, "") == actRefused)
    }

    private var move: StorageMoveScreen.Move {
        .init(
            key: "m", stepId: SdkSidecarStorageMoveStepReview,
            from: .init(id: "d", storeId: SdkSidecarStorageStoreIsland, name: ""), to: nil, places: [], planVersion: 3,
            byteCount: 4_000_000, roomByteCount: nil, hasNoRoom: false, remainingMillis: 0, canStart: true,
            canPause: false, canResume: false, notHereId: ""
        )
    }

    @Test func moveStartsTheMoveThatIsShownAndARefusalIsSaid() {
        let calls = Calls()
        Press.startMove(move, isIdle: true, acts: calls).run()
        #expect(calls.made == ["move \(SdkSidecarStorageActionStart) m"])
        #expect(!Press.startMove(move, isIdle: false, acts: calls).isEnabled)
        #expect(StorageWords.notice(storageRefused, "") == actRefused)
    }

    @Test func theStorageIsBroughtHomeToTheChosenPlace() {
        let calls = Calls()
        let home = StorageMoveScreen.Place(id: "d", storeId: SdkSidecarStorageStoreIsland, name: "", isThisDevice: true)
        Press.moveTo(home, acts: calls)()
        Press.startMove(move, isIdle: true, acts: calls).run()
        #expect(calls.made == ["moveTo d", "move \(SdkSidecarStorageActionStart) m"])
        #expect(StorageWords.notice(SdkSidecarStorageNoticeNoUnlock, "") == sidecarText("approval_unlock_unsupported"))
    }

    @Test func bringBackAsksForTheChosenPartsAndSaysWhyNot() {
        let calls = Calls()
        var screen = StorageBringBackScreen()
        screen.chosenByteCount = 5_000_000
        screen.can.bring = true
        Press.bringBack(screen, acts: calls).run()
        #expect(calls.made == ["bringBack"])
        #expect(StorageBringBackWords.error(SdkSidecarStorageBringBackErrorRoom)
            == sidecarText("storage_back_error_room"))
    }

    @Test func aCopyIsKeptOnTheChosenComputerAndARefusalIsSaid() {
        let calls = Calls()
        let row = StorageCopiesScreen.Row(
            id: "desk", groupId: SdkSidecarStorageCopyGroupCopies, deviceName: "desk", isThisDevice: false,
            stateId: "", doneByteCount: 0, totalByteCount: 0, unreadCount: 0, currentAt: nil,
            actionId: SdkSidecarStorageCopyActionAdd, canRemove: false
        )
        Press.keepCopy(row, isIdle: true, acts: calls).run()
        #expect(calls.made == ["keepCopy desk"])
        #expect(StorageWords.notice(storageRefused, "") == actRefused)
    }

    // MARK: mail

    private func refusedTask(_ errorId: String) -> BurnerTask {
        var task = BurnerTask()
        task.state = SdkSidecarMailTaskRefused
        task.errorId = errorId
        return task
    }

    @Test func turningMailOnAndTheFirstAddressAreAskedAndRefusalsSaid() {
        let calls = Calls()
        Press.turnMailOn(acts: calls)()
        Press.createAddress(acts: calls)()
        #expect(calls.made == ["turnOnMail", "createAddress"])
        #expect(RecordsWords.task(refusedTask("new_error")) == sidecarText("burner_unavailable"))
        #expect(BurnerAddressWords.refusal("MAIL_INVALID") == sidecarText("burner_check_invalid"))
    }

    @Test func anAddressIsMadeChangedAndRemoved() {
        let calls = Calls()
        Press.createAddress(acts: calls)()
        #expect(!Press.saveInbox(canSave: false, acts: calls).isEnabled)
        Press.saveInbox(canSave: true, acts: calls).run()
        Press.deleteInbox("shop@example.com", label: "Delete", acts: calls).run()
        #expect(calls.made == ["createAddress", "saveInbox", "deleteInbox shop@example.com"])
        #expect(refusedTask("MAIL_REFUSED").words(unknown: "", refused: burnerRefusal) == actRefused)
    }

    @Test func aPressOnAMailRowOpensThatMail() {
        var opened: [String] = []
        Press.openMessage("m1") { route in
            if case .message(let id) = route {
                opened.append(id)
            }
        }()
        #expect(opened == ["m1"])
    }

    @Test func whatIsTypedIsSearched() {
        let calls = Calls()
        Press.search(acts: calls)("invoice")
        #expect(calls.made == ["search invoice"])
        #expect(SearchWords.failed("") == nil)
        #expect(SearchWords.failed("MAIL_UNAVAILABLE") == sidecarText("burner_search_unavailable"))
    }

    @Test func sendSendsWithAndWithoutSendWhenApproved() {
        let calls = Calls()
        var screen = ComposeScreen()
        screen.canSend = true
        Press.sendMail(screen, acts: calls).run()
        Press.sendWhenApproved(false, acts: calls).run()
        Press.sendMail(screen, acts: calls).run()
        #expect(calls.made == ["sendMail", "sendWhenApproved true", "sendMail"])
        #expect(ComposeWords.refusal("MAIL_REFUSED") == sidecarText("burner_check_message_refused"))
    }

    @Test func aSenderIsBlockedAndUnblocked() {
        let calls = Calls()
        #expect(!Press.blockSender("s", label: "Block", isBusy: true, acts: calls).isEnabled)
        Press.blockSender("s", label: "Block", isBusy: false, acts: calls).run()
        Press.unblock("s", acts: calls)
        #expect(calls.made == ["block s", "unblock s"])
        #expect(refusedTask("new_error").words(unknown: "", refused: burnerRefusal) == sidecarText("burner_unavailable"))
    }

    // MARK: the bot

    @Test func aMessageIsSentAndTheTurnIsStopped() {
        let calls = Calls()
        Press.send(acts: calls)()
        let stop = Press.stopTurn(acts: calls)
        #expect(stop.isDanger)
        stop.run()
        #expect(calls.made == ["sendMessage", "stopTurn"])
        var acts = BotRunActs()
        acts.failedActId = SdkSidecarRunActStopJob
        acts.failedId = SdkSidecarRunActRefused
        #expect(BotRunActWords.failed(acts) == sidecarText("run_act_failed_refused_job"))
    }

    @Test func anAgentsQuestionIsAnswered() {
        let calls = Calls()
        let question = BotQuestionsScreen.Question(
            id: "q", version: 1, stateId: SdkSidecarRunQuestionWaiting, isTainted: false, isWorking: false,
            deadlineAt: nil, parts: [], isOneTap: false, canSend: true, canSendRecommended: false, failedReasonId: "",
            answers: [], why: ""
        )
        let press = Press.answer(question, acts: calls)
        #expect(press.isEnabled)
        press.run()
        #expect(calls.made == ["answer q"])
        #expect(BotRunWords.notTaken(SdkSidecarRunActOffline) == sidecarText("bot_thr_offline"))
    }

    @Test func aHarnessPromptIsAllowedOrDenied() {
        let calls = Calls()
        let prompt = BotAttachedScreen.Prompt(id: "p", text: "Run?", deviceName: "desk", stateId: "", canAnswer: true)
        let run = BotAttachedScreen.Run(
            id: "r", version: 1, deviceName: "desk", session: "", project: "", harness: "h", model: "", effort: "",
            task: "", sentAt: nil, stateId: "", position: 0, isAway: false, startsAfterTurn: false, reason: "",
            tool: "", lastWords: "", result: "", stopReason: "", prompt: prompt, canStop: false, canSteer: false,
            switchId: "", sendingId: "", failedId: "", unsentText: "", tierId: ""
        )
        Press.allow(prompt, of: run, isAllowed: true, acts: calls).run()
        Press.allow(prompt, of: run, isAllowed: false, acts: calls).run()
        #expect(calls.made == ["prompt r p true", "prompt r p false"])
        #expect(BotAttachedWords.failure(SdkSidecarAttachedFailedOffline) == sidecarText("bot_thr_offline"))
    }

    @Test func whatIsLeftOpenIsFinishedDroppedAndBroughtBack() {
        let calls = Calls()
        let row = BotLeftOpenScreen.Row(
            id: "item", version: 1, revision: "1", groupId: "group", kindId: SdkSidecarLeftOpenQuestion,
            stateId: SdkSidecarLeftOpenStateOpen, title: "Retry twice", isUntrusted: false, isLate: false,
            waitsSince: nil, closedAt: nil, restoreUntil: nil, repository: "", branch: "", deviceName: "",
            fromName: "", agentId: "", runCount: 1, canFinish: true, canDrop: true, canRestore: true,
            canRecommend: false, pageId: ""
        )
        Press.finish(row, acts: calls).run()
        Press.drop(row, acts: calls).run()
        Press.bringBackItem(row, acts: calls).run()
        #expect(calls.made == ["finish item", "drop item", "bringBack item"])
        let done = BotLeftOpenScreen.Outcome(id: "item", verbId: "", title: "Retry twice")
        #expect(!BotLeftOpenWords.outcome(done).isEmpty)
    }

    // MARK: compute

    @Test func theChargesAreReadForTheChosenTime() {
        let calls = Calls()
        Press.showCharges(acts: calls)
        Press.setWindow(acts: calls)("recent")
        #expect(calls.made == ["chargesShown true", "window recent"])
        #expect(ComputeBalanceWords.recentWindow(dayCount: 30) == sidecarText("compute_window_month"))
    }

    @Test func theWebSearchTermsAreAcceptedAndARefusalIsSaid() {
        let calls = Calls()
        let terms = ComputeBalanceScreen.Terms(
            version: "2", text: "Terms", canAccept: true, isAccepted: false, isCurrent: false, acceptedMillis: 0,
            stateId: "", errorId: ""
        )
        Press.acceptSearchTerms(terms, acts: calls).run()
        #expect(calls.made == ["acceptTerms 2"])
        #expect(ComputeBalanceWords.searchNotAccepted(SdkSidecarComputeErrorTermsChanged)
            == sidecarText("compute_search_terms_changed"))
    }

    @Test func choosingAPlanBuysItAndSaysWhatIsMissing() {
        let calls = Calls()
        let plan = ComputePlansScreen.Plan(
            id: "mini", name: "Mini", isCompute: true, priceStateId: SdkSidecarComputePriceMonth,
            monthNanoUsd: 5_000_000_000, storePrice: "", credits: 5, isCurrent: false, isChosen: false, productId: ""
        )
        Press.buy(plan, acts: calls)()
        #expect(calls.made == ["choose mini"])
        var screen = ComputePlansScreen()
        screen.purchase.stateId = SdkSidecarComputePurchaseSignIn
        #expect(ComputePlanWords.said(screen.purchase) == .init(why: sidecarText("compute_pay_guest")))
    }
}
