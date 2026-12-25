//
//  PlansView.swift
//  URnetwork
//
//  The person's own AI plans (DESIGN-UI A6), the provider keys under them (A7)
//  and the machines that Google AI runs on (T61). The machines or a key stand
//  beside the plans where there is room.
//

import SwiftUI
import URnetworkSdk

struct PlansView: View {
    /// how the calls that a key pays for leave
    let onExits: (_ keyId: String) -> Void

    /// one for the rows and the page of a key, so that both say the same
    @StateObject private var keys = BotHolder(ProviderKeysController.init)

    var body: some View {
        SidecarDetailScreen(
            open: { PlansController($0) },
            detailId: { screen, keyId in screen.isMachinesOpen ? SdkSidecarPersonalPlanGoogle : keyId },
            onCloseDetail: {
                $0.closeMachines()
                keys.controller?.openKey("")
            }
        ) { screen, controller, open in
            PlanList(screen: screen ?? PlansScreen(), controller: controller) {
                ProviderKeysSection(screen: keys.screen ?? ProviderKeysScreen(), controller: keys.controller) { keyId in
                    controller?.closeMachines()
                    keys.controller?.openKey(keyId)
                    open(keyId)
                }
            }
            .modifier(PlanAsking(screen: screen, controller: controller, isOpen: screen?.isMachinesOpen != true))
        } detail: { screen, keyId, controller in
            if !screen.isMachinesOpen, let keyId {
                ProviderKeyPage(
                    keyId: keyId, screen: keys.screen ?? ProviderKeysScreen(), controller: keys.controller,
                    onExits: onExits
                )
            } else {
                PlanMachines(screen: screen, controller: controller)
                    .modifier(PlanAsking(screen: screen, controller: controller, isOpen: true))
            }
        }
        // the key that is open is this page's own
        .environment(\.sidecarPages, nil)
        .modifier(ProviderKeyStepping(screen: keys.screen, controller: keys.controller))
        .modifier(BotPlaceFollowing { host, isShown, _ in
            keys.follow(host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: isShown)
        })
    }
}

/// T61 alone, for an entry that is about Google AI.
struct GooglePlanView: View {
    /// leaves the page, once the person said no to what is said of the plan
    let onBack: () -> Void

    @State private var wasOpen = false

    var body: some View {
        SidecarScreen(open: { PlansController($0) }) { screen, controller in
            PlanMachines(screen: screen ?? PlansScreen(), controller: controller)
                .modifier(PlanAsking(screen: screen, controller: controller, isOpen: true))
                // Google's Connect opens the machines, once the plans are read
                .task(id: screen?.plans.isEmpty == false) {
                    if screen?.plans.isEmpty == false, screen?.isMachinesOpen == false {
                        controller?.connect(SdkSidecarPersonalPlanGoogle)
                    }
                }
                .kitOnChange(of: screen?.isMachinesOpen == true) { isOpen in
                    if isOpen {
                        wasOpen = true
                    } else if wasOpen, screen != nil {
                        onBack()
                    }
                }
        }
        // its controller opens the machines, which the plans' own page doesn't
        .environment(\.sidecarPages, nil)
    }
}

private struct PlanList<Keys: View>: View {
    let screen: PlansScreen
    let controller: PlansController?
    @ViewBuilder let keys: Keys

    var body: some View {
        KitScreen(title: sidecarText("account_plans")) {
            KitRead(
                shown: screen.shown,
                words: .page(empty: sidecarText("plans_failed"), failed: sidecarText("plans_failed")),
                skeletonCount: 3,
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                ForEach(screen.plans) { plan in
                    PlanSection(screen: screen, plan: plan, controller: controller)
                }
            }
            keys
        }
    }
}

/// A plan: whose it is and how it stands, the one thing to do about it, and
/// what may use it.
private struct PlanSection: View {
    let screen: PlansScreen
    let plan: PlansScreen.Plan
    let controller: PlansController?

