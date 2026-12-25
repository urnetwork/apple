//
//  RulesController.swift
//  URnetwork
//
//  What a model on the person's device may do with their mail by itself, as
//  plain values (DESIGN-UI D-UI-162, from B18; sdk, sidecar_mail_rules_view_controller.go).
//

import Foundation
import URnetworkSdk

struct RulesScreen: SidecarScreenValue {
    struct Rule: Identifiable {
        let id: String
        /// an SdkSidecarMailRule* name of a rule
        let ruleId: String
        let isOn: Bool
        let canTurnOn: Bool
        let canTurnOff: Bool
        /// why it doesn't run on this device, an SdkSidecarMailRule* value, ""
        /// where it does
        let notHereId: String
        /// it runs here once a model is on the device
        let canGetModel: Bool
        let isWorking: Bool
        let doneCount: Int
        let todayCount: Int
        let lastRunAt: Date?
        // what it goes by
        let messageMinCount: Int
        let windowDays: Int
        let dayMaxCount: Int
    }

    /// The lists that a rule would leave, before it is turned on.
    struct Preview {
        let ruleId: String
        /// what turning it on agrees to
        let version: Int64
        let shown: KitShown
        let rows: SidecarRows<Sender>
        let leaveCount: Int
        let todayCount: Int
        /// how far the model has read
        let checkedCount: Int
        let toCheckCount: Int
        let canTurnOn: Bool
        let isWorking: Bool

        var id: String { ruleId }
    }

    /// A mailing list. It is about someone's mail, so it is never printed.
    struct Sender: SidecarRow, CustomStringConvertible, CustomReflectable {
        let id: String
        let version: Int64
        /// the sender's own words, and its address or the list's id
        let name: String
        let address: String
        let messageCount: Int
        let lastAt: Date?
        /// off where the person took it out
        let isLeaving: Bool

        var description: String { "RulesScreen.Sender" }
        var customMirror: Mirror { Mirror(self, children: [:]) }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var rules: [Rule] = []
    /// nil while none is open
    var preview: Preview?
    /// an SdkSidecarMailRuleError*, "" for none
    var errorId = ""
}

final class RulesController: SidecarScreenController {
    private let rules: SdkSidecarMailRulesViewController

    init?(_ source: SidecarSource) {
        guard let rules = source.sidecar.openMailRulesViewController(source.api) else { return nil }
        self.rules = rules
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = rules.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { rules.start() }
    func stop() { rules.stop() }
    func close() { rules.close() }

    func read(after held: RulesScreen?) -> RulesScreen? {
        guard let snapshot = rules.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? RulesScreen(), snapshot) { return next }
        return rules.getSnapshotSince(0).flatMap { Self.next(RulesScreen(), $0) }
    }

    /// Nil where the rows that are held don't go with the ones that came.
    private static func next(_ held: RulesScreen, _ snapshot: SdkSidecarMailRulesSnapshot) -> RulesScreen? {
        var next = held
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.rules = burnerValues(snapshot.rules?.len()) { snapshot.rules?.get($0).map(rule) }
        next.errorId = snapshot.errorId
        guard let preview = snapshot.preview else {
            next.preview = nil
            return next
        }
        var rows = held.preview.flatMap { $0.ruleId == preview.ruleId ? $0.rows : nil } ?? SidecarRows()
        guard rows.apply(preview.list, row: { preview.rows?.get($0).map(sender) }) else { return nil }
        next.preview = .init(
            ruleId: preview.ruleId,
            version: preview.version,
            shown: KitShown(preview.read),
            rows: rows,
            leaveCount: Int(preview.leaveCount),
            todayCount: Int(preview.todayCount),
            checkedCount: Int(preview.checkedCount),
            toCheckCount: Int(preview.toCheckCount),
            canTurnOn: preview.canTurnOn,
            isWorking: preview.working
        )
        return next
    }

    private static func rule(_ rule: SdkSidecarMailRule) -> RulesScreen.Rule {
        .init(
            id: rule.key,
            ruleId: rule.id_,
            isOn: rule.on,
            canTurnOn: rule.canTurnOn,
            canTurnOff: rule.canTurnOff,
            notHereId: rule.notHereId,
            canGetModel: rule.canGetModel,
            isWorking: rule.working,
            doneCount: Int(rule.doneCount),
            todayCount: Int(rule.todayCount),
            lastRunAt: sidecarDate(millis: rule.lastRunMillis),
            messageMinCount: Int(rule.messageMinCount),
            windowDays: Int(rule.windowDays),
            dayMaxCount: Int(rule.dayMaxCount)
        )
    }

    private static func sender(_ sender: SdkSidecarMailRuleSender) -> RulesScreen.Sender {
        .init(
            id: sender.key,
            version: sender.version,
            name: sender.name,
            address: sender.address,
            messageCount: Int(sender.messageCount),
            lastAt: sidecarDate(millis: sender.lastMillis),
            isLeaving: sender.leave
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { rules.refresh() }
    /// Opens the lists that the rule would leave.
    func preview(_ rule: RulesScreen.Rule) { rules.preview(rule.ruleId) }
    /// Leaves the preview: nothing is turned on.
    func cancelPreview() { rules.cancelPreview() }
    /// A list that is taken out is kept from the rule for good.
    func setLeaving(_ sender: RulesScreen.Sender, _ isLeaving: Bool) { rules.leave(sender.id, leave: isLeaving) }
    /// Turns it on for what the preview showed. For an older one it only reads
    /// the lists again.
    func turnOn(_ preview: RulesScreen.Preview) { rules.turn(on: preview.ruleId, version: preview.version) }
    func turnOff(_ rule: RulesScreen.Rule) { rules.turnOff(rule.ruleId) }
    func loadMore() { rules.loadMore() }
    func clearError() { rules.clearError() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailRulesListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailRulesChanged() { changed() }
}
