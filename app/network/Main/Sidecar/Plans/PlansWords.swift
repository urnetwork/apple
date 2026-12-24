//
//  PlansWords.swift
//  URnetwork
//
//  The words of the person's own AI plans (DESIGN-UI A6, T61).
//

import Foundation
import URnetworkSdk

enum PlansWords {
    /// A limit's reset or a code's end.
    static func time(_ at: Date) -> String {
        at.formatted(date: .abbreviated, time: .shortened)
    }

    /// Where a plan stands, nil for one with no login and one in use.
    static func state(_ plan: PlansScreen.Plan) -> String? {
        switch plan.stateId {
        case SdkSidecarPersonalPlanLimited:
            guard let reset = sidecarDate(millis: plan.resetMillis) else { return sidecarText("plans_limit_reached") }
            return sidecarText("plans_limit_resets", time(reset))
        case SdkSidecarPersonalPlanRejected: return sidecarText("plans_rejected")
        case SdkSidecarPersonalPlanOff: return sidecarText("plans_off")
        case SdkSidecarPersonalPlanWaiting: return sidecarText("plans_waiting_for_copy")
        default: return nil
        }
    }

    /// Why an act wasn't done.
    static func error(_ errorId: String, name: String, company: String) -> String {
        switch errorId {
        case SdkSidecarPersonalPlanErrorNotReleased: return sidecarText("sidecar_state_unavailable")
        case SdkSidecarPersonalPlanErrorNoReturn: return sidecarText("plans_connect_computer")
        case SdkSidecarPersonalPlanErrorOffline: return sidecarText("compute_pay_offline")
        case SdkSidecarPersonalPlanErrorChanged: return sidecarText("agent_prefs_moved")
        case SdkSidecarPersonalPlanErrorExpired: return sidecarText("plans_error_expired")
        case SdkSidecarPersonalPlanErrorDenied: return sidecarText("plans_error_denied", company)
        case SdkSidecarPersonalPlanErrorClosed: return sidecarText("plans_error_closed", company)
        case SdkSidecarPersonalPlanErrorOff: return sidecarText("plans_off")
        case SdkSidecarPersonalPlanErrorNotEnded: return sidecarText("plans_error_not_ended", company)
        case SdkSidecarPersonalPlanErrorNoCopy: return sidecarText("plans_error_no_copy")
        case SdkSidecarPersonalPlanErrorCode: return sidecarText("plans_error_code")
        case SdkSidecarPersonalPlanErrorTooOld: return sidecarText("google_plan_old")
        case SdkSidecarPersonalPlanErrorRestarted: return sidecarText("google_plan_restart")
        case SdkSidecarPersonalPlanErrorStopped: return sidecarText("plans_error_stopped")
        default: return sidecarText("plans_refused", name)
        }
    }

    static func app(_ app: PlansScreen.App) -> String {
        sidecarText(
            "plans_gateway_row",
            app.name,
            app.deviceName.isEmpty ? sidecarText("bot_sessions_another_device") : sidecarName(app.deviceName)
        )
    }

    /// A machine's facts: what runs there, who is signed in, and what keeps it
    /// from working.
    static func facts(_ machine: PlansScreen.Machine) -> String? {
        KitRules.facts([
            machine.version.isEmpty ? nil : sidecarText("google_plan_version", machine.version),
            machine.account.isEmpty ? nil : sidecarText("google_plan_identity", sidecarAddress(machine.account)),
            machine.plan.isEmpty ? nil : machine.plan,
            state(machine),
            machine.isWorkspace ? sidecarText("google_plan_workspace") : nil,
            machine.hasCredits ? sidecarText("google_plan_credits") : nil,
        ])
    }

    /// Nil for one that is signed in.
    static func state(_ machine: PlansScreen.Machine) -> String? {
        switch machine.stateId {
        case SdkSidecarPlanMachineSignedIn: return nil
        case SdkSidecarPlanMachineNotFound: return sidecarText("google_plan_missing")
        case SdkSidecarPlanMachineTooOld: return sidecarText("google_plan_old")
        case SdkSidecarPlanMachineSignedOut: return sidecarText("google_plan_signed_out")
        case SdkSidecarPlanMachineRestarted: return sidecarText("google_plan_restart")
        case SdkSidecarPlanMachineStopped: return sidecarText("plans_error_stopped")
        default: return sidecarText("sidecar_state_unavailable")
        }
    }

