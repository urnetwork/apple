//
//  SidecarSearchHost.swift
//  URnetwork
//
//  What the open sidecar's search has to know of this device, and the time
//  iOS gives it in the background (sidecar DESIGN §18.7).
//
//  - The conditions, at each change: whether the connection costs nothing
//    extra, whether the device charges, and whether it saves power. The core
//    reads none of them itself. Until it hears them it takes every connection
//    for a costly one, and never fetches what a search needs in full.
//  - A window, on an iPhone and iPad: iOS starts it while the device charges
//    and isn't used, for some minutes. The sdk's host opens a small sidecar
//    for it, which fetches what the search still lacks and closes again.
//
//  Whether the app is in front goes to the search through the sdk's host.
//

import Foundation
import URnetworkSdk
#if os(iOS)
import BackgroundTasks
#endif

/// The device as the search's rules read it.
struct SidecarSearchConditions: Equatable {
    /// false until the system has said it
    var isUnmetered = false
    var isCharging = false
    var isLowPower = false

    /// The core fetches nothing in a window without these.
    var allowsWindow: Bool { isUnmetered && isCharging && !isLowPower }
}

/// The search of one open sidecar, as this file speaks to it.
@MainActor
protocol SidecarSearchSurface: AnyObject {
    func setConditions(_ conditions: SidecarSearchConditions)
    /// Works for `budgetMillis` at most. `ended` runs once.
    func runWindow(budgetMillis: Int64, ended: @escaping @MainActor () -> Void)
}

/// An open sidecar, whose search comes a moment after it.
@MainActor
struct SidecarSearchSource {
    /// another for each sidecar
    let id: Int64
    /// nil until it has its search
    let surface: () -> SidecarSearchSurface?
    /// Tells each time a part of the sidecar is there, until the answer is
    /// called.
    let watch: (_ changed: @escaping @MainActor () -> Void) -> () -> Void
}

/// Keeps the open sidecar's search told of the device.
@MainActor
final class SidecarSearchReports {
    /// Each change of `surface` or `conditions`.
    var onChange: () -> Void = {}

    /// The open sidecar's search, nil while there is none.
    private(set) var surface: SidecarSearchSurface?
    private(set) var conditions = SidecarSearchConditions()

    private var source: SidecarSearchSource?
    private var unwatch: () -> Void = {}

    var isOpen: Bool { source != nil }

    func setSource(_ next: SidecarSearchSource?) {
        guard next?.id != source?.id else { return }
        unwatch()
        unwatch = {}
        source = next
        surface = nil
        if let next {
            // before the first look, so nothing between the two is missed
            unwatch = next.watch { [weak self] in
                guard let self, self.source?.id == next.id, self.look() else { return }
                self.onChange()
            }
            look()
        }
        onChange()
    }

    func setConditions(_ next: SidecarSearchConditions) {
        guard next != conditions else { return }
        conditions = next
        surface?.setConditions(next)
        onChange()
    }

    @discardableResult
    private func look() -> Bool {
        guard surface == nil, let found = source?.surface() else { return false }
        found.setConditions(conditions)
        surface = found
        return true
    }
}

/// One window at a time. It asks for a sidecar, works on its search once that
/// is there and the device allows it, and lets the sidecar go however it ends.
@MainActor
final class SidecarSearchWindow {
    struct Settings {
        /// how long it waits for the sidecar and the device's conditions
        var openSeconds: TimeInterval
        /// what the sdk is given
        var budgetSeconds: TimeInterval
        /// how long the sdk's answer may come after that
        var graceSeconds: TimeInterval
        /// from one window to the next
        var intervalSeconds: TimeInterval

        static func `default`() -> Settings {
            Settings(
                openSeconds: TimeInterval(SdkSidecarAppSearchOpenMillis) / 1000,
                budgetSeconds: TimeInterval(SdkSidecarAppSearchWindowMillis) / 1000,
                graceSeconds: TimeInterval(SdkSidecarAppSearchGraceMillis) / 1000,
                intervalSeconds: TimeInterval(SdkSidecarAppSearchIntervalMillis) / 1000
            )
        }

        var allMillis: Int64 { Int64((openSeconds + budgetSeconds + graceSeconds) * 1000) }
        var budgetMillis: Int64 { Int64(budgetSeconds * 1000) }
    }