    /// one act at a time on the page
    private var isFree: Bool { controller != nil && screen.step == nil }

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: plan.name,
                    supporting: KitRules.facts([
                        plan.account.isEmpty ? nil : sidecarAddress(plan.account), PlansWords.state(plan),
                    ]),
                    end: end,
                    pill: ModelTierWords.pill(plan.tierId)
                )
                ForEach(plan.machines) { machine in
                    PlanMachineRows(machine: machine, isOfPlan: true, isFree: isFree, controller: controller)
                }
                if plan.stateId == SdkSidecarPersonalPlanLimited || plan.isWaitingAtLimit {
                    KitRow(
                        title: sidecarText("plans_wait_limit"),
                        end: .toggle(isOn: plan.isWaitingAtLimit) { controller?.setLimitWait(plan.id, $0) },
                        isEnabled: isFree
                    )
                }
                ForEach(plan.apps) { app in
                    KitRow(
                        title: PlansWords.app(app),
                        supporting: sidecarText("plans_gateway_title"),
                        end: end(app),
                        isEnabled: isFree,
                        isWhole: true
                    )
                }
            }
        }
        if plan.canConnect || plan.canReplace, !plan.connectErrorId.isEmpty {
            KitPageNote(PlansWords.error(plan.connectErrorId, name: plan.name, company: plan.company))
        }
        if plan.isWarnedOfApps {
            KitPageNote(sidecarText("plans_gateway_warning", plan.company))
            KitPageNote(sidecarText("plans_gateway_recorded"))
        }
        if !screen.errorId.isEmpty, screen.errorPlanId == plan.id, screen.errorMachineId.isEmpty {
            PlanFailure(
                text: PlansWords.error(screen.errorId, name: plan.name, company: plan.company), controller: controller
            )
        }
    }

    private var end: KitEnd {
        if let step = screen.step, step.planId == plan.id, step.kindId == SdkSidecarPersonalPlanStepSending {
            return .busy
        }
        let canSignIn = isFree && plan.connectErrorId.isEmpty
        if plan.canConnect {
            return .act(KitAction(
                label: plan.stateId == SdkSidecarPersonalPlanWaiting
                    ? sidecarText("plans_sign_in_here") : sidecarText("plans_connect"),
                isEnabled: canSignIn
            ) { controller?.connect(plan.id) })
        }
        let actions = [
            plan.canReplace
                ? KitAction(label: sidecarText("plans_replace"), isEnabled: canSignIn) { controller?.replace(plan.id) }
                : nil,
            plan.canDisconnect
                ? KitAction(label: sidecarText("plans_disconnect"), isDanger: true, isEnabled: isFree) {
                    controller?.disconnect(plan.id)
                } : nil,
        ].compactMap { $0 }
        return actions.isEmpty ? .none : .menu(actions, label: plan.name)
    }

    /// Another computer's switch is turned there.
    private func end(_ app: PlansScreen.App) -> KitEnd {
        app.isHere
            ? .toggle(isOn: app.isAllowed) { controller?.setAllowed(plan.id, app, $0) }
            : .value(app.isAllowed ? String(localized: "On") : String(localized: "Off"))
    }
}

/// Why the last act wasn't done, until the person has read it.
private struct PlanFailure: View {
    let text: String
    let controller: PlansController?

    var body: some View {
        KitSection {
            KitMessage(
                text: text,
                action: KitAction(label: String(localized: "Got it")) { controller?.clearError() },
                isInCard: true
            )
        }
    }
}

/// T61: where Antigravity runs, each with the one thing it needs.
private struct PlanMachines: View {
    @Environment(\.openURL) private var openURL
    @State private var search = ""

    let screen: PlansScreen
    let controller: PlansController?

    /// from how many machines the page has a search
    private static let searchCount = 13
    private static let installPage = URL(string: "https://antigravity.google/docs/install/")

