// Drives the app's OptimizeStore and OptimizeLine and prints what they show
// (test-optimize-control_test.go has what is expected).

import Foundation
import URnetworkSdk

@main
struct Driver {

    static let queue = DispatchQueue(label: "optimize-line-test")

    /// Past the work queued on the device work queue, and what it handed to
    /// the main actor.
    static func settle() async {
        for _ in 0..<2 {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                queue.async { DispatchQueue.main.async { done.resume() } }
            }
        }
    }

    @MainActor
    static func show(_ label: String, _ store: OptimizeStore) {
        let line = store.line.map { "v\($0.version) \($0.state) \($0.words ?? "-")" } ?? "nil"
        print("\(label): \(line)")
    }

    @MainActor
    static func main() async {
        await store()
        lines()
        announcements()
    }

    @MainActor
    static func store() async {
        let store = OptimizeStore(deviceWorkQueue: queue)
        let device = SdkDeviceRemote()
        show("before", store)
        device.next = SdkOptimizeSnapshot(7, SdkOptimizeStateReady, "connect_optimize")
        store.setup(device)
        await settle()
        show("opened", store)

        let first = device.opened[0]
        store.optimize()
        first.listener?.optimizeChanged(SdkOptimizeSnapshot(9, SdkOptimizeStateRunning, "connect_optimizing", progress: 0.4))
        await settle()
        show("reported", store)
        first.listener?.optimizeChanged(SdkOptimizeSnapshot(8, SdkOptimizeStateReady, "connect_optimize"))
        await settle()
        show("an older report", store)

        store.suspend()
        first.listener?.optimizeChanged(SdkOptimizeSnapshot(10, SdkOptimizeStateReady, "connect_optimize"))
        store.optimize()
        await settle()
        show("suspended", store)
        print("the controller: taps=\(first.taps) closed=\(first.closed) listening=\(first.listening)")

        // the new controller counts its versions from the start
        device.next = SdkOptimizeSnapshot(1, SdkOptimizeStateReady, "connect_optimize")
        store.setup(device)
        show("set up again", store)
        await settle()
        show("and opened", store)

        // suspended while it opens
        store.suspend()
        device.next = SdkOptimizeSnapshot(1, SdkOptimizeStateRunning, "connect_optimizing")
        store.setup(device)
        store.suspend()
        await settle()
        show("suspended while it opened", store)
        print("closed: \(device.opened.map { $0.closed })")

        let other = SdkDeviceRemote()
        store.setup(other)
        show("another device", store)
        await settle()
        show("and opened", store)
        store.reset()
        await settle()
        show("reset", store)
        print("closed: \(other.opened.map { $0.closed }) device calls on the main thread: \(device.callsOnMain + other.callsOnMain)")
    }

    static func line(_ state: String, _ textKey: String, result: String = "", removed: Int = 0, progress: Double = 0, automatic: Bool = false) -> OptimizeLine {
        OptimizeLine(
            version: 1, shown: state != SdkOptimizeStateHidden, state: state, canTap: state == SdkOptimizeStateReady,
            progress: progress, automatic: automatic, result: result, removedCount: removed, textKey: textKey
        )
    }

    static let ready = line(SdkOptimizeStateReady, "connect_optimize")
    static let running = line(SdkOptimizeStateRunning, "connect_optimizing", progress: 0.4)
    static let removed = line(SdkOptimizeStateDone, "connect_optimize_removed", result: SdkOptimizeResultRemoved, removed: 3)

    static func lines() {
        for line in [
            line(SdkOptimizeStateHidden, ""), line(SdkOptimizeStateWaiting, ""), ready, running, removed,
            line(SdkOptimizeStateDone, "connect_optimize_none", result: SdkOptimizeResultNone),
            line(SdkOptimizeStateDone, "connect_optimize_failed", result: SdkOptimizeResultFailed),
        ] {
            print("\(line.state) \(line.result): \(line.words ?? "-") \(line.mark)")
        }
        print("every text: \(OptimizeLine.everyText().count)")
    }

    static func announcements() {
        func say(_ label: String, _ before: OptimizeLine?, _ line: OptimizeLine?, tapped: Bool = false) {
            print("\(label): \(OptimizeLine.announcement(from: before, to: line, tapped: tapped) ?? "-")")
        }
        var further = running
        further.progress = 0.6
        var byItself = running
        byItself.automatic = true
        say("shown", nil, ready)
        say("tapped", ready, running, tapped: true)
        say("further", running, further, tapped: true)
        say("in the Advanced panel", ready, running)
        say("by itself", ready, byItself, tapped: true)
        say("its result", byItself, removed)
        say("opened on a result", nil, removed)
        say("ready again", removed, ready)
        say("gone", running, nil)
    }
}