    enum End: Equatable {
        /// the sdk said that it's done, or that it can't
        case answered
        /// nothing to work on came in time, or the device didn't allow it
        case notStarted
        /// its sidecar closed, as when the person opens the app
        case closed
        case timedOut
        /// iOS took the time back
        case stopped
        /// another one runs
        case busy
    }

    /// Runs a block after some seconds, unless the answer is called before.
    typealias Later = (_ seconds: TimeInterval, _ block: @escaping @MainActor () -> Void) -> () -> Void

    private let settings: Settings
    /// asks the sdk's host for a sidecar for so long, 0 to let it go
    private let ask: (_ millis: Int64) -> Void
    private let later: Later

    private var surface: SidecarSearchSurface?
    private var allows = false

    /// 0 while none runs
    private var runId = 0
    private var runCount = 0
    private var done: (End) -> Void = { _ in }
    private var cancelTimer: () -> Void = {}
    /// what it works on, nil before it starts
    private var working: SidecarSearchSurface?

    init(
        settings: Settings = .default(), ask: @escaping (_ millis: Int64) -> Void, later: @escaping Later = SidecarSearchWindow.later
    ) {
        self.settings = settings
        self.ask = ask
        self.later = later
    }

    func run(_ done: @escaping (End) -> Void) {
        guard runId == 0 else {
            done(.busy)
            return
        }
        runCount += 1
        runId = runCount
        self.done = done
        wait(settings.openSeconds, else: .notStarted)
        ask(settings.allMillis)
        start()
    }

    /// iOS takes the time back.
    func stop() {
        end(runId, .stopped)
    }

    func follow(_ surface: SidecarSearchSurface?, allows: Bool) {
        self.surface = surface
        self.allows = allows
        if let working, working !== surface {
            end(runId, .closed)
        } else {
            start()
        }
    }

    private func start() {
        guard runId != 0, working == nil, allows, let surface else { return }
        let id = runId
        working = surface
        wait(settings.budgetSeconds + settings.graceSeconds, else: .timedOut)
        surface.runWindow(budgetMillis: settings.budgetMillis) { [weak self] in
            self?.end(id, .answered)
        }
    }

    private func wait(_ seconds: TimeInterval, else how: End) {
        let id = runId
        cancelTimer()
        cancelTimer = later(seconds) { [weak self] in
            self?.end(id, how)
        }
    }

    private func end(_ id: Int, _ how: End) {
        guard id != 0, id == runId else { return }
        runId = 0
        working = nil
        cancelTimer()
        cancelTimer = {}
        let done = done
        self.done = { _ in }
        ask(0)
        done(how)
    }

    nonisolated static func later(_ seconds: TimeInterval, _ block: @escaping @MainActor () -> Void) -> () -> Void {
        let item = DispatchWorkItem {
            MainActor.assumeIsolated { block() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
        return { item.cancel() }
    }
}

/// Reads the device's power while a sidecar is open.
@MainActor
private final class SidecarSearchPower {
    private let charging = ProvideChargingMonitor()
    private var observer: NSObjectProtocol?

    func start(_ changed: @escaping @MainActor (_ isCharging: Bool, _ isLowPower: Bool) -> Void) {
        guard observer == nil else { return }
        let tell: @MainActor () -> Void = { [charging] in
            changed(charging.charging ?? false, ProcessInfo.processInfo.isLowPowerModeEnabled)
        }
        observer = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { tell() }
        }
        charging.start {
            MainActor.assumeIsolated { tell() }
        }
    }

    func stop() {
        guard let observer else { return }
        NotificationCenter.default.removeObserver(observer)
        self.observer = nil
        charging.stop()
    }
}

/// The app's one search host, over the sidecar that is open.
@MainActor
final class SidecarSearchHost {
    private let reports = SidecarSearchReports()
    private let power = SidecarSearchPower()
    private let window: SidecarSearchWindow

    /// `ask`: see SidecarSearchWindow.
    init(ask: @escaping (_ millis: Int64) -> Void) {
        window = SidecarSearchWindow(ask: ask)
        reports.onChange = { [weak self] in
            guard let self else { return }
            self.window.follow(self.reports.surface, allows: self.reports.conditions.allowsWindow)
        }
    }

    /// The device's own connection, not the VPN's.
    func setMetered(_ isMetered: Bool) {
        var next = reports.conditions
        next.isUnmetered = !isMetered
        reports.setConditions(next)
    }

