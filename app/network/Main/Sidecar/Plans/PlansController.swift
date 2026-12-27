//
//  PlansController.swift
//  URnetwork
//
//  The person's own ChatGPT and Grok plans over the sdk's
//  SidecarPersonalPlansViewController (DESIGN-UI A6): what is connected on this
//  device, and the steps of connecting and disconnecting. An account, a code and
//  an address are held in memory alone.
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
        /// the one that was connected here last, "" for none
        let knownAccount: String
        /// when a limit that is reached resets, 0 when the company gave no time
        let resetMillis: Int64
        /// when Sidecar asks the company again by itself, 0 for no limit
        let retryMillis: Int64
        let isWaitingAtLimit: Bool
        /// work that starts without the person may use it
        let isInBackground: Bool
        /// the company's page of what the plan has left, "" for none
        let usageUrl: String
        let canConnect: Bool
        let canSignInAgain: Bool
        let canUseAnother: Bool
        let canDisconnect: Bool
        let canTryAgain: Bool
        let canSetLimitWait: Bool
        let canSetBackground: Bool
        /// why it can't be connected here though it stands to be
        let connectErrorId: String
        let apps: [App]
        /// one of them is on: say what the company may do
        let isWarnedOfApps: Bool
        /// an SdkSidecarModelTier*
        let tierId: String
    }

    /// Another app on this computer, which may use a plan.
    struct App: Identifiable {
        let id: String
        let harness: String
        let name: String
        let isAllowed: Bool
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
        /// an SdkSidecarSignInPage*: whether the person's own browser has the page
        let signInPageId: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var plans: [Plan] = []
    var step: Step?
    /// the last act that was not done, and why, "" for none
    var errorPlanId = ""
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
                step: snapshot.step.map(PlansScreen.Step.init),
                errorPlanId: snapshot.errorPlan,
                errorId: snapshot.errorId
            )
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { plans.refresh() }
    func clearError() { plans.clearError() }
    /// For the first time, or again once the company takes the login no more.
    func connect(_ planId: String) { plans.connect(planId) }
    func connectAnother(_ planId: String) { plans.connectAnother(planId) }
    func disconnect(_ planId: String) { plans.disconnect(planId) }
    func tryAgain(_ planId: String) { plans.tryAgain(planId) }
    func setLimitWait(_ planId: String, _ isWaiting: Bool) { plans.setLimitWait(planId, wait: isWaiting) }
    /// On asks first.
    func setBackground(_ planId: String, _ isOn: Bool) { plans.setBackground(planId, on: isOn) }
    func setAllowed(_ planId: String, _ app: PlansScreen.App, _ isAllowed: Bool) {
        plans.setAllowed(planId, harness: app.harness, allowed: isAllowed)
    }
    /// Goes on from the step, by what was shown of it.
    func proceed(_ step: PlansScreen.Step) { plans.proceed(step.revision) }
    func cancel() { plans.cancel() }
    func openPageAgain() { plans.openPageAgain() }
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
            knownAccount: row.knownAccount, resetMillis: row.resetMillis, retryMillis: row.retryMillis,
            isWaitingAtLimit: row.waitAtLimit, isInBackground: row.background, usageUrl: row.usageUrl,
            canConnect: row.canConnect, canSignInAgain: row.canSignInAgain, canUseAnother: row.canUseAnother,
            canDisconnect: row.canDisconnect, canTryAgain: row.canTryAgain, canSetLimitWait: row.canSetLimitWait,
            canSetBackground: row.canSetBackground, connectErrorId: row.connectError,
            apps: sidecarValues(row.apps?.len(), { row.apps?.get($0) }) {
                .init(id: $0.key, harness: $0.harness, name: $0.name, isAllowed: $0.allowed)
            },
            isWarnedOfApps: row.appsWarn,
            tierId: row.tierId
        )
    }
}

private extension PlansScreen.Step {
    init(_ step: SdkSidecarPersonalPlanStep) {
        self.init(
            revision: step.revision, kindId: step.kind, actId: step.act, planId: step.plan, planName: step.planName,
            company: step.company, isChanged: step.changed, text: step.text,
            exposed: step.exposedLines.map(sidecarStrings) ?? [],
            privateLines: step.privateLines.map(sidecarStrings) ?? [],
            code: step.code, address: step.address, expireMillis: step.expireMillis, account: step.account,
            newAccount: step.newAccount, signInPageId: step.signInPageId
        )
    }
}
