//
//  GoAppController.swift
//  URnetwork
//
//  One Go app (DESIGN-UI T73 to T77), over the sdk's
//  SidecarGoAppViewController, which decides what may be pressed. Every yes
//  names what was shown by its digest, and the core refuses one that moved on.
//

import Foundation
import URnetworkSdk

struct GoAppScreen: SidecarScreenValue {
    /// Where it runs, or last ran.
    struct Run: Identifiable {
        /// the device's, "" for one without
        let id: String
        let deviceName: String
        var isEnclave = false
        var isHere = false
        /// an SdkSidecarGoAppState*
        let stateId: String
        var since: Date?
        /// the device is off, and said so then
        var seenAt: Date?
        /// of one that failed, someone else's words
        var errorText = ""
        /// it asks whether it is still needed
        var isIdle = false
        var canStop = false
        /// that device interprets it, and compiles nothing
        var isSlow = false
    }

    struct Address: Identifiable {
        let host: String
        let url: String
        /// an SdkSidecarBridgeAudience*
        let audienceId: String
        /// someone outside the network may open it
        let isForStrangers: Bool
        let expiresAt: Date?

        var id: String { host }
    }

    /// A part of URnetwork that it can use.
    struct Area: Hashable {
        /// an SdkSidecarGoAppArea*
        let id: String
        /// what a newer app calls one that this app doesn't know
        var name = ""
    }

    struct Permission: Identifiable {
        let id: String
        let area: Area
        /// the folder, the host or the address, "" for all of the area
        let thing: String
        /// an SdkSidecarGoAppAccess*
        let accessId: String
        /// the one device it is for, "" for all of the person's
        var deviceName = ""
        var expiresAt: Date?
        /// before a run: the person ticked it, and it stays
        var isKept = false
    }

    struct Act: Identifiable {
        let id: String
        let at: Date?
        let call: String
        let thing: String
        /// an SdkSidecarGoAppAct*
        let outcomeId: String
    }

    struct Source: Identifiable {
        let path: String
        /// what the editor opens, "" for a file it can't
        let address: String
        let byteCount: Int64

        var id: String { path }
    }

    /// The build that is out, or how the last one ended (T73).
    struct Build {
        /// an SdkSidecarGoAppPhase*, "" for none
        var phaseId = ""
        /// it gets ready, and nobody builds
        var isPreparing = false
        var doneCount: Int64 = 0
        /// 0 where it isn't known
        var totalCount: Int64 = 0
        /// how much the first build downloads before it starts, 0 for nothing
        var toolsByteCount: Int64 = 0
        /// why nothing can be built on this device, an SdkSidecarGoAppCannotBuild*,
        /// "" while it can or that isn't known
        var cannotBuildId = ""
        /// packages that no module has: one yes adds a module for each
        var missingImports: [String] = []
        var missingModules: [String] = []
        var errorText = ""

        /// The compiler that gets ready by itself is no build.
        var isOut: Bool { !phaseId.isEmpty && !isPreparing }
        /// it ended without a file, for another reason than the source's errors
        var hasFailed: Bool { !missingModules.isEmpty || !errorText.isEmpty }
    }

    /// The file that was built last. It stays when a later build fails.
    struct File {
        let byteCount: Int64
        let goVersion: String
        let builtAt: Date?
        /// the source changed since
        let isSourceMoved: Bool
        let hasHole: Bool
        /// this app has a newer Go
        let isOlderGo: Bool
    }

    /// One error of the source.
    struct Fault: SidecarRow {
        let id: String
        let version: Int64
        /// "" where no file is at fault
        let path: String
        /// what the editor opens, "" for a file that isn't the person's
        let address: String
        /// from 1, 0 where it isn't known
        let line: Int
        let message: String
        /// the package whose module is to be added, "" for another error
        let missingImport: String
    }

    struct FaultFile: Identifiable {
        let path: String
        let count: Int