    /// The sidecar that is open, the app's or a window's.
    func follow(_ source: SidecarSearchSource?) {
        reports.setSource(source)
        guard reports.isOpen else {
            power.stop()
            return
        }
        power.start { [weak self] isCharging, isLowPower in
            guard let self, self.reports.isOpen else { return }
            var next = self.reports.conditions
            next.isCharging = isCharging
            next.isLowPower = isLowPower
            self.reports.setConditions(next)
        }
    }

    func runWindow(_ done: @escaping (SidecarSearchWindow.End) -> Void) {
        window.run(done)
    }

    func stopWindow() {
        window.stop()
    }
}

// MARK: the sdk's

extension SidecarSearchSource {
    init(id: Int64, sidecar: SdkSidecar) {
        self.init(
            id: id,
            surface: { sidecar.getSearch().map { SidecarSearchSdkSurface($0) } },
            watch: { changed in
                let sub = sidecar.add(SidecarSearchParts(changed))
                return { sub?.close() }
            }
        )
    }
}

private final class SidecarSearchSdkSurface: SidecarSearchSurface {
    private let search: SdkSidecarSearch

    init(_ search: SdkSidecarSearch) {
        self.search = search
    }

    func setConditions(_ conditions: SidecarSearchConditions) {
        search.setConditions(conditions.isUnmetered, charging: conditions.isCharging, lowPower: conditions.isLowPower)
    }

    func runWindow(budgetMillis: Int64, ended: @escaping @MainActor () -> Void) {
        search.runBackgroundSync(budgetMillis, callback: SidecarSearchEnded(ended))
    }
}

/// The sidecar's listener, on an sdk thread.
private final class SidecarSearchParts: NSObject, SdkSidecarComponentsListenerProtocol {
    private let changed: @MainActor () -> Void

    init(_ changed: @escaping @MainActor () -> Void) {
        self.changed = changed
    }

    func onComponentsChanged() {
        DispatchQueue.main.async { [changed] in
            MainActor.assumeIsolated { changed() }
        }
    }
}

/// The window's answer, on an sdk thread.
private final class SidecarSearchEnded: NSObject, SdkSidecarResultCallbackProtocol {
    private let ended: @MainActor () -> Void

    init(_ ended: @escaping @MainActor () -> Void) {
        self.ended = ended
    }

    func result(_ result: SdkSidecarResult?, err: (any Error)?) {
        DispatchQueue.main.async { [ended] in
            MainActor.assumeIsolated { ended() }
        }
    }
}

#if os(iOS)
// MARK: iOS's window

/// Asks iOS for the next window, and keeps when it may be.
struct SidecarSearchSchedule {
    /// also in Info.plist
    static let taskId = "network.ur.sidecar-search"

    /// It holds when the next window may be, and nothing else. iOS keeps it
    /// shut from the device's start until the person has unlocked it once, as
    /// it does the sidecar's own files, so it also says whether those open.
    let file: URL

    init?(folder: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first) {
        guard let folder else { return nil }
        file = folder.appendingPathComponent("sidecar-search-window")
    }

    /// Nil while the device wasn't unlocked since it started, and where none
    /// was asked for.
    var next: Date? {
        guard let text = try? String(contentsOf: file, encoding: .utf8), let seconds = TimeInterval(text) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    func setNext(_ next: Date) {
        try? Data(String(Int64(next.timeIntervalSince1970)).utf8)
            .write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Asks for the next one. A window asked for before stays at its time.
    func submit(now: Date = Date()) {
        let next = Self.date(kept: next, now: now)
        setNext(next)
        let request = BGProcessingTaskRequest(identifier: Self.taskId)
        request.requiresExternalPower = true
        request.requiresNetworkConnectivity = true
        request.earliestBeginDate = next
        // iOS refuses it where the person turned background work off
        try? BGTaskScheduler.shared.submit(request)
    }

    /// The time that was kept, but never later than one interval from now, as
    /// after the clock was set back.
    static func date(
        kept: Date?, now: Date, interval: TimeInterval = SidecarSearchWindow.Settings.default().intervalSeconds
    ) -> Date {
        max(now, min(kept ?? now, now.addingTimeInterval(interval)))
    }

    func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskId)
        try? FileManager.default.removeItem(at: file)
    }
}
#endif
