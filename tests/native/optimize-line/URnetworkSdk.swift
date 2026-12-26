// Stands in for the sdk's Optimize controller, so the app's own store and line
// (OptimizeStore.swift, OptimizeLine.swift) run as they are.

import Foundation

public let SdkOptimizeStateHidden = "hidden"
public let SdkOptimizeStateWaiting = "waiting"
public let SdkOptimizeStateReady = "ready"
public let SdkOptimizeStateRunning = "running"
public let SdkOptimizeStateDone = "done"
public let SdkOptimizeResultRemoved = "removed"
public let SdkOptimizeResultNone = "none"
public let SdkOptimizeResultFailed = "failed"

public protocol SdkSubProtocol: AnyObject {
    func close()
}

public protocol SdkOptimizeListenerProtocol: AnyObject {
    func optimizeChanged(_ snapshot: SdkOptimizeSnapshot?)
}

public final class SdkOptimizeSnapshot {
    public var version: Int64 = 0
    public var shown = false
    public var state = SdkOptimizeStateHidden
    public var canTap = false
    public var progress = 0.0
    public var automatic = false
    public var result = ""
    public var removedCount = 0
    public var textKey = ""

    public init(_ version: Int64, _ state: String, _ textKey: String, progress: Double = 0) {
        self.version = version
        self.shown = state != SdkOptimizeStateHidden
        self.state = state
        self.canTap = state == SdkOptimizeStateReady
        self.progress = progress
        self.textKey = textKey
    }
}

public final class SdkOptimizeViewController {
    private final class Sub: SdkSubProtocol {
        let end: () -> Void
        init(_ end: @escaping () -> Void) { self.end = end }
        func close() { end() }
    }

    public var current: SdkOptimizeSnapshot
    public var taps = 0
    public var closed = false
    // kept after the sub ends: a report already on its way when it closed
    public var listener: SdkOptimizeListenerProtocol?
    public var listening = false

    public init(_ current: SdkOptimizeSnapshot) { self.current = current }

    public func add(_ listener: SdkOptimizeListenerProtocol?) -> SdkSubProtocol? {
        self.listener = listener
        listening = true
        return Sub { [weak self] in self?.listening = false }
    }

    public func getSnapshot() -> SdkOptimizeSnapshot? { current }
    public func optimize() { taps += 1 }
    public func close() { closed = true }
}

public final class SdkDeviceRemote {
    /// The snapshot the next controller opens with.
    public var next = SdkOptimizeSnapshot(1, SdkOptimizeStateHidden, "")
    public var opened: [SdkOptimizeViewController] = []
    public var callsOnMain = 0

    public init() {}

    public func openOptimizeViewController() -> SdkOptimizeViewController? {
        if Thread.isMainThread { callsOnMain += 1 }
        let controller = SdkOptimizeViewController(next)
        opened.append(controller)
        return controller
    }

    public func close(_ controller: SdkOptimizeViewController?) {
        if Thread.isMainThread { callsOnMain += 1 }
        controller?.close()
    }
}