    var body: some View {
        KitScreen(title: sidecarText("google_plan_title")) {
            if !screen.errorId.isEmpty {
                let google = screen.plans.first { $0.id == SdkSidecarPersonalPlanGoogle }
                PlanFailure(
                    text: PlansWords.error(
                        screen.errorId, name: google?.name ?? sidecarText("google_plan_title"),
                        company: google?.company ?? ""
                    ),
                    controller: controller
                )
            }
            if screen.machinesShown.body == .content || !search.isEmpty {
                KitSectionTitle(text: sidecarText("google_plan_where"))
                    .padding(.top, KitSpace.gap(.section))
                if Self.searchCount <= screen.machineCount || !search.isEmpty {
                    KitSearch(text: $search, label: sidecarText("burner_search_title"))
                        .padding(.top, KitSpace.gap(.tight))
                }
            }
            KitRead(
                shown: screen.machinesShown,
                words: .page(empty: sidecarText("google_plan_no_machine"), failed: sidecarText("plans_failed")),
                skeletonCount: 3,
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.machinesShown.body == .content {
                KitRows(rows: screen.machines) { machine in
                    VStack(spacing: 0) {
                        PlanMachineRows(
                            machine: machine, isOfPlan: false, isFree: controller != nil && screen.step == nil,
                            controller: controller
                        )
                    }
                }
                if screen.hasMoreMachines {
                    KitSkeleton(count: 2)
                        .padding(.top, KitSpace.gap(.tight))
                        .onAppear { controller?.loadMoreMachines() }
                        .id(screen.machines.count)
                }
                if needsInstalling, let page = Self.installPage {
                    KitSection {
                        KitGroup {
                            KitRow(title: String(localized: "Learn more"), end: .go()) { openURL(page) }
                        }
                    }
                }
            }
            KitPageNote(sidecarText("google_plan_footer"))
        }
        .sidecarSearch(search, in: controller) { controller?.searchMachines($0) }
    }

    /// A computer that Antigravity isn't on, or is too old on, and which the
    /// person has to see to.
    private var needsInstalling: Bool {
        screen.machines.contains {
            !$0.isEnclave
                && ($0.stateId == SdkSidecarPlanMachineNotFound || $0.stateId == SdkSidecarPlanMachineTooOld)
        }
    }
}

/// A machine with its one act, what is left of each limit, and on its own page
/// the models it offers.
private struct PlanMachineRows: View {
    let machine: PlansScreen.Machine
    let isOfPlan: Bool
    let isFree: Bool
    let controller: PlansController?

    var body: some View {
        KitRow(title: machine.name, supporting: PlansWords.facts(machine), end: end)
        ForEach(Array(machine.limits.enumerated()), id: \.offset) { _, limit in
            KitRow(title: KitRules.facts([limit.group, limit.window]) ?? "", supporting: PlansWords.left(limit))
        }
        if !isOfPlan, !machine.models.isEmpty {
            KitRow(title: machine.models.joined(separator: ", "), isWhole: true)
        }
    }

    private var end: KitEnd {
        let actions = PlansWords.acts(machine, isOfPlan: isOfPlan).map { actId in
            KitAction(
                label: PlansWords.act(actId), isDanger: actId == SdkSidecarPlanMachineDisconnect, isEnabled: isFree
            ) { controller?.ask(machine, actId) }
        }
        switch actions.count {
        case 0: return .none
        case 1: return .act(actions[0])
        default: return .menu(actions, label: machine.name)
        }
    }
}

/// What is asked or shown on the way of an act, one sheet for all of it. While
/// the act only runs, its row shows that.
private struct PlanAsking: ViewModifier {
    let screen: PlansScreen?
    let controller: PlansController?
    let isOpen: Bool

    func body(content: Content) -> some View {
        content
            .sidecarSheet(step, id: { "\($0.planId) \($0.machineName) \($0.actId)" }, onClose: { controller?.cancel() }) {
                PlanStepSheet(screen: screen ?? PlansScreen(), step: $0, controller: controller)
            }
    }

    private var step: PlansScreen.Step? {
        guard isOpen, let step = screen?.step, step.kindId != SdkSidecarPersonalPlanStepSending else { return nil }
        return step
    }
}

private struct PlanStepSheet: View {
    let screen: PlansScreen
    let step: PlansScreen.Step
    let controller: PlansController?

    var body: some View {
        if let question = PlansWords.question(step, in: screen) {
            KitSheet(heading: question.title, request: AnyHashable(step.revision)) {
                KitPageNote(question.message)
                if step.kindId == SdkSidecarPersonalPlanStepAccount {
                    KitPageNote(sidecarText("plans_change_from", sidecarAddress(step.account)))
                    KitPageNote(sidecarText("plans_change_to", sidecarAddress(step.newAccount)))
                }
            } foot: {
                foot(KitAction(label: question.button, isDanger: question.isDanger, needsAll: true) {
                    controller?.proceed(step)
                })
            }
        } else if step.kindId == SdkSidecarPersonalPlanStepDisclosure {
            KitSheet(heading: step.planName, request: AnyHashable(step.revision)) {
                PlanDisclosure(step: step)
            } foot: {
                foot(KitAction(label: sidecarText("plans_continue_to", step.company), needsAll: true) {
                    controller?.proceed(step)
                })
            }
        } else {
            KitSheet(heading: step.machineName.isEmpty ? step.planName : step.machineName) {
                PlanSignIn(step: step, controller: controller)
            } foot: {
                KitButton(
                    action: KitAction(label: String(localized: "Cancel")) { controller?.cancel() },
                    weight: .secondary, isFullWidth: true
                )
            }
        }
    }