        var id: String { path }
    }

    struct Faults {
        var count = 0
        /// by file, for more than twelve
        var files: [FaultFile] = []
        var canSearch = false
        var search = ""
        /// the file whose errors alone are shown, nil for all
        var path: String?
        var foundCount = 0
        var rows = SidecarRows<Fault>()
    }

    /// What it waits for (T74, T75). The answer names the digest.
    struct Question: Identifiable {
        let id: String
        let digest: String
        let isPublish: Bool
        /// where it runs that asks, "" for this device
        var deviceName = ""
        var area = Area(id: "")
        var thing = ""
        /// SdkSidecarGoAppAccess*, the one that refuses last
        var accessIds: [String] = []
        var canAnswer = false
        /// the approval that is left to decide, "" for none
        var approvalId = ""

        // of a publish
        var host = ""
        var audienceIds: [String] = []
        var audienceId = ""
        var durationsMillis: [Int64] = []
        var durationMillis: Int64 = 0
        var isForStrangers = false
        /// it stops when this app closes
        var endsWithApp = false
        var canRunOn = false
    }

    /// A file of the source that isn't as it was in the file before.
    struct Change: Identifiable {
        let path: String
        /// an SdkSidecarGoAppChange*
        let kindId: String
        let addedCount: Int
        let removedCount: Int
        /// nil until it is opened
        let lines: [BotDiffLine]?

        var id: String { path }
    }

    /// What the person reads before a file runs for the first time (T74).
    struct Review {
        let digest: String
        var areas: [Area] = []
        /// it can spend from the balance, and has no budget for that
        var needsBudget = false
        var agentName = ""
        var changes: [Change] = []
        /// what the file before was allowed
        var permissions: [Permission] = []
    }

    struct Place: Identifiable {
        let id: String
        let name: String
        var isEnclave = false
        var isOnline = true
        /// the same file runs there already
        var isRunning = false
        var canPick = true
        var isPicked = false
    }

    /// Where else it can run (T77).
    struct Places {
        var shown = KitShown.loading
        var digest = ""
        var places: [Place] = []
        /// what the picked device may publish then too
        var hosts: [String] = []
        /// what the file asks for, nil for one that has run before
        var review: Review?
        var canRunOn = false
        /// it runs here, and goes on here too
        var runsHere = false
        /// its data stays on this device
        var isDataHere = false
        var canMoveData = false

        var picked: Place? { places.first { $0.isPicked } }
    }

    /// Why the last thing that was asked for wasn't done.
    struct Problem: Equatable {
        /// an SdkSidecarGoAppDo*
        let doId: String
        let errorId: String
        /// the core's words, for the person here
        let text: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var name = ""
    var folder = ""
    /// who built the file, "" for the person
    var agentName = ""
    /// an SdkSidecarGoAppState*
    var stateId = ""
    var runs: [Run] = []
    var addresses: [Address] = []
    /// where it goes on when this app closes, none where it doesn't
    var goesOnNames: [String] = []
    /// but its data stays on this device
    var isDataHere = false
    /// the device whose log shows, "" for this one
    var logDeviceId = ""
    var logDeviceName = ""
    /// the one button of its page and of its build's, an SdkSidecarGoAppDo*
    var primaryId = ""
    var buildPrimaryId = ""
    var canBuild = false
    var canCancelBuild = false
    var canRun = false
    var canStop = false
    var canRunOn = false
    /// it runs on this device, and not elsewhere alone
    var runsHere = false
    var build = Build()
    var file: File?
    var sources: [Source] = []
    var sourceCount = 0
    var hasNoSource = false
    var faults = Faults()
    var questions: [Question] = []
    var review: Review?
    var places: Places?
    var permissions: [Permission] = []
    var doesWithdrawStop = false
    var canSpend = false
    var dayBudgetNanoUsd: Int64 = 0
    var dayBudgetUsd = ""
    var spentTodayNanoUsd: Int64 = 0
    var acts: [Act] = []
    /// what is on its way, an SdkSidecarGoAppDo*, and what it is about
    var makingId = ""
    var makingKey = ""
    var isStopping = false
    /// the device that is told to run it too, "" for none
    var startingDeviceId = ""
    var problem: Problem?

