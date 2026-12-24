//
//  BotSessionsController.swift
//  URnetwork
//
//  The sessions (DESIGN-UI T9), going on with one here (T10) and watching one
//  that another device runs, over the sdk's SidecarSessionsViewController,
//  which decides all of it.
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
    }

    struct Joined {
        let key: String
        let label: String
        let deviceName: String
        /// an SdkSidecarSessionJoin*
        let stateId: String
        /// why nothing of it could be opened, "" for one that ended
        let errorId: String
        let isSending: Bool
        /// how many of the person's prompts arrived
        let sentCount: Int64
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
    var joined: Joined?
    /// of the joined session, as T1's transcript
    var joinedRows = SidecarRows<BotThreadRow>()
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
            next.joined = snapshot.join.map(BotSessionsScreen.Joined.init)
            next.openAgentId = snapshot.openAgentId
            // both lists have their changes since the same version
            let isRead = next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(BotSessionsScreen.Session.init)
            }
            guard snapshot.join != nil else {
                next.joinedRows = SidecarRows()
                return isRead
            }
            return next.joinedRows.apply(snapshot.joinList, texts: snapshot.joinTexts) { index in
                snapshot.joinRows?.get(index).map(BotThreadRow.init)
            } && isRead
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
    func dismissSwitch() { sessions.dismissSwitch() }

    func sendToJoined(_ text: String) { sessions.send(toJoined: text) }
    func leaveJoined() { sessions.leaveJoined() }
    func loadOlderJoined() { sessions.loadOlderJoined() }
    func loadNewerJoined() { sessions.loadNewerJoined() }
    func setAtNewestJoined(_ isAtNewest: Bool) { sessions.setAtNewestJoined(isAtNewest) }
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
    }
}

private extension BotSessionsScreen.Joined {
    init(_ join: SdkSidecarSessionJoin) {
        key = join.key
        label = join.label
        deviceName = join.deviceName
        stateId = join.state
        errorId = join.errorId
        isSending = join.sending
        sentCount = join.sentCount
    }
}

private extension BotThreadRow {
    /// A joined session tells its messages alone: the person's, or the agent's
    /// answers.
    init(_ row: SdkSidecarSessionJoinRow) {
        id = row.key
        version = row.version
        kindId = row.person ? SdkSidecarThreadUser : SdkSidecarThreadAnswer
        continues = false
        isWriting = false
        isPerson = row.person
        isUntrusted = false
        goneId = ""
        part = nil
    }
}