    private func foot(_ primary: KitAction) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if step.isChanged {
                KitOutcome(sidecarText("agent_prefs_moved"))
            }
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel")) { controller?.cancel() }, primary: primary
            )
        }
    }
}

/// A plan's disclosure whole, in the words the core gives.
private struct PlanDisclosure: View {
    let step: PlansScreen.Step

    var body: some View {
        KitPageNote(step.text)
        if !step.exposed.isEmpty {
            KitSection(title: sidecarText("support_exposed")) {
                lines(step.exposed)
            }
        }
        if !step.privateLines.isEmpty {
            KitSection(title: sidecarText("support_private")) {
                lines(step.privateLines)
            }
        }
    }

    private func lines(_ lines: [String]) -> some View {
        KitGroup {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                KitRow(title: line, isWhole: true)
            }
        }
    }
}

/// A sign-in on its way: at the company's page, by a code to type there, or on
/// another machine.
private struct PlanSignIn: View {
    let step: PlansScreen.Step
    let controller: PlansController?

    var body: some View {
        switch step.kindId {
        case SdkSidecarPersonalPlanStepCode:
            PlanCode(step: step)
        case SdkSidecarPersonalPlanStepRelay:
            PlanRelay(step: step, controller: controller)
                // what was typed for one address isn't for another
                .id(step.address)
        default:
            KitPageNote(sidecarText("plans_signing_in_browser", step.company))
            KitSkeleton(count: 1)
                .padding(.top, KitSpace.gap(.block))
        }
    }
}

/// A code to type at the company's address, in any browser.
private struct PlanCode: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let step: PlansScreen.Step

    var body: some View {
        KitPageNote(sidecarText("plans_device_code", sidecarAddress(step.address)))
        VStack(alignment: .leading, spacing: KitSpace.m) {
            Text(verbatim: step.code)
                .font(themeManager.currentTheme.kitFigureFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.layoutDirection, .leftToRight)
            if let end = sidecarDate(millis: step.expireMillis) {
                KitNote(text: KitRules.facts([String(localized: "Expires"), PlansWords.time(end)]) ?? "")
            }
            KitButton(
                action: KitAction(label: String(localized: "Copy"), systemImage: "doc.on.doc") {
                    KitCopy.copy(step.code, isSecret: true)
                },
                weight: .secondary, isFullWidth: true
            )
        }
        .padding(.horizontal, KitSpace.edge)
        .padding(.top, KitSpace.gap(.block))
    }
}

/// The sign-in of another machine: its address opened here, and the code that
/// Google shows sent back. The code is held here alone, and sent once.
private struct PlanRelay: View {
    @Environment(\.openURL) private var openURL
    @State private var code = ""

    let step: PlansScreen.Step
    let controller: PlansController?

    var body: some View {
        KitPageNote(sidecarText("google_plan_open_signin"))
        VStack(alignment: .leading, spacing: KitSpace.m) {
            KitCodeText(text: step.address)
            KitActions(
                actions: [
                    KitAction(label: sidecarText("google_plan_open")) {
                        if let page = URL(string: step.address), page.scheme == "https" {
                            openURL(page)
                        }
                    },
                    KitAction(label: String(localized: "Copy")) { KitCopy.copy(step.address, isSecret: true) },
                ],
                menuLabel: step.machineName
            )
            BurnerField(
                label: sidecarText("google_plan_paste"), text: $code, kind: .password,
                isEnabled: controller != nil, onSubmit: send
            )
            KitButton(
                action: KitAction(
                    label: String(localized: "Done"),
                    isEnabled: controller != nil && !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    run: send
                ),
                weight: .primary, isFullWidth: true
            )
        }
        .padding(.horizontal, KitSpace.edge)
        .padding(.top, KitSpace.gap(.block))
    }

    private func send() {
        guard !code.isEmpty else { return }
        controller?.send(code: code)
        code = ""
    }
}
