//
//  OptimizeStore.swift
//  URnetwork
//
//  The device's Optimize line (OptimizeLine), read from the sdk's
//  OptimizeViewController while the window shows (macOS) or the app is in
//  front (iOS): NetworkApp sets it up and suspends it with the Advanced panel's
//  store (AdvancedSettingsStore), and like it this store opens and closes the
//  controller on its device work queue, never on the main actor, and keeps the
//  last line drawn through a suspend until the new controller's first snapshot
//  replaces it. The run itself lives in the device: the controller only shows
//  it, so a run goes on, or starts by itself, with no controller open.
//

import Foundation
import SwiftUI
import URnetworkSdk

@MainActor
final class OptimizeStore: ObservableObject {

    /// nil until the device's first snapshot, and after a reset.
    @Published private(set) var line: OptimizeLine?

    // the device the line is drawn for, set up or suspended
    private var device: SdkDeviceRemote?
    // the line's controller while set up, and its listener
    private var controller: SdkOptimizeViewController?
    private var controllerSub: SdkSubProtocol?
    // the last snapshot shown of the open controller
    private var shownVersion: Int64?
    // each setup, suspend and reset retires the opens and reports before it
    private var generation = 0
    private let deviceWorkQueue: DispatchQueue

    init(deviceWorkQueue: DispatchQueue = newDeviceWorkQueue()) {
        self.deviceWorkQueue = deviceWorkQueue
    }

    /// Opens the device's controller on the device work queue. Another
    /// device's line goes at once.
    func setup(_ device: SdkDeviceRemote) {
        suspend()
        if device !== self.device {
            reset()
        }
        self.device = device
        let generation = self.generation
        let deviceWorkQueue = self.deviceWorkQueue
        let work = OptimizeOpenWork(device: device)
        readOnDeviceWorkQueue(deviceWorkQueue, work.run) { [weak self] controller in
            guard let controller else {
                return
            }
            guard let self, self.generation == generation else {
                // suspended, reset or set up again while it opened
                closeOptimizeViewController(controller, device: device, on: deviceWorkQueue)
                return
            }
            self.adopt(controller)
        }
    }

    /// Closes the controller: nobody looks. A run goes on in the device.
    func suspend() {
        generation += 1
        controllerSub?.close()
        controllerSub = nil
        if let controller {
            closeOptimizeViewController(controller, device: device, on: deviceWorkQueue)
        }
        controller = nil
        shownVersion = nil
    }

    /// Closes the controller and forgets the line: signed out, or another device.
    func reset() {
        suspend()
        device = nil
        line = nil
    }

    /// The tap: the sdk starts a run, or does nothing when it cannot.
    func optimize() {
        controller?.optimize()
    }

    /// Listens to the opened controller and shows its snapshot, then every
    /// change it reports.
    private func adopt(_ controller: SdkOptimizeViewController) {
        self.controller = controller
        controllerSub = controller.add(OptimizeChangeListener { [weak self] snapshot in
            // read on the controller's goroutine, shown on the main actor
            let line = snapshot.map { Self.line(of: $0) }
            DispatchQueue.main.async {
                self?.show(line, from: controller)
            }
        })
        show(controller.getSnapshot().map { Self.line(of: $0) }, from: controller)
    }

    /// A report handed over before the first read, and older than it, is dropped.
    private func show(_ line: OptimizeLine?, from controller: SdkOptimizeViewController) {
        guard controller === self.controller, let line else {
            return
        }
        if let shownVersion, line.version <= shownVersion {
            return
        }
        shownVersion = line.version
        self.line = line
    }

    nonisolated private static func line(of snapshot: SdkOptimizeSnapshot) -> OptimizeLine {
        OptimizeLine(
            version: snapshot.version,
            shown: snapshot.shown,
            state: snapshot.state,
            canTap: snapshot.canTap,
            progress: snapshot.progress,
            automatic: snapshot.automatic,
            result: snapshot.result,
            removedCount: snapshot.removedCount,
            textKey: snapshot.textKey
        )
    }
}

/// The open, handed to the device work queue. Unchecked, as DeviceReadWork:
/// the device is a gomobile proxy that may be called from any thread.
private struct OptimizeOpenWork: @unchecked Sendable {
    let device: SdkDeviceRemote

    func run() -> SdkOptimizeViewController? {
        device.openOptimizeViewController()
    }
}

/// Closes `controller` on `queue`, through the device that opened it.
private func closeOptimizeViewController(
    _ controller: SdkOptimizeViewController,
    device: SdkDeviceRemote?,
    on queue: DispatchQueue
) {
    closeOnDeviceWorkQueue(queue, []) {
        if let device {
            device.close(controller)
        } else {
            controller.close()
        }
    }
}

/// Each change of the snapshot, with the snapshot, on the controller's goroutine.
private class OptimizeChangeListener: NSObject, SdkOptimizeListenerProtocol {

    private let callback: @Sendable (SdkOptimizeSnapshot?) -> Void

    init(callback: @escaping @Sendable (SdkOptimizeSnapshot?) -> Void) {
        self.callback = callback
    }

    func optimizeChanged(_ snapshot: SdkOptimizeSnapshot?) {
        callback(snapshot)
    }
}
