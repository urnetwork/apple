//
//  PlansView.swift
//  URnetwork
//
//  The person's own ChatGPT and Grok plans (DESIGN-UI A6), and the provider keys
//  under them (A7). A sign-in belongs to the device it was made on, so the page
//  is of this device alone. A key stands beside the plans where there is room.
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
            detailId: { _, keyId in keyId },
            onCloseDetail: { _ in keys.controller?.openKey("") }
        ) { screen, controller, open in
            PlanList(screen: screen ?? PlansScreen(), controller: controller) {
                ProviderKeysSection(screen: keys.screen ?? ProviderKeysScreen(), controller: keys.controller) { keyId in
                    keys.controller?.openKey(keyId)
                    open(keyId)
                }
            }
            .modifier(PlanAsking(screen: screen, controller: controller))
        } detail: { _, keyId, _ in
            ProviderKeyPage(
                keyId: keyId ?? "", screen: keys.screen ?? ProviderKeysScreen(), controller: keys.controller,
                onExits: onExits
            )
        }
        // the key that is open is this page's own
        .environment(\.sidecarPages, nil)
        .modifier(ProviderKeyStepping(screen: keys.screen, controller: keys.controller))
        .modifier(BotPlaceFollowing { host, isShown, _ in
            keys.follow(host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: isShown)
        })
    }
}

private struct PlanList<Keys: View>: View {
    let screen: PlansScreen
    let controller: PlansController?
    @ViewBuilder let keys: Keys

    var body: some View {
        KitScreen(title: sidecarText("account_plans")) {
            KitPageNote(sidecarText("plans_this_device"))
            KitPageNote(sidecarText("plans_free"))
            KitRead(
                shown: screen.shown,
                words: .page(empty: sidecarText("plans_failed"), failed: sidecarText("plans_failed")),
                skeletonCount: 2,
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                if screen.plans.isEmpty {
                    KitSection { KitMessage(text: sidecarText("plans_none"), isInCard: true) }
                }
                ForEach(screen.plans) { plan in
                    PlanSection(screen: screen, plan: plan, controller: controller)
                }
            }
            keys
        }
    }
}

/// A plan: whose it is and how it stands, what to do about it, and what may
/// use it.
private struct PlanSection: View {
    @Environment(\.openURL) private var openURL

    let screen: PlansScreen
    let plan: PlansScreen.Plan
    let controller: PlansController?

    /// one act at a time on the page
    private var isFree: Bool { controller != nil && screen.step == nil }

    private var isSending: Bool {
        screen.step?.planId == plan.id && screen.step?.kindId == SdkSidecarPersonalPlanStepSending
    }

    var body: some View {
        KitSection {
            KitGroup {
                VStack(alignment: .leading, spacing: 0) {
                    KitRow(
                        title: plan.name,
                        supporting: KitRules.facts([
                            plan.account.isEmpty ? nil : sidecarAddress(plan.account), PlansWords.state(plan),
                        ]),
                        end: isSending ? .busy : .none,
                        isWhole: true,
                        pill: ModelTierWords.pill(plan.tierId)
                    )
                    if !actions.isEmpty {
                        KitActions(actions: actions, menuLabel: plan.name)
                            .padding(.bottom, KitSpace.m)
                    }
                    if let error = PlansWords.connectError(plan.connectErrorId) {
                        KitNote(text: error)
                            .padding(.bottom, KitSpace.m)
                    }
                }
                if plan.canSetBackground {
                    KitRow(
                        title: sidecarText("plans_background"),
                        end: .toggle(isOn: plan.isInBackground) { controller?.setBackground(plan.id, $0) },
                        isEnabled: isFree, isWhole: true
                    )
                }
                if plan.canSetLimitWait {
                    KitRow(
                        title: sidecarText("plans_wait_limit"),
                        end: .toggle(isOn: plan.isWaitingAtLimit) { controller?.setLimitWait(plan.id, $0) },
                        isEnabled: isFree, isWhole: true
                    )
                }
            }
        }
        if !plan.apps.isEmpty {
            KitSection(
                title: sidecarText("plans_gateway_title"),
                note: plan.isWarnedOfApps
                    ? [sidecarText("plans_gateway_warning", plan.company), sidecarText("plans_gateway_recorded")]
                        .joined(separator: "\n")
                    : nil
            ) {
                KitGroup {
                    ForEach(plan.apps) { app in
                        KitRow(
                            title: sidecarName(app.name),
                            end: .toggle(isOn: app.isAllowed) { controller?.setAllowed(plan.id, app, $0) },
                            isEnabled: isFree, isWhole: true
                        )
                    }
                }
            }
        }
        if !screen.errorId.isEmpty, screen.errorPlanId == plan.id {
            KitSection {
                KitMessage(
                    text: PlansWords.error(screen.errorId, name: plan.name, company: plan.company),
                    action: KitAction(label: String(localized: "Got it")) { controller?.clearError() },
                    isInCard: true
                )
            }
        }
    }