    var isMaking: Bool { !makingId.isEmpty }
    var isStarting: Bool { !startingDeviceId.isEmpty }
}

final class GoAppController: SidecarScreenController {
    private let app: SdkSidecarGoAppViewController

    /// By its key, its folder, or a file in that.
    init?(_ source: SidecarSource, key: String) {
        guard let app = source.sidecar.openGoAppViewController(source.api, key: key) else { return nil }
        self.app = app
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = app.add(GoAppChanges(changed))
        return { sub?.close() }
    }

    func start() { app.start() }
    func stop() { app.stop() }
    func close() { app.close() }

    func read(after held: GoAppScreen?) -> GoAppScreen? {
        sidecarRead(after: held, from: GoAppScreen(), since: app.getSnapshotSince) { next, snapshot in
            let rows = next.faults.rows
            next = GoAppScreen(snapshot)
            next.faults.rows = rows
            return next.faults.rows.apply(snapshot.faults?.list) { index in
                snapshot.faults?.rows?.get(index).map(GoAppScreen.Fault.init)
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { app.refresh() }
    func build() { app.build() }
    func addModules() { app.addModules() }
    func cancelBuild() { app.cancelBuild() }
    /// One that ran here before starts at once, and for another the review
    /// opens first.
    func run() { app.run() }
    func keep(_ permission: GoAppScreen.Permission, _ isKept: Bool) { app.keepPermission(permission.id, kept: isKept) }
    func open(_ change: GoAppScreen.Change, _ isOpen: Bool) { app.openChange(change.path, open: isOpen) }
    func confirmRun(_ review: GoAppScreen.Review) { app.confirmRun(review.digest) }
    func cancelRun() { app.cancelRun() }
    func set(_ question: GoAppScreen.Question, audienceId: String, durationMillis: Int64) {
        app.setPublish(question.id, digest: question.digest, audienceId: audienceId, durationMillis: durationMillis)
    }
    func answer(_ question: GoAppScreen.Question, _ accessId: String) {
        app.answer(question.id, digest: question.digest, accessId: accessId)
    }
    /// For whom and how long the question shows.
    func publish(_ question: GoAppScreen.Question) {
        app.publish(
            question.id, digest: question.digest, audienceId: question.audienceId,
            durationMillis: question.durationMillis
        )
    }
    /// On one device, or on every one with "".
    func stop(deviceId: String) { app.stopGoApp(deviceId) }
    func keepRunning(deviceId: String) { app.keepRunning(deviceId) }
    func withdraw(_ permission: GoAppScreen.Permission) { app.withdraw(permission.id) }
    /// As the person typed it, "" for nothing.
    func setDayBudget(_ usd: String) { app.setDayBudget(usd) }
    func openPlaces(_ isOpen: Bool) { app.openPlaces(isOpen) }
    func pick(_ place: GoAppScreen.Place) { app.pickPlace(place.id) }
    func run(on place: GoAppScreen.Place, of places: GoAppScreen.Places) { app.run(on: place.id, digest: places.digest) }
    /// Of the file at `path` alone, or of all with nil.
    func findFaults(_ search: String, path: String?) {
        app.findFaults(search, path: path ?? "", filtered: path != nil)
    }
    func loadMoreFaults() { app.loadMoreFaults() }
}

/// The controller's listener, on an sdk thread.
private final class GoAppChanges: NSObject, SdkSidecarGoAppChangeListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func goAppChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension GoAppScreen {
    /// All but the errors' rows, which come as what changed.
    init(_ snapshot: SdkSidecarGoAppSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        name = snapshot.name
        folder = snapshot.folder
        agentName = snapshot.agentName
        stateId = snapshot.stateId
        runs = sidecarValues(snapshot.runs?.len(), { snapshot.runs?.get($0) }, Run.init)
        addresses = sidecarValues(snapshot.addresses?.len(), { snapshot.addresses?.get($0) }) {
            Address(
                host: $0.host, url: $0.url, audienceId: $0.audienceId, isForStrangers: $0.strangers,
                expiresAt: sidecarDate(millis: $0.expiresAtMillis)
            )
        }
        goesOnNames = snapshot.goesOnWithout ? snapshot.otherNames.map(sidecarStrings) ?? [] : []
        isDataHere = snapshot.dataHere
        logDeviceId = snapshot.logDeviceId
        logDeviceName = snapshot.logDeviceName
        primaryId = snapshot.primaryId
        buildPrimaryId = snapshot.buildPrimaryId
        canBuild = snapshot.canBuild
        canCancelBuild = snapshot.canCancelBuild
        canRun = snapshot.canRun
        canStop = snapshot.canStop
        canRunOn = snapshot.canRunOn
        runsHere = snapshot.runsHere
        build = snapshot.build.map(Build.init) ?? Build()
        file = snapshot.file.map {
            File(
                byteCount: $0.byteCount, goVersion: $0.goVersion, builtAt: sidecarDate(millis: $0.builtAtMillis),
                isSourceMoved: $0.sourceMoved, hasHole: $0.hasHole, isOlderGo: $0.isOlderGo
            )
        }
        sources = sidecarValues(snapshot.sources?.len(), { snapshot.sources?.get($0) }) {
            Source(path: $0.path, address: $0.address, byteCount: $0.byteCount)
        }
        sourceCount = snapshot.sourceCount
        hasNoSource = snapshot.noSource
        faults = snapshot.faults.map(Faults.init) ?? Faults()
        questions = sidecarValues(snapshot.questions?.len(), { snapshot.questions?.get($0) }, Question.init)
        review = snapshot.review.map(Review.init)
        places = snapshot.places.map(Places.init)
        permissions = sidecarValues(snapshot.permissions?.len(), { snapshot.permissions?.get($0) }, Permission.init)
        doesWithdrawStop = snapshot.withdrawStops
        canSpend = snapshot.spends
        dayBudgetNanoUsd = snapshot.dayBudgetNanoUsd
        dayBudgetUsd = snapshot.dayBudgetUsd
        spentTodayNanoUsd = snapshot.spentTodayNanoUsd
        acts = sidecarValues(snapshot.acts?.len(), { snapshot.acts?.get($0) }) {
            Act(id: $0.key, at: sidecarDate(millis: $0.atMillis), call: $0.call, thing: $0.thing, outcomeId: $0.outcomeId)
        }
        makingId = snapshot.makingId
        makingKey = snapshot.makingKey
        isStopping = snapshot.stopping
        startingDeviceId = snapshot.startingDeviceId
        problem = snapshot.failedId.isEmpty
            ? nil : Problem(doId: snapshot.failedId, errorId: snapshot.errorId, text: snapshot.errorText)
    }
}

private extension GoAppScreen.Run {
    init(_ run: SdkSidecarGoAppRun) {
        id = run.deviceId
        deviceName = run.deviceName
        isEnclave = run.placeId == SdkSidecarGoAppPlaceEnclave
        isHere = run.thisDevice
        stateId = run.stateId
        since = sidecarDate(millis: run.sinceMillis)
        seenAt = sidecarDate(millis: run.seenAtMillis)
        errorText = run.errorText
        isIdle = run.idle
        canStop = run.canStop
        isSlow = run.slow
    }
}

private extension GoAppScreen.Area {
    init(_ area: SdkSidecarGoAppArea?) {
        id = area?.id_ ?? ""
        name = area?.name ?? ""
    }
}

private extension GoAppScreen.Permission {
    init(_ permission: SdkSidecarGoAppPermission) {
        id = permission.key
        area = .init(permission.area)
        thing = permission.thing
        accessId = permission.accessId
        deviceName = permission.deviceName
        expiresAt = sidecarDate(millis: permission.expiresAtMillis)
        isKept = permission.kept
    }
}

private extension GoAppScreen.Build {
    init(_ build: SdkSidecarGoAppBuild) {
        phaseId = build.phaseId
        isPreparing = build.preparing
        doneCount = build.doneCount
        totalCount = build.totalCount
        toolsByteCount = build.toolsByteCount
        cannotBuildId = build.cannotBuildId
        missingImports = build.missingImports.map(sidecarStrings) ?? []
        missingModules = build.missingModules.map(sidecarStrings) ?? []
        errorText = build.errorText
    }
}

private extension GoAppScreen.Fault {
    init(_ fault: SdkSidecarGoAppFault) {
        id = fault.key
        version = fault.version
        path = fault.path
        address = fault.address
        line = Int(fault.line)
        message = fault.message
        missingImport = fault.missingImport
    }
}

private extension GoAppScreen.Faults {
    init(_ faults: SdkSidecarGoAppFaults) {
        count = faults.count
        files = sidecarValues(faults.groups?.len(), { faults.groups?.get($0) }) { .init(path: $0.path, count: $0.count) }
        canSearch = faults.canSearch
        search = faults.search
        path = faults.filtered ? faults.path : nil
        foundCount = faults.found
    }
}

private extension GoAppScreen.Question {
    init(_ question: SdkSidecarGoAppQuestion) {
        id = question.key
        digest = question.digest
        isPublish = question.kindId == SdkSidecarGoAppAskPublish
        deviceName = question.deviceName
        area = .init(question.area)
        thing = question.thing
        accessIds = question.accessIds.map(sidecarStrings) ?? []
        canAnswer = question.canAnswer
        approvalId = question.approvalId
        host = question.host
        audienceIds = question.audienceIds.map(sidecarStrings) ?? []
        audienceId = question.audienceId
        durationsMillis = question.durationsMillis.map { list in (0..<list.len()).map { list.get($0) } } ?? []
        durationMillis = question.durationMillis
        isForStrangers = question.strangers
        endsWithApp = question.endsWithApp
        canRunOn = question.canRunOn
    }
}

private extension GoAppScreen.Review {
    init(_ review: SdkSidecarGoAppReview) {
        digest = review.digest
        areas = sidecarValues(review.areas?.len(), { review.areas?.get($0) }) { .init($0) }
        needsBudget = review.needsBudget
        agentName = review.agentName
        changes = sidecarValues(review.changes?.len(), { review.changes?.get($0) }) {
            .init(
                path: $0.path, kindId: $0.kindId, addedCount: $0.addedCount, removedCount: $0.removedCount,
                lines: $0.lines.map(BotDiffLine.all)
            )
        }
        permissions = sidecarValues(
            review.permissions?.len(), { review.permissions?.get($0) }, GoAppScreen.Permission.init
        )
    }
}

private extension GoAppScreen.Places {
    init(_ places: SdkSidecarGoAppPlaces) {
        shown = KitShown(places.read)
        digest = places.digest
        self.places = sidecarValues(places.places?.len(), { places.places?.get($0) }) {
            .init(
                id: $0.deviceId, name: $0.deviceName, isEnclave: $0.placeId == SdkSidecarGoAppPlaceEnclave,
                isOnline: $0.online, isRunning: $0.running, canPick: $0.canPick, isPicked: $0.picked
            )
        }
        hosts = places.hosts.map(sidecarStrings) ?? []
        review = places.review.map(GoAppScreen.Review.init)
        canRunOn = places.canRunOn
        runsHere = places.runsHere
        isDataHere = places.dataHere
        canMoveData = places.canMoveData
    }
}
