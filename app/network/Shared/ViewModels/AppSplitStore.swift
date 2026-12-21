//
//  AppSplitStore.swift
//  URnetwork
//
//  The app rules' state: the sdk's AppSplitViewController (sdk
//  app_split_view_controller.go), which owns the app rows, the modes this
//  platform offers (SplitTunnelPlatform: bypass on macOS 15 and later, none
//  on iOS), which rules take effect and how a mode is stored. This publishes
//  its snapshot to SwiftUI, gives it the apps in /Applications and hands it
//  the edits.
//

import Foundation
import URnetworkSdk

/// One app row as the Apps section draws it (sdk SplitAppRow).
struct SplitAppItem: Identifiable, Equatable {
    /// the app id, a code signing identifier on macOS
    let id: String
    /// the installed app's name, else the app id
    let name: String
    let installed: Bool
    /// a SdkSplitMode* value; SdkSplitModeDefault for no rule
    let mode: String
    /// the rule takes effect now
    let active: Bool

    var hasRule: Bool {
        mode != SdkSplitModeDefault
    }
}

private class AppSplitListener: NSObject, SdkAppSplitListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func appSplitChanged(_ snapshot: SdkAppSplitSnapshot?) {
        callback()
    }
}

/// Publishes the sdk's app rules snapshot and hands it the edits (see the
/// file comment).
@MainActor
class AppSplitStore: ObservableObject {

    /// the platform has app rules: the Apps section is shown
    @Published private(set) var supported = false
    /// a new rule can be added
    @Published private(set) var canAddRule = false
    /// the apps with a rule first, then the other installed apps, by name
    @Published private(set) var rows: [SplitAppItem] = []
    /// the rules, for the split rules count
    @Published private(set) var ruleCount = 0

    private var device: SdkDeviceRemote?
    private var viewController: SdkAppSplitViewController?
    private var listenerSub: SdkSubProtocol?
    private var installedApps: [InstalledApplication] = []
    private var lastVersion: Int64 = -1
    private var generation = 0

    // the edits and the closes run here, never on the main actor (DeviceStores)
    private let deviceWorkQueue: DispatchQueue

    init(deviceWorkQueue: DispatchQueue = newDeviceWorkQueue()) {
        self.deviceWorkQueue = deviceWorkQueue
    }

    /// The rows with a rule.
    var ruledRows: [SplitAppItem] {
        rows.filter { $0.hasRule }
    }

    func setup(_ device: SdkDeviceRemote) {
        reset()
        self.device = device
        guard let viewController = device.openAppSplitViewController() else {
            return
        }
        viewController.setCapabilities(SplitTunnelPlatform.capabilities())
        viewController.setInstalledApps(Self.installedAppList(installedApps))
        self.viewController = viewController
        let generation = self.generation
        listenerSub = viewController.add(AppSplitListener { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else {
                    return
                }
                self.update()
            }
        })
        update()
    }

    /// Makes no call on the device on the main actor (DeviceStores).
    func reset() {
        generation += 1
        let device = self.device
        let viewController = self.viewController
        closeOnDeviceWorkQueue(deviceWorkQueue, [listenerSub]) {
            if let viewController {
                if let device {
                    device.close(viewController)
                } else {
                    viewController.close()
                }
            }
        }
        listenerSub = nil
        self.viewController = nil
        self.device = nil
        lastVersion = -1
        supported = false
        canAddRule = false
        rows = []
        ruleCount = 0
    }

    /// The apps the platform lists (macOS: /Applications), for their names
    /// and the picker's other rows. Kept across devices.
    func setInstalledApps(_ applications: [InstalledApplication]) {
        installedApps = applications
        viewController?.setInstalledApps(Self.installedAppList(applications))
    }

    /// Sets an app's mode (a SdkSplitMode* value; SdkSplitModeDefault
    /// removes its rule).
    func setAppMode(appId: String, mode: String) {
        guard let viewController else {
            return
        }
        if mode != SdkSplitModeDefault && !canAddRule {
            return
        }
        let work = AppSplitEditWork(viewController: viewController, appId: appId, mode: mode)
        deviceWorkQueue.async {
            work.run()
        }
    }

    /// Reads the controller's snapshot, which takes only its own lock.
    private func update() {
        guard let snapshot = viewController?.getSnapshot() else {
            return
        }
        guard snapshot.version != lastVersion else {
            return
        }
        lastVersion = snapshot.version

        var nextRows: [SplitAppItem] = []
        if let list = snapshot.rows {
            for i in 0..<list.len() {
                guard let row = list.get(i) else {
                    continue
                }
                nextRows.append(SplitAppItem(
                    id: row.appId,
                    name: row.name,
                    installed: row.installed,
                    mode: row.mode,
                    active: row.active
                ))
            }
        }
        let nextRuleCount = snapshot.bypassCount + snapshot.includeCount + snapshot.pinCount

        if snapshot.supported != supported {
            supported = snapshot.supported
        }
        if snapshot.canAddRule != canAddRule {
            canAddRule = snapshot.canAddRule
        }
        if nextRows != rows {
            rows = nextRows
        }
        if nextRuleCount != ruleCount {
            ruleCount = nextRuleCount
        }
    }

    private static func installedAppList(_ applications: [InstalledApplication]) -> SdkSplitInstalledAppList? {
        let list = SdkNewSplitInstalledAppList()
        for application in applications {
            let app = SdkSplitInstalledApp()
            app.appId = application.identifier
            app.name = application.name
            list?.add(app)
        }
        return list
    }
}

/// An edit handed to the controller on the device work queue. Unchecked, as
/// SplitRulesEditWork.
private struct AppSplitEditWork: @unchecked Sendable {
    let viewController: SdkAppSplitViewController
    let appId: String
    let mode: String

    func run() {
        _ = viewController.setAppMode(appId, mode: mode)
    }
}