    private var actions: [KitAction] {
        PlansWords.acts(plan).map { act in
            KitAction(
                label: PlansWords.act(act, of: plan), isDanger: act == .disconnect, isEnabled: isFree
            ) { run(act) }
        }
    }

    private func run(_ act: PlansWords.Act) {
        switch act {
        case .usage: PlansWords.page(plan.usageUrl).map { openURL($0) }
        case .connect, .signInAgain: controller?.connect(plan.id)
        case .tryAgain: controller?.tryAgain(plan.id)
        case .another: controller?.connectAnother(plan.id)
        case .disconnect: controller?.disconnect(plan.id)
        }
    }
}

/// What is asked or shown on the way of an act, one sheet for all of it. While
/// the act only runs, its card shows that.
private struct PlanAsking: ViewModifier {
    let screen: PlansScreen?
    let controller: PlansController?

    func body(content: Content) -> some View {
        content
            .sidecarSheet(step, id: { "\($0.planId) \($0.actId)" }, onClose: { controller?.cancel() }) {
                PlanStepSheet(step: $0, controller: controller)
            }
    }

    private var step: PlansScreen.Step? {
        guard let step = screen?.step, step.kindId != SdkSidecarPersonalPlanStepSending else { return nil }
        return step
    }
}

private struct PlanStepSheet: View {
    let step: PlansScreen.Step
    let controller: PlansController?

    var body: some View {
        if let question = PlansWords.question(step) {
            KitSheet(heading: question.title, request: AnyHashable(step.revision)) {
                KitPageNote(question.message.isEmpty ? nil : question.message)
            } foot: {
                let proceed = KitAction(label: question.button, isDanger: question.isDanger, needsAll: true) {
                    controller?.proceed(step)
                }
                // it says what came of it, and there is nothing to cancel
                if step.kindId == SdkSidecarPersonalPlanStepConnected {
                    KitButton(action: proceed, weight: .primary, isFullWidth: true)
                } else {
                    foot(proceed)
                }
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
            KitSheet(heading: step.planName) {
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

/// A sign-in on its way: at the company's page, or by a code to type there.
private struct PlanSignIn: View {
    let step: PlansScreen.Step
    let controller: PlansController?

    var body: some View {
        if step.kindId == SdkSidecarPersonalPlanStepCode {
            PlanCode(step: step)
        } else {
            KitPageNote(sidecarText("plans_signing_in_browser", step.company))
            KitSkeleton(count: 1)
                .padding(.top, KitSpace.gap(.block))
            if step.signInPageId != SdkSidecarSignInPageNone {
                KitSection {
                    KitActions(
                        actions: [KitAction(label: sidecarText("sign_in_open_page_again")) { controller?.openPageAgain() }],
                        menuLabel: step.planName
                    )
                }
            }
        }
    }
}

/// A code to type at the company's address, in any browser.
private struct PlanCode: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.openURL) private var openURL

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
            if let page = PlansWords.page(step.address) {
                KitButton(
                    action: KitAction(label: sidecarText("plans_continue_to", step.company)) { openURL(page) },
                    weight: .primary, isFullWidth: true
                )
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
