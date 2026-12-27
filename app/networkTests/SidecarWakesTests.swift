//
//  SidecarWakesTests.swift
//  networkTests
//
//  What the app does with a push, as SidecarAppConnection wires it: what it
//  asks the sdk's host, which notices it shows and takes away, what it counts
//  as shown, and when the phone's push token is the server's. What waits and
//  who may see it are the sdk's rules (its sidecar_app_host_wake_test.go).
//

#if os(iOS)
import Foundation
import Testing
@preconcurrency import URnetworkSdk
@testable import URnetwork

@MainActor
struct SidecarWakesTests {

    /// The sdk's host.
    private final class Core: SidecarWakeCore {
        struct Ask {
            let classId: String
            let version: String
            let mayNotify: Bool
            let budgetMillis: Int64
            let ended: @MainActor (SidecarWakeAnswer) -> Void
        }

        var asks: [Ask] = []
        var stopCount = 0
        var refused: Set<String> = []
        var shownKeys: [String] = []

        func wake(
            classId: String, version: String, mayNotify: Bool, budgetMillis: Int64,
            ended: @escaping @MainActor (SidecarWakeAnswer) -> Void
        ) -> () -> Void {
            asks.append(Ask(
                classId: classId, version: version, mayNotify: mayNotify, budgetMillis: budgetMillis, ended: ended
            ))
            return { self.stopCount += 1 }
        }

        func mayShow(_ key: String) -> Bool { !refused.contains(key) }

        func shown(_ key: String) async { shownKeys.append(key) }
    }

    /// What the system shows, with whose each is.
    private final class Shade: SidecarNoticeShade, @unchecked Sendable {
        var isAllowed = true
        var standing: [String: String] = [:]
        /// runs while the system takes a notice
        var whileShowing: @MainActor () -> Void = {}

        func mayNotify() async -> Bool { isAllowed }

        func show(_ notice: SidecarWaitingNotice, ownerId: String) async -> Bool {
            guard isAllowed else { return false }
            await whileShowing()
            standing[notice.key] = ownerId
            return true
        }

        func takeAway(_ keys: [String]) { keys.forEach { standing[$0] = nil } }

        func withdraw(keeping ownerId: String) {
            standing = standing.filter { !ownerId.isEmpty && $0.value == ownerId }
        }
    }

    @MainActor
    private final class App {
        let core = Core()
        let shade = Shade()
        let wakes: SidecarWakes
        var outcomes: [SidecarWakeOutcome] = []

        init(clientId: String = "phone") {
            wakes = SidecarWakes(core: core, shade: shade)
            // as a push starts the app: nobody is known yet, then the host is
            wakes.follow(.off, networkId: "", clientId: "")
            wakes.follow(.starting, networkId: "network", clientId: clientId)
            wakes.follow(.paused, networkId: "network", clientId: clientId)
        }

        @discardableResult
        func wake() async -> () -> Void {
            let count = core.asks.count
            let stop = wakes.wake(classId: SdkSidecarWakeClassEvs, version: "7", budgetMillis: 25_000) {
                self.outcomes.append($0)
            }
            await until { count < self.core.asks.count }
            return stop
        }

        func answer(_ notices: [SidecarWaitingNotice] = [], ended: [String] = [], endId: String = SdkSidecarWakeEndRead) async {
            let count = outcomes.count
            core.asks.last?.ended(SidecarWakeAnswer(endId: endId, notices: notices, endedKeys: ended))
            await until { count < self.outcomes.count }
        }

        func until(_ isDone: () -> Bool) async {
            for _ in 0..<1000 where !isDone() {
                await Task.yield()
            }
        }
    }

    private static func approval(_ id: String) -> SidecarWaitingNotice {
        .init(key: "approval-\(id)", kindId: SdkSidecarWakeNoticeApproval, link: "approval:\(id)")
    }

