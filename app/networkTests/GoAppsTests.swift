//
//  GoAppsTests.swift
//  networkTests
//
//  What the pages of Go apps say, and what a yes on them is about (DESIGN-UI
//  T13, T44, T73 to T77).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct GoAppsTests {
    private func question(
        areaId: String = SdkSidecarGoAppAreaEvs, thing: String = "/photos", accessIds: [String] = [],
        canAnswer: Bool = true, approvalId: String = "", deviceName: String = ""
    ) -> GoAppScreen.Question {
        .init(
            id: "q", digest: "d1", isPublish: false, deviceName: deviceName, area: .init(id: areaId), thing: thing,
            accessIds: accessIds, canAnswer: canAnswer, approvalId: approvalId
        )
    }

    private func publish(
        audienceId: String = "network", durationMillis: Int64 = 3_600_000, canAnswer: Bool = true,
        approvalId: String = "", isForStrangers: Bool = false
    ) -> GoAppScreen.Question {
        .init(
            id: "p", digest: "d1", isPublish: true, canAnswer: canAnswer, approvalId: approvalId,
            host: "notes.example.ur.network", audienceIds: ["network"], audienceId: audienceId,
            durationsMillis: [3_600_000], durationMillis: durationMillis, isForStrangers: isForStrangers
        )
    }

    private func screen(_ change: (inout GoAppScreen) -> Void = { _ in }) -> GoAppScreen {
        var screen = GoAppScreen()
        screen.name = "notes"
        change(&screen)
        return screen
    }

    private func fault(path: String = "main.go", line: Int = 14) -> GoAppScreen.Fault {
        .init(id: "f", version: 1, path: path, address: path, line: line, message: "undefined: x", missingImport: "")
    }

    // MARK: a yes is of what was shown whole

    @Test func eachYesWaitsForTheEndOfWhatItIsAbout() {
        let places = GoAppScreen.Places(
            digest: "d", places: [.init(id: "nas", name: "nas", isPicked: true)], canRunOn: true
        )
        let run = GoAppReviewSheet(screen: screen(), review: .init(digest: "d"), controller: nil, onClose: {})
        let publishes = GoAppPublishSheet(screen: screen(), question: publish(), controller: nil, onClose: {})
        let runsOn = GoAppPlacesSheet(screen: screen(), places: places, controller: nil, onMoveStorage: {})
        for agree in [run.agree, publishes.agree, runsOn.agree] {
            #expect(agree.needsAll)
            #expect(agree.isEnabled)
        }
    }

    @Test func anotherChoiceIsAnotherRequest() {
        let asked = GoAppPublishSheet.asked(publish())
        #expect(asked == GoAppPublishSheet.asked(publish()))
        #expect(asked != GoAppPublishSheet.asked(publish(audienceId: "anyone")))
        #expect(asked != GoAppPublishSheet.asked(publish(durationMillis: 60_000)))
        #expect(asked != GoAppPublishSheet.asked(publish(isForStrangers: true)))

        var places = GoAppScreen.Places(digest: "d", places: [.init(id: "nas", name: "nas", isPicked: true)])
        let nas = GoAppPlacesSheet.asked(places)
        places.places = [.init(id: "laptop", name: "laptop", isPicked: true)]
        #expect(nas != GoAppPlacesSheet.asked(places))
        // the yes covers what a file that never ran asks for
        let laptop = GoAppPlacesSheet.asked(places)
        places.review = GoAppScreen.Review(digest: "r")
        #expect(laptop != GoAppPlacesSheet.asked(places))
    }

    @Test func whereItDoesNotRunHereItIsRunElsewhereAndNotKeptRunning() {
        #expect(GoAppWords.runOn(runsHere: true) == sidecarText("go_app_run_on"))
        #expect(GoAppWords.runOn(runsHere: false) == sidecarText("go_app_run_on_other"))
    }

    @Test func aLogOfADeviceThatIsOffSaysOfWhenItIs() throws {
        #expect(GoAppWords.log(asOf: nil, deviceName: "nas") == nil)
        let words = try #require(GoAppWords.log(asOf: Date(timeIntervalSinceNow: -3600), deviceName: "nas"))
        #expect(words.contains("nas"))
        #expect(GoAppWords.noLog(KitShown(body: .unavailable), deviceName: "nas")
            == sidecarText("go_app_log_elsewhere", sidecarName("nas")))
    }

    @Test func nothingRunsElsewhereBeforeADeviceIsPicked() {
        let places = GoAppScreen.Places(digest: "d", places: [.init(id: "nas", name: "nas")], canRunOn: true)
        let sheet = GoAppPlacesSheet(screen: screen(), places: places, controller: nil, onMoveStorage: {})
        #expect(!sheet.agree.isEnabled)
        #expect(sheet.agree.label == sidecarText("go_app_run_on_other"))
    }

    // MARK: what it asks

    @Test func theAnswersThatAllowLeaveOutTheNo() {
        let card = GoAppQuestionCard(
            screen: screen(),
            question: question(accessIds: [
                SdkSidecarGoAppAccessReadWrite, SdkSidecarGoAppAccessRead, SdkSidecarGoAppAccessDeny,
            ]),
            controller: nil, links: GoAppLinks(), onPublish: {}
        )
        #expect(card.allows == [SdkSidecarGoAppAccessReadWrite, SdkSidecarGoAppAccessRead])
    }

    @Test func whatThisAppDoesNotKnowKeepsItsOwnName() {
        // it is never taken for a no
        #expect(GoAppWords.access("write_once") == "write_once")
        #expect(GoAppWords.audience("friends_of_friends") == "friends_of_friends")
        #expect(GoAppWords.area(.init(id: "printer", name: "printers"))
            == sidecarText("go_app_area_other", sidecarName("printers")))
        #expect(GoAppWords.area(.init(id: "printer")) == sidecarText("go_app_area_other", sidecarName("printer")))
    }

    /// To connect and to be connected to are two questions.
    @Test func whatAGoAppConnectsToIsAskedInWordsOfItsOwn() {
        func asks(_ id: String) -> String { GoAppWords.asks("notes", question(areaId: id, thing: "tcp/5000/web")) }
        let (app, thing) = (sidecarName("notes"), sidecarName("tcp/5000/web"))
        for id in [SdkSidecarGoAppAreaInternet, SdkSidecarGoAppAreaDial] {
            #expect(asks(id) == sidecarText("go_app_ask_connect", app, thing))
        }
        #expect(asks(SdkSidecarGoAppAreaListen) == sidecarText("go_app_ask_listen", app, thing))
    }

    /// What an area allows is a sentence, and one fact of several in a line.
    @Test func aPermissionsLineHasNoFullStopInItsMiddle() {
        let area = GoAppScreen.Area(id: SdkSidecarGoAppAreaDial)
        let permission = GoAppScreen.Permission(
            id: "p", area: area, thing: "192.0.2.20", accessId: SdkSidecarGoAppAccessAllow, deviceName: "nas"
        )
        #expect(GoAppWords.allows(permission) == KitRules.facts([GoAppWords.asFact(GoAppWords.area(area)), "nas"]))
        #expect(GoAppWords.asFact("Publishes web addresses.") == "Publishes web addresses")
        #expect(GoAppWords.asFact("ウェブアドレスを公開します。") == "ウェブアドレスを公開します")
        #expect(GoAppWords.asFact("वेब पते प्रकाशित करता है।") == "वेब पते प्रकाशित करता है")
        #expect(GoAppWords.asFact("Notes") == "Notes")
        // alone it stays a sentence
        #expect(GoAppWords.title(.init(id: "q", area: area, thing: "", accessId: "")) == GoAppWords.area(area))
    }

    @Test func aQuestionNamesTheGoAppAndTheThing() {
        let (app, thing) = (sidecarName("notes"), sidecarName("/photos"))
        #expect(GoAppWords.asks("notes", question(accessIds: [SdkSidecarGoAppAccessRead]))
            == sidecarText("go_app_ask_folder_read", app, thing))
        #expect(GoAppWords.asks(
            "notes", question(accessIds: [SdkSidecarGoAppAccessReadWrite, SdkSidecarGoAppAccessRead])
        ) == sidecarText("go_app_ask_folder_write", app, thing))
        #expect(GoAppWords.asks("notes", publish())
            == sidecarText("go_app_publish_title", sidecarAddress("notes.example.ur.network")))
    }

    @Test func aQuestionSaysWhyItCannotBeAnswered() throws {
        let away = try #require(GoAppWords.about(question(canAnswer: false, deviceName: "nas")))
        #expect(away.components(separatedBy: "\n") == [
            sidecarText("go_app_asks_on", sidecarName("nas")), sidecarText("go_app_asks_offline", sidecarName("nas")),
        ])
        // one that is with the approvals isn't waiting for its device
        #expect(GoAppWords.about(publish(canAnswer: false, approvalId: "a")) == sidecarText("go_app_publish_left"))
        #expect(GoAppWords.about(question()) == nil)
        // the question doesn't say what this thing is
        #expect(GoAppWords.about(question(areaId: SdkSidecarGoAppAreaDial))
            == GoAppWords.area(.init(id: SdkSidecarGoAppAreaDial)))
    }

    // MARK: one sheet at a time

    @Test func whatTheControllerHoldsOpenComesFirst() {
        typealias Sheets = GoAppSheets
        var screen = screen { $0.questions = [publish()] }
        #expect(Sheets.sheet(of: screen, publishingId: "", isBudgeting: false) == nil)
        #expect(Sheets.sheet(of: screen, publishingId: "p", isBudgeting: true) == .publish("p"))
        screen.places = GoAppScreen.Places()
        #expect(Sheets.sheet(of: screen, publishingId: "p", isBudgeting: false) == .places)
        screen.review = .init(digest: "d")
        #expect(Sheets.sheet(of: screen, publishingId: "p", isBudgeting: false) == .review("d"))
    }

    @Test func aPublishThatIsLeftToApproveHasNoSheet() {
        let answered = screen { $0.questions = [publish(approvalId: "a")] }
        #expect(GoAppSheets.sheet(of: answered, publishingId: "p", isBudgeting: false) == nil)
        #expect(GoAppSheets.sheet(of: screen(), publishingId: "p", isBudgeting: false) == nil)
    }

    // MARK: how it goes

    @Test func aRunThatWaitsForItsDeviceIsNotWaitingForThePerson() {
        let run = GoAppScreen.Run(id: "nas", deviceName: "nas", stateId: SdkSidecarGoAppStateWaiting)
        #expect(GoAppWords.state(run) == sidecarText("go_app_state_starting"))
        #expect(GoAppWords.state(SdkSidecarGoAppStateWaiting) == sidecarText("go_app_state_waiting"))
    }

    /// The name of the device in the person's hands can be empty.
    @Test func aSlowRunNamesTheDeviceItIsSlowOn() {
        let there = GoAppScreen.Run(id: "mac", deviceName: "mac", stateId: SdkSidecarGoAppStateRunning, isSlow: true)
        #expect(GoAppWords.slow(there) == sidecarText("go_app_slow", sidecarName("mac")))
        let here = GoAppScreen.Run(
            id: "", deviceName: "", isHere: true, stateId: SdkSidecarGoAppStateRunning, isSlow: true
        )
        #expect(GoAppWords.slow(here) == sidecarText("go_app_slow_here"))
    }

    /// The compiler gets ready by itself, and Build and Run stay.
    @Test func whatGetsReadyIsNoBuild() {
        #expect(GoAppScreen.Build(phaseId: SdkSidecarGoAppPhaseCompile).isOut)
        #expect(!GoAppScreen.Build(phaseId: SdkSidecarGoAppPhaseCompile, isPreparing: true).isOut)
    }

    @Test func theStateOfADeviceThatIsOffIsAnOldOne() {
        #expect(GoAppWords.dot(SdkSidecarGoAppStateRunning, isAway: true) == .offline)
        #expect(GoAppWords.dot(SdkSidecarGoAppStateRunning, isAway: false) == .good)
    }

    @Test func aRowNamesThisDeviceFirstAndCountsTheOtherAddresses() throws {
        let row = GoAppsScreen.Row(
            id: "k", version: 1, name: "notes", stateId: SdkSidecarGoAppStateRunning, isOnThisDevice: true,
            deviceNames: ["nas"], host: "notes.example.ur.network", moreHostCount: 2
        )
        let words = try #require(GoAppWords.row(row))
        #expect(words.contains(GoAppWords.names([sidecarText("bot_run_this_device"), sidecarName("nas")])))
        #expect(words.contains("+2"))
    }

    // MARK: its build

    @Test func anErrorIsNamedByItsFileAndLine() {
        #expect(GoAppWords.place(fault()) == sidecarAddress("main.go:14"))
        #expect(GoAppWords.place(fault(line: 0)) == sidecarAddress("main.go"))
        #expect(GoAppWords.place(fault(path: "", line: 0)) == nil)
    }

    @Test func addingModulesNamesEachPackage() {
        var build = GoAppScreen.Build()
        build.missingImports = ["example.com/a"]
        #expect(GoAppWords.addModules(screen { $0.build = build }) {}.message
            == sidecarText("go_app_add_module_body", sidecarAddress("example.com/a")))
        build.missingImports = ["example.com/a", "example.com/b"]
        let both = GoAppWords.addModules(screen { $0.build = build }) {}.message
        #expect(both.contains("example.com/a"))
        #expect(both.contains("example.com/b"))
    }

    @Test func theSourceRowSaysWhyTheLastBuildEnded() {
        #expect(GoAppWords.source(screen()) == nil)
        #expect(GoAppWords.source(screen { $0.faults.count = 3 }) == GoAppWords.errors(3))
        #expect(GoAppWords.source(screen { $0.build.errorText = "no room" }) == sidecarText("go_app_build_failed"))
        // while the next one runs, nothing is known to be wrong
        #expect(GoAppWords.source(screen {
            $0.faults.count = 3
            $0.build.phaseId = SdkSidecarGoAppPhaseCompile
        }) == nil)
    }

    @Test func aDeviceThatCannotBuildSaysWhy() {
        func words(_ id: String) -> String? {
            GoAppWords.cannotBuild(screen { $0.build.cannotBuildId = id })
        }
        #expect(words("") == nil)
        #expect(words(SdkSidecarGoAppCannotBuildEngine) == sidecarText("go_app_cannot_build_engine"))
        #expect(words(SdkSidecarGoAppCannotBuildTools) == sidecarText("go_app_cannot_build_tools"))
        // a reason of a later sdk still leaves no button without one
        #expect(words("later") == sidecarText("go_app_cannot_build_tools"))
    }

    /// An iPhone app that is built without Go apps has this from the sdk: no
    /// heading, nothing to make, and a Go file like any other.
    @Test func hiddenGoAppsLeaveNothingBehind() {
        var screen = GoAppsScreen()
        screen.shown = KitShown(body: .unavailable)
        #expect(!screen.isShown)
        #expect(!screen.canMake)
        #expect(!FileEditorScreen().canBuildGoApp)
    }

    // MARK: what it may do

    @Test func withdrawingSaysThatTheGoAppStops() {
        let permission = GoAppScreen.Permission(
            id: "w", area: .init(id: SdkSidecarGoAppAreaEvs), thing: "/photos", accessId: SdkSidecarGoAppAccessRead
        )
        let stops = GoAppWords.withdraw(permission, from: screen { $0.doesWithdrawStop = true }) {}
        let goesOn = GoAppWords.withdraw(permission, from: screen()) {}
        #expect(stops.message.contains(sidecarText("go_app_withdraw_stops", sidecarName("notes"))))
        #expect(goesOn.message.contains(sidecarText("go_app_withdraw_body", sidecarName("notes"))))
        #expect(stops.message.contains("/photos"))
        #expect(stops.action.isDanger)
    }

    @Test func theCoresOwnWordsStandBesideOneSentenceAlone() {
        func words(_ errorId: String) -> String? {
            GoAppWords.problem(.init(doId: SdkSidecarGoAppDoRun, errorId: errorId, text: "raw reason"))
        }
        #expect(words(SdkSidecarGoAppErrorFailed) == "\(sidecarText("go_app_error_failed"))\nraw reason")
        #expect(words(SdkSidecarGoAppErrorNameTaken) == sidecarText("go_app_error_name"))
        // the field says it
        #expect(words(SdkSidecarGoAppErrorAmount) == nil)
    }

    // MARK: its log

    @Test func aGoAppsPageShowsTheLastLinesAlone() {
        var log = GoAppLogScreen()
        log.tailCount = 2
        _ = log.lines.apply(
            reset: true, edits: [.init(start: 0, removed: 0, added: 3)], count: 3, edges: .init()
        ) { .init(id: "\($0)", version: 1, isOurs: false, text: "line \($0)") }
        #expect(log.tail.map(\.text) == ["line 1", "line 2"])
    }

    // MARK: a new one

    @Test func whatWentWrongWithOneNameIsNotSaidOfTheNext() {
        let make = GoAppsScreen.Make(
            name: "notes", isMaking: false, errorId: SdkSidecarGoAppErrorExists, errorText: "", key: ""
        )
        #expect(GoAppNewSheet.failed(make, typed: " notes ") == make)
        #expect(GoAppNewSheet.failed(make, typed: "notes2") == nil)
        #expect(GoAppWords.badName(make) == sidecarText("go_app_new_exists"))
        #expect(GoAppWords.notMade(make) == nil)
    }
}
