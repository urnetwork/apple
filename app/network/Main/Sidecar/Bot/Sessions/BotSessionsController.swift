//
//  BotSessionsController.swift
//  URnetwork
//
//  The sessions (DESIGN-UI T9) and going on with one here (T10), over the sdk's
//  SidecarSessionsViewController, which decides all of it. One that another
//  harness has open is BotRemoteSessionView's.
//

import Foundation
import URnetworkSdk

struct BotSessionsScreen: SidecarScreenValue {
    /// Its label and its files' paths are a person's or a model's words.
    struct Session: SidecarRow {
        struct File: Equatable {
            let path: String
            let agentId: String
        }

        let id: String
        let version: Int64
        let label: String
        /// nil for one that is only starting
        let lastAt: Date?
        /// an SdkSidecarSessionPeriod*
        let periodId: String
        let deviceName: String
        let isHere: Bool
        let isInUseHere: Bool
        /// T1 shows it
        let isCurrent: Bool
        let contextPercent: Int64
        let isContextNearFull: Bool
        /// another device has it in use, under this name where it is known
        let isHeld: Bool
        let holderName: String
        /// the harness that has it open, and its agent there where that is
        /// known; "" for none
        var harnessId = ""
        var harnessAgentId = ""
        /// the app closed while its agent here was at work
        var isCutOff = false
        /// a removed device wrote its last part, and none checked it
        var isNotChecked = false
        /// an SdkSidecarSessionAction*
        let actionId: String
        let files: [File]
    }

    struct Device {
        let id: String
        let name: String
        let isHere: Bool
        let count: Int
    }

    /// Going on here with a session that no one runs now.
    struct Switching {
        let key: String
        let label: String
        /// an SdkSidecarSessionSwitch*
        let stateId: String
        let errorId: String
        /// what the person agrees to, by its number
        let plan: Int64
        let canSwitch: Bool
        let deviceName: String
        let isHere: Bool
        let model: String
        let oldModel: String
        let isOldModelHere: Bool
        let isTainted: Bool
        let isPrivate: Bool
        let isLimitedUse: Bool
        let isCut: Bool

        /// where it was refused because nobody checked it: the device that
        /// wrote that part, the last time that was checked (nil for none), and
        /// whether the plan starts there
        var notCheckedDeviceName = ""
        var lastCheckedAt: Date?
        var isFromLastChecked = false

        /// one was read, though another may be on its way
        var hasPlan: Bool { 0 < plan }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var rows = SidecarRows<Session>()
    /// how many sessions each heading stands over in the whole list, by its
    /// period; empty for a short one
    var counts: [String: Int] = [:]
    var sessionCount = 0
    var devices: [Device] = []
    /// the one whose sessions show, "" for all
    var deviceId = ""
    var canFilter = false
    /// why no session of another device can be joined from here, "" for none
    var joinDeniedById = ""
    var query = ""
    /// an SdkSidecarSessionSearch*
    var searchId = ""
    var canRetrySearch = false
    var switching: Switching?
    /// a run opened by its id that another harness has open
    var joined: BotRemoteSession?
    /// the agent that T1 is to show now, "" for none
    var openAgentId = ""
}

final class BotSessionsController: SidecarScreenController {
    private let sessions: SdkSidecarSessionsViewController

    init?(_ source: SidecarSource) {
        guard let sessions = source.sidecar.openSessionsViewController(source.api) else { return nil }
        self.sessions = sessions
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = sessions.add(BotSessionsChanges(changed))
        return { sub?.close() }
    }

    func start() { sessions.start() }
    func stop() { sessions.stop() }
    func close() { sessions.close() }

