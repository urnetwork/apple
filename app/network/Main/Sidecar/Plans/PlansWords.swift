//
//  PlansWords.swift
//  URnetwork
//
//  The words of the person's own AI plans (DESIGN-UI A6).
//

import Foundation
import URnetworkSdk

enum PlansWords {
    /// A limit's reset or a code's end.
    static func time(_ at: Date) -> String {
        at.formatted(date: .abbreviated, time: .shortened)
    }

    /// A company's page, nil for what isn't one.
    static func page(_ address: String) -> URL? {
        URL(string: address).flatMap { $0.scheme == "https" ? $0 : nil }
    }

    /// Where a plan stands, nil for one that is in use.
    static func state(_ plan: PlansScreen.Plan) -> String? {
        switch plan.stateId {
        case SdkSidecarPersonalPlanNotConnected:
            // xAI's own condition stands before the button
            return plan.id == SdkSidecarPersonalPlanGrok ? sidecarText("plans_grok_notice") : nil
        case SdkSidecarPersonalPlanLimited:
            if let reset = sidecarDate(millis: plan.resetMillis) {
                return sidecarText("plans_limit_resets", time(reset))
            }
            return [sidecarText("plans_limit_unknown", plan.company), retry(at: plan.retryMillis, company: plan.company)]
                .compactMap { $0 }.joined(separator: "\n")
        case SdkSidecarPersonalPlanRejected: return sidecarText("plans_rejected")
        case SdkSidecarPersonalPlanNotEligible: return sidecarText("plans_not_eligible", plan.company)
        case SdkSidecarPersonalPlanRefused: return sidecarText("plans_company_refused", plan.company)
        case SdkSidecarPersonalPlanOff: return sidecarText("plans_off")
        default: return nil
        }
    }

    /// When Sidecar asks the company again, nil where it doesn't.
    static func retry(at millis: Int64, company: String) -> String? {
        sidecarDate(millis: millis).map { sidecarText("plans_retry_at", company, time($0)) }
    }

    /// A button of a plan's card.
    enum Act: Equatable {
        case usage, connect, signInAgain, tryAgain, another, disconnect
    }

    /// The plan's own buttons, the main one first.
    static func acts(_ plan: PlansScreen.Plan) -> [Act] {
        [
            plan.usageUrl.isEmpty || plan.stateId != SdkSidecarPersonalPlanLimited ? nil : .usage,
            plan.canConnect ? .connect : nil,
            plan.canSignInAgain ? .signInAgain : nil,
            plan.canTryAgain ? .tryAgain : nil,
            plan.canUseAnother ? .another : nil,
            plan.canDisconnect ? .disconnect : nil,
        ].compactMap { $0 }
    }

    static func act(_ act: Act, of plan: PlansScreen.Plan) -> String {
        switch act {
        case .usage: return sidecarText("plans_manage_usage")
        case .connect:
            return plan.knownAccount.isEmpty
                ? sidecarText("plans_connect") : sidecarText("plans_continue_as", sidecarAddress(plan.knownAccount))
        case .signInAgain: return sidecarText("plans_sign_in_again")
        case .tryAgain: return sidecarText("plans_try_again")
        case .another: return sidecarText("plans_use_another")
        case .disconnect: return sidecarText("plans_disconnect")
        }
    }

    /// Why a plan can't be connected here, though it stands to be. Nil where it
    /// can.
    static func connectError(_ errorId: String) -> String? {
        switch errorId {
        case "": return nil
        case SdkSidecarPersonalPlanErrorOtherDevice: return sidecarText("plans_connect_computer")
        case SdkSidecarPersonalPlanErrorNoReturn: return sidecarText("plans_error_no_return")
        case SdkSidecarPersonalPlanErrorOff: return sidecarText("plans_off")
        default: return sidecarText("sidecar_state_unavailable")
        }
    }

    /// Why an act wasn't done.
    static func error(_ errorId: String, name: String, company: String) -> String {
        switch errorId {
        case SdkSidecarPersonalPlanErrorNoReturn, SdkSidecarPersonalPlanErrorOtherDevice, SdkSidecarPersonalPlanErrorOff:
            return connectError(errorId) ?? ""
        case SdkSidecarPersonalPlanErrorCompanyRefused: return sidecarText("plans_company_refused", company)
        case SdkSidecarPersonalPlanErrorNotEligible: return sidecarText("plans_not_eligible", company)
        case SdkSidecarPersonalPlanErrorNoPermission: return sidecarText("plans_error_no_permission")
        case SdkSidecarPersonalPlanErrorLimited: return sidecarText("plans_error_limited")
        case SdkSidecarPersonalPlanErrorOffline: return sidecarText("compute_pay_offline")
        case SdkSidecarPersonalPlanErrorChanged: return sidecarText("agent_prefs_moved")
        case SdkSidecarPersonalPlanErrorExpired: return sidecarText("plans_error_expired")
        case SdkSidecarPersonalPlanErrorDenied: return sidecarText("plans_error_denied", company)
        case SdkSidecarPersonalPlanErrorClosed: return sidecarText("plans_error_closed", company)
        case SdkSidecarPersonalPlanErrorNotEnded: return sidecarText("plans_error_not_ended", company)
        default: return sidecarText("plans_refused", name)
        }
    }

    /// A question before an act, or what came of it.
    struct Question {
        let title: String
        let message: String
        let button: String
        var isDanger = false
    }

    /// Nil for a step that asks nothing: the disclosure, a code and those that
    /// only wait.
    static func question(_ step: PlansScreen.Step) -> Question? {
        switch step.kindId {
        case SdkSidecarPersonalPlanStepNotice:
            return Question(
                title: step.planName,
                message: step.text,
                button: step.actId == SdkSidecarPersonalPlanAllow
                    ? String(localized: "Allow") : sidecarText("plans_continue_to", step.company)
            )
        case SdkSidecarPersonalPlanStepAccount:
            return Question(
                title: step.planName,
                message: [
                    sidecarText("plans_change_from", sidecarAddress(step.account)),
                    sidecarText("plans_change_to", sidecarAddress(step.newAccount)),
                ].joined(separator: "\n"),
                button: sidecarText("plans_use_another")
            )
        case SdkSidecarPersonalPlanStepConnected:
            return Question(
                title: sidecarText("plans_connected", step.planName),
                message: "",
                button: sidecarText("plans_connected_done")
            )
        case SdkSidecarPersonalPlanStepConfirm where step.actId == SdkSidecarPersonalPlanBackground:
            return Question(
                title: sidecarText("plans_background_title", step.planName),
                message: sidecarText("plans_background_body", step.planName),
                button: sidecarText("plans_background_allow")
            )
        case SdkSidecarPersonalPlanStepConfirm where step.actId == SdkSidecarPersonalPlanDisconnect:
            return Question(
                title: sidecarText("plans_disconnect_title", step.planName),
                message: sidecarText("plans_disconnect_body", step.company),
                button: sidecarText("plans_disconnect"),
                isDanger: true
            )
        default:
            return nil
        }
    }
}
