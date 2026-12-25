//
//  SplitRulesStore.swift
//  URnetwork
//
//  The split rules screen's state: the sdk's SplitRulesViewController (sdk
//  split_rules_view_controller.go), which owns the host rules, their modes,
//  the editor's typed-value check, the presets and what makes a rule, for
//  every app. This publishes its snapshot to SwiftUI and hands it the
//  edits; the app keeps only the drawing and its strings.
//
//  The macOS app rules are the sdk's AppSplitViewController
//  (AppSplitStore.swift); the platform's capabilities (SplitTunnelPlatform)
//  tell both what this device can enforce.
//

import Foundation
import URnetworkSdk

/// What this device can enforce of the split rules (sdk
/// NewSplitTunnelCapabilities): host rules everywhere; app bypass on macOS 15
/// and later (the split tunnel system extension); no app rules on iOS, where
/// per-app VPN is MDM-only.
enum SplitTunnelPlatform {

    static func capabilities() -> SdkSplitTunnelCapabilities? {
        #if os(macOS)
        let capabilities = SdkNewSplitTunnelCapabilities(
            SdkSplitPlatformMacos,
            ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        )
        // the app never rules on itself: it is outside its own tunnel
        if let selfAppId = Bundle.main.bundleIdentifier {
            capabilities?.selfAppIds?.add(selfAppId)
        }
        return capabilities
        #else
        return SdkNewSplitTunnelCapabilities(SdkSplitPlatformIos, 0)
        #endif
    }
}

/// One host rule as the screen draws it (sdk SplitHostRuleRow).
struct SplitHostRule: Identifiable, Equatable {
    /// the rule id
    let id: String
    /// the rule's values as they match (sdk CollapseHostNames)
    let hosts: [String]
    /// a SdkSplitMode* value
    let mode: String
    /// the preset the rule is, "" for none
    let presetId: String
}

/// One preset as the screen draws it (sdk SplitPresetRow).
struct SplitPresetItem: Identifiable, Equatable {
    /// the preset id
    let id: String
    let hosts: [String]
    let sourceUrl: String
    /// a rule already holds every value
    let applied: Bool
}

/// A typed host value checked by the sdk (sdk ValidateSplitRuleHost).
struct SplitHostValidationResult: Equatable {
    /// the value the rule stores; nil when refused or empty
    let normalized: String?
    /// a SdkSplitHostError* value, "" when accepted or empty
    let error: String
    /// with the covered error: the value that covers it
    let coveredBy: String
    /// the stored form when it differs from what was typed
    let note: String?

    var isAccepted: Bool {
        normalized != nil && error.isEmpty
    }

    static let empty = SplitHostValidationResult(normalized: nil, error: "", coveredBy: "", note: nil)
}

private class SplitRulesListener: NSObject, SdkSplitRulesListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func splitRulesChanged(_ snapshot: SdkSplitRulesSnapshot?) {
        callback()
    }
}

/// Publishes the sdk's split rules snapshot and hands it the edits (see the
/// file comment).
@MainActor
class SplitRulesStore: ObservableObject {

    /// the host rules, newest first
    @Published private(set) var rules: [SplitHostRule] = []
    /// the modes the rule editor offers, in order
    @Published private(set) var editorModes: [String] = []
    @Published private(set) var presets: [SplitPresetItem] = []
    /// a rule can be made: once the device's rules were read, connected or
    /// not (the sdk adds a rule to the device's list, never replaces it)
    @Published private(set) var canCreateRule = false
    /// the platform has app rules (SdkSplitAppsNoteAppRules), else the
    /// screen says rules match sites and addresses only
    @Published private(set) var hasAppRules = false

    private var device: SdkDeviceRemote?
    private var viewController: SdkSplitRulesViewController?
    private var listenerSub: SdkSubProtocol?
    private var lastVersion: Int64 = -1
    // bumped on every setup/reset so a report from a retired listener
    // changes nothing
    private var generation = 0

    // the edits and the closes run here, never on the main actor: the
    // device's setters take its state lock, which a connect or disconnect
    // command holds through its rpc (DeviceStores)
    private let deviceWorkQueue: DispatchQueue

    init(deviceWorkQueue: DispatchQueue = newDeviceWorkQueue()) {
        self.deviceWorkQueue = deviceWorkQueue
    }