    @Test func aClosedAppShowsWhatWaitsAndSaysSo() async {
        let app = App()
        await app.wake()
        #expect(app.core.asks.map(\.classId) == ["evs"])
        #expect(app.core.asks.map(\.version) == ["7"])
        #expect(app.core.asks.map(\.budgetMillis) == [25_000])
        // no screen has told the host of an app that a push started
        #expect(app.core.asks.map(\.mayNotify) == [true])
        #expect(app.outcomes.isEmpty)
        await app.answer([Self.approval("one"), Self.approval("two")])
        #expect(Set(app.shade.standing.keys) == ["approval-one", "approval-two"])
        #expect(app.core.shownKeys == ["approval-one", "approval-two"])

        // one was answered on another device
        await app.wake()
        await app.answer(ended: ["approval-one"])
        #expect(Set(app.shade.standing.keys) == ["approval-two"])
        await app.wake()
        await app.answer()
        await app.wake()
        await app.answer(endId: SdkSidecarWakeEndLocked)
        #expect(app.outcomes == [.found, .found, .nothing, .unread])
        #expect(app.core.shownKeys.count == 2)
    }

    @Test func aNoticeThatDoesNotStandIsNotCountedAsShown() async {
        let refused = App()
        refused.core.refused = ["approval-one"]
        await refused.wake()
        await refused.answer([Self.approval("one")])
        #expect(refused.shade.standing.isEmpty)
        #expect(refused.core.shownKeys.isEmpty)

        let off = App()
        off.shade.isAllowed = false
        await off.wake()
        #expect(off.core.asks.map(\.mayNotify) == [false])
        await off.answer([Self.approval("one")])
        #expect(off.core.shownKeys.isEmpty)
    }

    @Test func whatStandsAsTheAppOpensIsTakenAwayAgain() async {
        let app = App()
        await app.wake()
        // the app comes to the front while the system takes the notice
        app.shade.whileShowing = { app.core.refused = ["approval-one"] }
        await app.answer([Self.approval("one")])
        #expect(app.shade.standing.isEmpty)
        #expect(app.core.shownKeys.isEmpty)
    }

    @Test func aWakeUnderWayAsThePersonSignsOutShowsNothing() async {
        let app = App()
        await app.wake()
        await app.answer([Self.approval("one")])
        await app.wake()
        app.wakes.leave()
        #expect(app.shade.standing.isEmpty)
        // the host still has the account, and would let it show
        app.wakes.follow(.online, networkId: "network", clientId: "phone")
        await app.answer([Self.approval("two")])
        #expect(app.shade.standing.isEmpty)
        #expect(app.core.shownKeys == ["approval-one"])

        // the same person's next sign-in is another client
        app.wakes.follow(.notSignedIn, networkId: "", clientId: "")
        app.wakes.follow(.online, networkId: "network", clientId: "phone again")
        await app.wake()
        await app.answer([Self.approval("three")])
        #expect(Set(app.shade.standing.keys) == ["approval-three"])

        // and as it leaves while the system takes the notice
        await app.wake()
        app.shade.whileShowing = { app.wakes.leave() }
        await app.answer([Self.approval("four")])
        #expect(app.shade.standing.isEmpty)
    }

    @Test func aNoticeStaysOverTheStartsOfTheAppAndGoesForAnotherSignIn() async {
        let app = App()
        await app.wake()
        await app.answer([Self.approval("one")])
        let held = app.shade.standing
        let next = App()
        next.shade.standing = held
        next.wakes.follow(.online, networkId: "network", clientId: "phone")
        #expect(next.shade.standing == held)
        next.wakes.follow(.online, networkId: "network", clientId: "another")
        #expect(next.shade.standing.isEmpty)
    }

    @Test func iOSTakingItsTimeBackStopsTheWake() async {
        let app = App()
        let early = app.wakes.wake(classId: SdkSidecarWakeClassEvs, version: "7", budgetMillis: 25_000) {
            app.outcomes.append($0)
        }
        early()
        await app.until { !app.outcomes.isEmpty }
        #expect(app.outcomes == [.unread])
        #expect(app.core.asks.isEmpty)

        let stop = await app.wake()
        stop()
        #expect(app.core.stopCount == 1)

        #expect(SidecarAppConnection.budgetMillis(SdkSidecarAppWindowWake, remaining: .greatestFiniteMagnitude) == 25_000)
        #expect(SidecarAppConnection.budgetMillis(SdkSidecarAppWindowWake, remaining: 12) == 10_000)
        #expect(SidecarAppConnection.budgetMillis(SdkSidecarAppWindowWake, remaining: 1) == 0)
    }

