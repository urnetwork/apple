//
//  PlansController.swift
//  URnetwork
//
//  The person's own AI plans over the sdk's SidecarPersonalPlansViewController:
//  ChatGPT, Grok and Google AI, the way to connect each, and the machines that
//  Google's Antigravity runs on (DESIGN-UI A6, T61). An account, a code and an
//  address are held in memory alone.
//

import Foundation
import URnetworkSdk

struct PlansScreen: SidecarScreenValue {
    struct Plan: Identifiable {
        /// SdkSidecarPersonalPlanChatGpt and the like
        let id: String
        let name: String
        /// whose page signs the person in
        let company: String
        /// an SdkSidecarPersonalPlan* state
        let stateId: String
        /// "" when the company gave no name
        let account: String
        /// when a limit that is reached resets, 0 when the company gave no time
        let resetMillis: Int64
        let isWaitingAtLimit: Bool
        let canConnect: Bool
        let canReplace: Bool
        let canDisconnect: Bool
        /// why it can't be connected or replaced here though it stands to be
        let connectErrorId: String
        let apps: [App]
        /// one of them is on: say what the company may do
        let isWarnedOfApps: Bool
        let machines: [Machine]
        /// an SdkSidecarModelTier*
        let tierId: String
    }

    /// Another app on one of the person's computers, which may use a plan.
    struct App: Identifiable {
        let id: String
        /// "" for a computer this device can't name
        let deviceName: String
        /// this computer: its switch is here, another's is only shown
        let isHere: Bool
        let harness: String
        let name: String
        let isAllowed: Bool
    }

    /// A machine that Antigravity can run on.
    struct Machine: Identifiable {
        let id: String
        let name: String
        let isEnclave: Bool
        /// an SdkSidecarPlanMachine* state
        let stateId: String
        let version: String
        let account: String
        let plan: String
        let canSignIn: Bool
        let canSetUp: Bool
        let canDisconnect: Bool
        let canSetSandbox: Bool
        let isSandboxed: Bool
        let models: [String]
        let limits: [Limit]
        /// Google's paid credits are on
        let hasCredits: Bool
        let isWorkspace: Bool
    }

    struct Limit {
        let group: String
        let window: String
        let leftBasisPoints: Int64
        let resetMillis: Int64
    }

    /// What is asked or shown on the way of an act.
    struct Step {
        /// names all that is shown of it, "" while it only waits
        let revision: String
        /// an SdkSidecarPersonalPlanStep* value
        let kindId: String
        let actId: String
        let planId: String
        let planName: String
        let company: String
        let machineName: String
        /// it is not what was shown before
        let isChanged: Bool
        /// a notice's words, or the disclosure's summary with its lines
        let text: String
        let exposed: [String]
        let privateLines: [String]
        let code: String
        let address: String
        let expireMillis: Int64
        let account: String
        let newAccount: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var plans: [Plan] = []
    var isMachinesOpen = false
    var machinesShown = KitShown.loading
    var machines: [Machine] = []
    var machineCount = 0
    var hasMoreMachines = false
    var step: Step?
    /// the last act that was not done, and why, "" for none
    var errorPlanId = ""
    var errorMachineId = ""
    var errorId = ""
}

final class PlansController: SidecarScreenController {
    private let plans: SdkSidecarPersonalPlansViewController

    init?(_ source: SidecarSource) {
        guard let plans = source.sidecar.openPersonalPlansViewController(source.api) else { return nil }
        self.plans = plans
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = plans.add(PlansChanges(changed))
        return { sub?.close() }
    }

    func start() { plans.start() }
    func stop() { plans.stop() }
    func close() { plans.close() }

