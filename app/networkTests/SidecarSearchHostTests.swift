//
//  SidecarSearchHostTests.swift
//  networkTests
//
//  What the open sidecar's search hears of the device, and how one window of
//  iOS's begins and ends.
//

import Foundation
import Testing
@testable import URnetwork

@MainActor
struct SidecarSearchHostTests {

    private final class Search: SidecarSearchSurface {
        var told: [SidecarSearchConditions] = []
        var budgets: [Int64] = []
        var ended: () -> Void = {}

        func setConditions(_ conditions: SidecarSearchConditions) {
            told.append(conditions)
        }

        func runWindow(budgetMillis: Int64, ended: @escaping @MainActor () -> Void) {
            budgets.append(budgetMillis)
            self.ended = ended
        }
    }

    /// A sidecar whose search comes when the test says so.
    private final class Sidecar {
        let id: Int64
        var search: Search?
        var changed: (@MainActor () -> Void)?

        init(_ id: Int64, search: Search? = nil) {
            self.id = id
            self.search = search
        }

        var source: SidecarSearchSource {
            SidecarSearchSource(
                id: id,
                surface: { self.search },
                watch: { changed in
                    self.changed = changed
                    return { self.changed = nil }
                }
            )
        }
    }

    private let good = SidecarSearchConditions(isUnmetered: true, isCharging: true)

    @Test func untilTheDeviceSaysOtherwiseTheConnectionIsCostly() {
        let reports = SidecarSearchReports()
        let sidecar = Sidecar(1, search: Search())
        reports.setSource(sidecar.source)
        #expect(sidecar.search?.told == [SidecarSearchConditions()])
        #expect(SidecarSearchConditions().isUnmetered == false)
        #expect(SidecarSearchConditions().isCharging == false)
    }

    @Test func aSearchThatComesLaterHearsTheConditionsOfNow() {
        let reports = SidecarSearchReports()
        let sidecar = Sidecar(1)
        reports.setSource(sidecar.source)
        reports.setConditions(good)
        #expect(reports.surface == nil)
        let search = Search()
        sidecar.search = search
        sidecar.changed?()
        #expect(reports.surface === search)
        #expect(search.told == [good])
        // the same again isn't told twice
        reports.setConditions(good)
        reports.setSource(sidecar.source)
        #expect(search.told == [good])
        reports.setConditions(SidecarSearchConditions(isUnmetered: true, isCharging: true, isLowPower: true))
        #expect(search.told.count == 2)
    }

    @Test func aSidecarThatClosedHearsNothingMore() {
        let reports = SidecarSearchReports()
        let first = Sidecar(1, search: Search()), second = Sidecar(2, search: Search())
        reports.setSource(first.source)
        reports.setSource(second.source)
        #expect(first.changed == nil)
        reports.setConditions(good)
        #expect(first.search?.told.count == 1)
        #expect(second.search?.told == [SidecarSearchConditions(), good])
        reports.setSource(nil)
        #expect(second.changed == nil)
        #expect(reports.surface == nil)
        #expect(!reports.isOpen)
    }

    @Test func onlyWiFiAndPowerAllowAWindow() {
        #expect(good.allowsWindow)
        #expect(!SidecarSearchConditions(isUnmetered: false, isCharging: true).allowsWindow)
        #expect(!SidecarSearchConditions(isUnmetered: true, isCharging: false).allowsWindow)
        #expect(!SidecarSearchConditions(isUnmetered: true, isCharging: true, isLowPower: true).allowsWindow)
    }

    // MARK: the window

    private final class Run {
        var asked: [Int64] = []
        var ends: [SidecarSearchWindow.End] = []
        /// the timer that runs, nil once it was called off
        var timer: (seconds: TimeInterval, fire: () -> Void)?
        private(set) var window: SidecarSearchWindow!

        @MainActor
        init() {
            window = SidecarSearchWindow(
                settings: .init(openSeconds: 60, budgetSeconds: 480, graceSeconds: 30, intervalSeconds: 100),
                ask: { self.asked.append($0) },
                later: { seconds, block in
                    self.timer = (seconds, block)
                    return { self.timer = nil }
                }
            )
        }

        @MainActor
        func start() {
            window.run { self.ends.append($0) }
        }
    }

    @Test func aWindowWaitsForItsSearchAndForTheDevice() {
        let run = Run(), search = Search()
        run.start()
        #expect(run.asked == [570_000])
        #expect(run.timer?.seconds == 60)
        run.window.follow(search, allows: false)
        #expect(search.budgets.isEmpty)
        run.window.follow(search, allows: true)
        #expect(search.budgets == [480_000])
        #expect(run.timer?.seconds == 510)
        // what changes meanwhile doesn't start it again: the core stops itself
        run.window.follow(search, allows: false)
        run.window.follow(search, allows: true)
        #expect(search.budgets.count == 1)
        search.ended()
        #expect(run.ends == [.answered])
        #expect(run.asked == [570_000, 0])
        #expect(run.timer == nil)
        // a late second answer is nothing
        search.ended()
        #expect(run.ends.count == 1)
    }

    @Test func aWindowWithoutASidecarEnds() {
        let run = Run()
        run.start()
        run.timer?.fire()
        #expect(run.ends == [.notStarted])
        #expect(run.asked.last == 0)
    }

    @Test func aWindowEndsWithItsSidecar() {
        let run = Run(), search = Search()
        run.window.follow(search, allows: true)
        run.start()
        #expect(search.budgets.count == 1)
        run.window.follow(nil, allows: true)
        #expect(run.ends == [.closed])
        // the answer of the one before doesn't end the next one
        let next = Search()
        run.start()
        run.window.follow(next, allows: true)
        search.ended()
        #expect(run.ends == [.closed])
        next.ended()
        #expect(run.ends == [.closed, .answered])
    }

    @Test func aWindowThatIsTakenBackOrGetsNoAnswerEnds() {
        let run = Run(), search = Search()
        run.window.follow(search, allows: true)
        run.start()
        run.window.stop()
        run.window.stop()
        #expect(run.ends == [.stopped])
        run.start()
        run.timer?.fire()
        #expect(run.ends == [.stopped, .timedOut])
        #expect(run.asked == [570_000, 0, 570_000, 0])
    }

    @Test func oneWindowAtATime() {
        let run = Run()
        run.start()
        run.start()
        #expect(run.ends == [.busy])
        #expect(run.asked.count == 1)
    }

    #if os(iOS)
    // MARK: when

    @Test func aWindowAskedForBeforeStaysAtItsTime() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(SidecarSearchSchedule.date(kept: nil, now: now, interval: 100) == now)
        #expect(SidecarSearchSchedule.date(kept: now.addingTimeInterval(40), now: now, interval: 100) == now.addingTimeInterval(40))
        #expect(SidecarSearchSchedule.date(kept: now.addingTimeInterval(-40), now: now, interval: 100) == now)
        #expect(SidecarSearchSchedule.date(kept: now.addingTimeInterval(4000), now: now, interval: 100) == now.addingTimeInterval(100))
    }

    @Test func theTimeIsKeptInAFileOfItsOwn() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let schedule = try #require(SidecarSearchSchedule(folder: folder))
        #expect(schedule.next == nil)
        schedule.setNext(Date(timeIntervalSince1970: 1_000_000))
        #expect(schedule.next == Date(timeIntervalSince1970: 1_000_000))
    }

    @Test func infoPlistAllowsTheWindow() {
        let ids = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]
        #expect(ids?.contains(SidecarSearchSchedule.taskId) == true)
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        #expect(modes?.contains("processing") == true)
    }
    #endif
}