    // MARK: the words

    @Test func aNoticeSaysOnlyThatSomethingWaits() throws {
        for (notice, text, link) in [
            (Self.approval("id-one"), "An approval waits for you", "approval:id-one"),
            (
                SidecarWaitingNotice(key: "answer-3d", kindId: SdkSidecarWakeNoticeAnswer, link: "answer:id-three"),
                "Your request was answered", "answer:id-three"
            ),
            (
                SidecarWaitingNotice(key: "mail-2e", kindId: SdkSidecarWakeNoticeMail, link: "mail:202612/id-two"),
                "New mail in Burner", "mail:202612/id-two"
            ),
        ] {
            let content = try #require(SidecarNotices.content(notice, ownerId: "owner"))
            #expect(content.body == text)
            #expect(content.title.isEmpty && content.subtitle.isEmpty)
            // no button: a tap opens the app and decides nothing
            #expect(content.categoryIdentifier.isEmpty)
            #expect(Set(content.userInfo.values.compactMap { $0 as? String }) == [link, "owner"])
        }
        let unknown = SidecarWaitingNotice(key: "other-1", kindId: "other", link: "other:1")
        #expect(SidecarNotices.content(unknown, ownerId: "owner") == nil)
    }

    @Test func manyAreOneNoticeAndTheQuietHoursAreQuiet() throws {
        for kindId in [
            SdkSidecarWakeNoticeApproval, SdkSidecarWakeNoticeAnswer, SdkSidecarWakeNoticeHeld,
            SdkSidecarWakeNoticeSecurity, SdkSidecarWakeNoticeFinish, SdkSidecarWakeNoticeMail,
        ] {
            let notice = SidecarWaitingNotice(key: "many", kindId: kindId, link: "approvals", count: 3, isQuiet: true)
            let content = try #require(SidecarNotices.content(notice, ownerId: "owner"))
            #expect(content.body.contains("3"))
            #expect(content.sound == nil)
            #expect(content.interruptionLevel == .passive)
        }
        #expect(SidecarNotices.content(Self.approval("one"), ownerId: "owner")?.sound != nil)
    }

    @Test func whatEndedSaysHow() {
        let reasons = [
            SdkSidecarWakeReasonGoalDone, SdkSidecarWakeReasonStopped, SdkSidecarWakeReasonFailed,
            SdkSidecarWakeReasonScheduleFailed, SdkSidecarWakeReasonSchedulePaused, SdkSidecarWakeReasonAnswered,
        ]
        let texts = reasons.map {
            SidecarWaitingNotice(key: "end", kindId: SdkSidecarWakeNoticeFinish, link: "program:1", reasonId: $0).text
        }
        #expect(!texts.contains(nil))
        #expect(Set(texts).count == reasons.count)
        // one that this build doesn't know isn't guessed at
        #expect(SidecarWaitingNotice(key: "end", kindId: SdkSidecarWakeNoticeFinish, link: "", reasonId: "other").text == nil)
    }

    @Test func aTimeOfDayIsTheSameMinuteBothWays() {
        for minute in [0, 1, 7 * 60, 22 * 60 + 30, 24 * 60 - 1] {
            #expect(NoticeHour.minute(of: NoticeHour.date(minute: minute)) == minute)
        }
        #expect(NoticeHour.minute(of: Date(timeIntervalSinceReferenceDate: -60)) == 24 * 60 - 1)
    }

    @Test func aPushNamesItsClassAndNothingElse() {
        let hint = SidecarWakeHint(userInfo: ["aps": ["content-available": 1], "t": "mail", "v": 12])
        #expect(hint?.classId == "mail")
        #expect(hint?.version == "12")
        #expect(SidecarWakeHint(userInfo: ["aps": ["content-available": 1]]) == nil)
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        #expect(modes?.contains("remote-notification") == true)
    }

    // MARK: the phone's own state