    func read(after held: BotSessionsScreen?) -> BotSessionsScreen? {
        sidecarRead(after: held, from: BotSessionsScreen(), since: sessions.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.counts = Dictionary(
                sidecarValues(snapshot.groups?.len(), { snapshot.groups?.get($0) }) { ($0.period, $0.count) },
                uniquingKeysWith: { $1 }
            )
            next.sessionCount = snapshot.sessionCount
            next.devices = sidecarValues(snapshot.devices?.len(), { snapshot.devices?.get($0) }) {
                .init(id: $0.deviceId, name: $0.name, isHere: $0.here, count: $0.count)
            }
            next.deviceId = snapshot.deviceId
            next.canFilter = snapshot.canFilter
            next.joinDeniedById = snapshot.joinDeniedBy
            next.query = snapshot.query
            next.searchId = snapshot.search
            next.canRetrySearch = snapshot.canRetrySearch
            next.switching = snapshot.switching.map(BotSessionsScreen.Switching.init)
            next.joined = snapshot.join.map {
                BotRemoteSession(
                    harnessId: $0.harnessId, runId: $0.key, holderName: $0.deviceName, label: $0.label
                )
            }
            next.openAgentId = snapshot.openAgentId
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(BotSessionsScreen.Session.init)
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func retry() { sessions.retry() }
    func loadOlder() { sessions.loadOlder() }
    func loadNewer() { sessions.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { sessions.setAtNewest(isAtNewest) }

    /// When today, yesterday and the past week began by the person's calendar,
    /// for the headings.
    func setDays(now: Date, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        func start(daysAgo: Int) -> Int64 {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            return Int64(calendar.startOfDay(for: day).timeIntervalSince1970 * 1000)
        }
        // today and the six days before it
        sessions.setDays(start(daysAgo: 0), yesterdayStartMillis: start(daysAgo: 1), weekStartMillis: start(daysAgo: 6))
    }

    func setCurrentAgent(_ agentId: String) { sessions.setCurrentAgent(agentId) }
    func setDevice(_ deviceId: String) { sessions.setDevice(deviceId) }
    func setQuery(_ query: String) { sessions.setQuery(query) }
    func search() { sessions.search() }
    func choose(_ session: BotSessionsScreen.Session) { sessions.choose(session.id, version: session.version) }
    /// A run opened from elsewhere, by its id and its agent's name.
    func openRun(_ runId: String, label: String) { sessions.openRun(runId, label: label) }
    func openTaken() { sessions.openTaken() }

    func chooseModel(_ model: String) { sessions.chooseModel(model) }
    func confirmSwitch(_ plan: Int64) { sessions.confirmSwitch(plan) }
    func planFromLastChecked() { sessions.planFromLastChecked() }
    func dismissSwitch() { sessions.dismissSwitch() }

    /// Its page has a link of its own.
    func leaveJoined() { sessions.leaveJoined() }
}

/// The controller's listener, on an sdk thread.
private final class BotSessionsChanges: NSObject, SdkSidecarSessionsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func sessionsChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension BotSessionsScreen.Session {
    init(_ row: SdkSidecarSessionRow) {
        id = row.key
        version = row.version
        label = row.label
        lastAt = sidecarDate(millis: row.lastMillis)
        periodId = row.period
        deviceName = row.deviceName
        isHere = row.here
        isInUseHere = row.inUseHere
        isCurrent = row.current
        contextPercent = row.contextPercent
        isContextNearFull = row.contextNearFull
        isHeld = !row.holderDeviceId.isEmpty
        holderName = row.holderName
        harnessId = row.harnessId
        harnessAgentId = row.harnessAgentId
        isCutOff = row.cutOff
        isNotChecked = row.notChecked
        actionId = row.action
        files = sidecarValues(row.files?.len(), { row.files?.get($0) }) { File(path: $0.path, agentId: $0.agentId) }
    }
}

private extension BotSessionsScreen.Switching {
    init(_ switching: SdkSidecarSessionSwitch) {
        key = switching.key
        label = switching.label
        stateId = switching.state
        errorId = switching.errorId
        plan = switching.plan
        canSwitch = switching.canSwitch
        deviceName = switching.deviceName
        isHere = switching.here
        model = switching.modelName
        oldModel = switching.oldModelName
        isOldModelHere = switching.oldModelHere
        isTainted = switching.tainted
        isPrivate = switching.private
        isLimitedUse = switching.limitedUse
        isCut = switching.cut
        notCheckedDeviceName = switching.notCheckedDeviceName
        lastCheckedAt = switching.lastChecked.flatMap { sidecarDate(millis: $0.timeMillis) }
        isFromLastChecked = switching.fromLastChecked
    }
}