    func setup(_ device: SdkDeviceRemote) {
        reset()
        self.device = device
        guard let viewController = device.openSplitRulesViewController() else {
            return
        }
        viewController.setCapabilities(SplitTunnelPlatform.capabilities())
        self.viewController = viewController
        let generation = self.generation
        listenerSub = viewController.add(SplitRulesListener { [weak self] in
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
        rules = []
        editorModes = []
        presets = []
        canCreateRule = false
        hasAppRules = false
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

        var nextRules: [SplitHostRule] = []
        if let list = snapshot.rules {
            for i in 0..<list.len() {
                guard let row = list.get(i) else {
                    continue
                }
                nextRules.append(SplitHostRule(
                    id: row.ruleId,
                    hosts: stringListToArray(row.hosts),
                    mode: row.mode,
                    presetId: row.presetId
                ))
            }
        }
        var nextPresets: [SplitPresetItem] = []
        if let list = snapshot.presets {
            for i in 0..<list.len() {
                guard let row = list.get(i) else {
                    continue
                }
                nextPresets.append(SplitPresetItem(
                    id: row.presetId,
                    hosts: stringListToArray(row.hosts),
                    sourceUrl: row.sourceUrl,
                    applied: row.applied
                ))
            }
        }
        let nextModes = stringListToArray(snapshot.editorModes)
        let nextHasAppRules = snapshot.appsNote == SdkSplitAppsNoteAppRules

        if nextRules != rules {
            rules = nextRules
        }
        if nextPresets != presets {
            presets = nextPresets
        }
        if nextModes != editorModes {
            editorModes = nextModes
        }
        if snapshot.canCreateRule != canCreateRule {
            canCreateRule = snapshot.canCreateRule
        }
        if nextHasAppRules != hasAppRules {
            hasAppRules = nextHasAppRules
        }
    }

    /// The host rule with this id, if it still exists.
    func rule(id: String?) -> SplitHostRule? {
        guard let id else {
            return nil
        }
        return rules.first { $0.id == id }
    }

    // MARK: edits

    /// Makes a host rule of `mode` (a SdkSplitMode* value) over `hosts`.
    func createHostRule(hosts: [String], mode: String) {
        guard let viewController, !hosts.isEmpty, canCreateRule else {
            return
        }
        let work = SplitRulesEditWork(viewController: viewController, edit: .create(hosts: hosts, mode: mode))
        deviceWorkQueue.async {
            work.run()
        }
    }

    /// Changes a host rule's values and mode; no values removes it.
    func updateHostRule(id: String, hosts: [String], mode: String) {
        guard let viewController else {
            return
        }
        let work = SplitRulesEditWork(viewController: viewController, edit: .update(ruleId: id, hosts: hosts, mode: mode))
        deviceWorkQueue.async {
            work.run()
        }
    }

    /// Removes a rule by id.
    func removeRule(id: String) {
        guard let viewController else {
            return
        }
        let work = SplitRulesEditWork(viewController: viewController, edit: .remove(ruleId: id))
        deviceWorkQueue.async {
            work.run()
        }
    }

    /// Makes the preset's bypass rule.
    func applyPreset(id: String) {
        guard let viewController, canCreateRule else {
            return
        }
        let work = SplitRulesEditWork(viewController: viewController, edit: .preset(presetId: id))
        deviceWorkQueue.async {
            work.run()
        }
    }

    // MARK: the editor

    /// Checks a typed value against the values the rule will hold (sdk
    /// ValidateSplitRuleHost: never more permissive than connect's matcher).
    func validateHost(_ raw: String, existing: [String]) -> SplitHostValidationResult {
        guard let validation = SdkValidateSplitRuleHost(raw, arrayToStringList(existing)) else {
            return .empty
        }
        return SplitHostValidationResult(
            normalized: validation.accepted ? validation.normalized : nil,
            error: validation.error,
            coveredBy: validation.coveredBy,
            note: validation.note.isEmpty ? nil : validation.note
        )
    }

    /// The "*.<base>" wildcards a rule editor opened from activity offers
    /// next to the activity's exact values (SdkHostWildcardChoices).
    func wildcardChoices(_ hostValues: [String]) -> [String] {
        if hostValues.isEmpty {
            return []
        }
        return stringListToArray(SdkHostWildcardChoicesList(arrayToStringList(hostValues)))
    }

    private func stringListToArray(_ list: SdkStringList?) -> [String] {
        guard let list else {
            return []
        }
        var values: [String] = []
        values.reserveCapacity(list.len())
        for i in 0..<list.len() {
            values.append(list.get(i))
        }
        return values
    }

    private func arrayToStringList(_ values: [String]) -> SdkStringList? {
        let list = SdkStringList()
        for value in values {
            list?.add(value)
        }
        return list
    }
}

/// An edit handed to the controller on the device work queue. Unchecked: the
/// controller is a gomobile proxy that may be called from any thread, and
/// nothing here changes after the hand off.
private struct SplitRulesEditWork: @unchecked Sendable {
    enum Edit {
        case create(hosts: [String], mode: String)
        case update(ruleId: String, hosts: [String], mode: String)
        case remove(ruleId: String)
        case preset(presetId: String)
    }

    let viewController: SdkSplitRulesViewController
    let edit: Edit

    func run() {
        switch edit {
        case .create(let hosts, let mode):
            _ = viewController.createHostRule(Self.list(hosts), mode: mode)
        case .update(let ruleId, let hosts, let mode):
            _ = viewController.updateHostRule(ruleId, hosts: Self.list(hosts), mode: mode)
        case .remove(let ruleId):
            viewController.removeRule(ruleId)
        case .preset(let presetId):
            _ = viewController.applyPreset(presetId)
        }
    }

    private static func list(_ values: [String]) -> SdkStringList? {
        let list = SdkStringList()
        for value in values {
            list?.add(value)
        }
        return list
    }
}