    @Test func thePhonesFirstUnlockIsOnFileFromTheAppsFirstTimeInFront() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let unlock = SidecarFirstUnlock(folder: folder)
        #expect(!unlock.isPast)
        unlock.note()
        #expect(unlock.isPast)
        #expect(!SidecarFirstUnlock(folder: nil).isPast)
    }

    @Test func aLookIsDueTwiceADay() throws {
        let name = UUID().uuidString
        let look = SidecarLookTime(defaults: try #require(UserDefaults(suiteName: name)))
        defer { look.defaults.removePersistentDomain(forName: name) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(look.isDue(now: now))
        look.note(now: now)
        #expect(!look.isDue(now: now.addingTimeInterval(60)))
        #expect(look.isDue(now: now.addingTimeInterval(SidecarLookTime.interval)))
        // the clock was set back
        #expect(look.isDue(now: now.addingTimeInterval(-60)))
        look.forget()
        #expect(look.isDue(now: now.addingTimeInterval(60)))
    }

    // MARK: the token

    @Test func theTokenIsPostedOnceForEachSidecarAndNeverAfterASignOut() {
        var registerCount = 0
        var unregisterCount = 0
        var posts: [String] = []
        var answers: [@MainActor (Bool) -> Void] = []
        let push = SidecarPushRegistration(
            register: { registerCount += 1 }, unregister: { unregisterCount += 1 }
        )
        let post: SidecarPushRegistration.Post = { token, answer in
            posts.append(token)
            answers.append(answer)
        }
        // no sidecar, so nobody to tell
        push.take(Data([0x0a, 0xff]))
        #expect(posts.isEmpty)
        push.follow(1, post: post)
        push.take(Data([0x0a, 0xff]))
        push.take(Data([0x0a, 0xff]))
        #expect(posts == ["0aff"])
        answers.removeFirst()(true)
        push.follow(1, post: post)
        #expect(registerCount == 1)
        // the server didn't take it: again the next time the person comes back
        push.take(Data([0x0b]))
        answers.removeFirst()(false)
        push.follow(1, post: post)
        #expect(registerCount == 2)
        push.take(Data([0x0b]))
        #expect(posts == ["0aff", "0b", "0b"])

        push.leave()
        push.take(Data([0x0c]))
        #expect(posts.count == 3)
        #expect(unregisterCount == 1)
        push.follow(nil, post: post)
        push.follow(2, post: post)
        push.take(Data([0x0c]))
        #expect(posts.last == "0c")
    }

    /// Also where the app has no device any more to sign out.
    @Test func everySignOutTakesWhatThePhoneKeepsForThePerson() {
        let manager = DeviceManager(startupMode: .production, automaticallyInitialize: false)
        var leaveCount = 0
        manager.accountLeaves = { leaveCount += 1 }
        #expect(manager.device == nil)
        #expect(manager.beginLogout())
        #expect(leaveCount == 1)
        // the first is still on its way
        #expect(!manager.beginLogout())
        #expect(leaveCount == 1)
    }

    // MARK: a tap

    @Test func aTapLandsOnTheApprovalOrTheMail() {
        #expect(
            AccountNavigationPath(screenId: SdkSidecarShellScreenApproval, itemId: "one")
                == .sidecar(.approvals(.waiting(approvalId: "one")))
        )
        #expect(
            AccountNavigationPath(screenId: SdkSidecarShellScreenTeamProjects, itemId: "one") == .sidecar(.team(.projects))
        )
        let burner = SidecarNavigator<BurnerRoute>()
        burner.land([SdkSidecarShellScreenMailMessage], itemId: "202612/two", isOnce: true)
        #expect(burner.path == [.message(id: "202612/two")])
        burner.land([SdkSidecarShellScreenMailMessage], itemId: "202612/three", isOnce: true)
        #expect(burner.path == [.message(id: "202612/three")])
        #expect(BurnerRoute(screenId: SdkSidecarShellScreenMailMessage, itemId: "") == nil)

        let taps = SidecarNoticeTaps()
        taps.tapped("approval:one")
        #expect(taps.consume() == "approval:one")
        #expect(taps.consume() == nil)
    }
}
#endif