    func read(after held: PlansScreen?) -> PlansScreen? {
        sidecarRead(after: held, from: PlansScreen(), since: plans.getSnapshotSince) { next, snapshot in
            next = PlansScreen(
                version: snapshot.version,
                shown: KitShown(snapshot.read),
                plans: sidecarValues(snapshot.plans?.len(), { snapshot.plans?.get($0) }, PlansScreen.Plan.init),
                isMachinesOpen: snapshot.machinesOpen,
                machinesShown: KitShown(snapshot.machinesRead),
                machines: PlansScreen.Machine.values(snapshot.machines),
                machineCount: snapshot.machineCount,
                hasMoreMachines: snapshot.moreMachines,
                step: snapshot.step.map(PlansScreen.Step.init),
                errorPlanId: snapshot.errorPlan,
                errorMachineId: snapshot.errorMachine,
                errorId: snapshot.errorId
            )
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { plans.refresh() }
    func clearError() { plans.clearError() }
    /// Google's opens the machines.
    func connect(_ planId: String) { plans.connect(planId) }
    func replace(_ planId: String) { plans.replace(planId) }
    func disconnect(_ planId: String) { plans.disconnect(planId) }
    func setLimitWait(_ planId: String, _ isWaiting: Bool) { plans.setLimitWait(planId, wait: isWaiting) }
    func setAllowed(_ planId: String, _ app: PlansScreen.App, _ isAllowed: Bool) {
        plans.setAllowed(planId, harness: app.harness, allowed: isAllowed)
    }
    /// Goes on from the step, by what was shown of it.
    func proceed(_ step: PlansScreen.Step) { plans.proceed(step.revision) }
    func cancel() { plans.cancel() }
    func closeMachines() { plans.closeMachines() }
    func searchMachines(_ text: String) { plans.setMachineQuery(text) }
    func loadMoreMachines() { plans.loadMoreMachines() }
    func ask(_ machine: PlansScreen.Machine, _ actId: String) { plans.askMachine(machine.id, act: actId) }
    /// Sends the code that Google shows, once.
    func send(code: String) { plans.sendCode(code) }
}

/// The controller's listener, on an sdk thread.
private final class PlansChanges: NSObject, SdkSidecarPersonalPlansViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func personalPlansViewChanged() {
        changed()
    }
}

private extension PlansScreen.Plan {
    init(_ row: SdkSidecarPersonalPlanRow) {
        self.init(
            id: row.key, name: row.name, company: row.company, stateId: row.state, account: row.account,
            resetMillis: row.resetMillis, isWaitingAtLimit: row.waitAtLimit, canConnect: row.canConnect,
            canReplace: row.canReplace, canDisconnect: row.canDisconnect, connectErrorId: row.connectError,
            apps: sidecarValues(row.apps?.len(), { row.apps?.get($0) }) {
                .init(
                    id: $0.key, deviceName: $0.deviceName, isHere: $0.here, harness: $0.harness, name: $0.name,
                    isAllowed: $0.allowed
                )
            },
            isWarnedOfApps: row.appsWarn,
            machines: PlansScreen.Machine.values(row.machines),
            tierId: row.tierId
        )
    }
}

private extension PlansScreen.Machine {
    static func values(_ rows: SdkSidecarPlanMachineRowList?) -> [PlansScreen.Machine] {
        sidecarValues(rows?.len(), { rows?.get($0) }, PlansScreen.Machine.init)
    }

    init(_ row: SdkSidecarPlanMachineRow) {
        self.init(
            id: row.key, name: row.name, isEnclave: row.enclave, stateId: row.state, version: row.version,
            account: row.account, plan: row.plan, canSignIn: row.canSignIn, canSetUp: row.canSetUp,
            canDisconnect: row.canDisconnect, canSetSandbox: row.canSetSandbox, isSandboxed: row.sandbox,
            models: row.models.map(sidecarStrings) ?? [],
            limits: sidecarValues(row.limits?.len(), { row.limits?.get($0) }) {
                .init(
                    group: $0.group, window: $0.window, leftBasisPoints: $0.leftBasisPoints, resetMillis: $0.resetMillis
                )
            },
            hasCredits: row.credits, isWorkspace: row.workspace
        )
    }
}

private extension PlansScreen.Step {
    init(_ step: SdkSidecarPersonalPlanStep) {
        self.init(
            revision: step.revision, kindId: step.kind, actId: step.act, planId: step.plan, planName: step.planName,
            company: step.company, machineName: step.machineName, isChanged: step.changed, text: step.text,
            exposed: step.exposedLines.map(sidecarStrings) ?? [],
            privateLines: step.privateLines.map(sidecarStrings) ?? [],
            code: step.code, address: step.address, expireMillis: step.expireMillis, account: step.account,
            newAccount: step.newAccount
        )
    }
}