    /// The button of a machine's act.
    static func act(_ actId: String) -> String {
        switch actId {
        case SdkSidecarPlanMachineSetup: return sidecarText("google_plan_setup")
        case SdkSidecarPlanMachineSignIn: return String(localized: "Sign in")
        case SdkSidecarPlanMachineSandboxOn: return sidecarText("google_plan_sandbox", String(localized: "On"))
        case SdkSidecarPlanMachineSandboxOff: return sidecarText("google_plan_sandbox", String(localized: "Off"))
        default: return sidecarText("plans_disconnect")
        }
    }

    /// The acts that a machine takes. On the plans' own page the sandbox isn't
    /// among them.
    static func acts(_ machine: PlansScreen.Machine, isOfPlan: Bool) -> [String] {
        [
            machine.canSignIn ? SdkSidecarPlanMachineSignIn : nil,
            machine.canSetUp ? SdkSidecarPlanMachineSetup : nil,
            machine.canSetSandbox && !isOfPlan
                ? (machine.isSandboxed ? SdkSidecarPlanMachineSandboxOff : SdkSidecarPlanMachineSandboxOn) : nil,
            machine.canDisconnect ? SdkSidecarPlanMachineDisconnect : nil,
        ].compactMap { $0 }
    }

    static func left(_ limit: PlansScreen.Limit) -> String {
        let share = (Double(limit.leftBasisPoints) / 10_000).formatted(.percent.precision(.fractionLength(0)))
        return sidecarText("google_plan_remaining", share, sidecarDate(millis: limit.resetMillis).map(time) ?? "")
    }

    /// A question before an act.
    struct Question {
        let title: String
        let message: String
        let button: String
        var isDanger = false
    }

    /// Nil for a step that asks nothing: the disclosure, a code, an address
    /// and those that only wait.
    static func question(_ step: PlansScreen.Step, in screen: PlansScreen) -> Question? {
        switch step.kindId {
        case SdkSidecarPersonalPlanStepNotice:
            return Question(
                title: step.planName,
                message: step.text.isEmpty ? sidecarText("plans_grok_notice") : step.text,
                button: String(localized: "Continue")
            )
        case SdkSidecarPersonalPlanStepAccount:
            return Question(
                title: sidecarText("plans_replace_title", step.planName),
                message: sidecarText("plans_disconnect_body", step.company),
                button: sidecarText("plans_replace"),
                isDanger: true
            )
        case SdkSidecarPersonalPlanStepConfirm:
            return confirmation(step, in: screen)
        default:
            return nil
        }
    }

    private static func confirmation(_ step: PlansScreen.Step, in screen: PlansScreen) -> Question {
        switch step.actId {
        case SdkSidecarPersonalPlanReplace:
            return Question(
                title: sidecarText("plans_replace_title", step.planName),
                message: sidecarText("plans_replace_body", step.company),
                button: sidecarText("plans_replace"),
                isDanger: true
            )
        case SdkSidecarPersonalPlanDisconnect:
            return Question(
                title: sidecarText("plans_disconnect_title", step.planName),
                message: sidecarText("plans_disconnect_body", step.company),
                button: sidecarText("plans_disconnect"),
                isDanger: true
            )
        case SdkSidecarPersonalPlanAllow:
            return Question(
                title: step.planName,
                message: step.text.isEmpty ? sidecarText("plans_gateway_warning", step.company) : step.text,
                button: String(localized: "Continue")
            )
        default:
            return Question(
                title: step.machineName,
                message: step.text.isEmpty ? effect(of: step, in: screen) : step.text,
                button: act(step.actId),
                isDanger: step.actId == SdkSidecarPlanMachineDisconnect
            )
        }
    }

    /// What an act does on its machine. A computer stays signed in to
    /// Antigravity when it is disconnected, and an enclave doesn't.
    private static func effect(of step: PlansScreen.Step, in screen: PlansScreen) -> String {
        switch step.actId {
        case SdkSidecarPlanMachineSetup:
            return sidecarText("google_plan_setup_warning")
        case SdkSidecarPlanMachineDisconnect:
            let named = (screen.machines + screen.plans.flatMap(\.machines)).filter { $0.name == step.machineName }
            if !named.isEmpty, named.allSatisfy(\.isEnclave) {
                return sidecarText("google_plan_enclave_disconnect")
            }
            return named.contains(where: \.isEnclave)
                ? sidecarText("google_plan_footer") : sidecarText("google_plan_disconnect")
        default:
            return sidecarText("google_plan_footer")
        }
    }
}
