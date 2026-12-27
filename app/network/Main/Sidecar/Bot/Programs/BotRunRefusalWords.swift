//
//  BotRunRefusalWords.swift
//  URnetwork
//
//  Why a run of a program didn't start, and what helps (DESIGN-UI T14). The sdk
//  says which reason and which way; the core's own words are never shown.
//

import Foundation
import URnetworkSdk

enum BotRunRefusalWords {
    static func text(_ refusal: BotProgramScreen.Refusal) -> String {
        let agent = sidecarName(refusal.agent)
        let model = sidecarName(refusal.model)
        let place = sidecarName(refusal.place)
        switch refusal.reasonId {
        case SdkSidecarProgramRunRefusedInput: return sidecarText("programs_run_refused_input", sidecarName(refusal.input))
        case SdkSidecarProgramRunRefusedNothing: return sidecarText("programs_run_refused_nothing")
        case SdkSidecarProgramRunRefusedProfile: return sidecarText("programs_run_refused_profile", agent)
        case SdkSidecarProgramRunRefusedProfileHere: return sidecarText("programs_run_refused_profile_here", agent)
        case SdkSidecarProgramRunRefusedModel: return sidecarText("programs_run_refused_model", agent, model)
        case SdkSidecarProgramRunRefusedDisclosure: return sidecarText("programs_run_refused_disclosure")
        case SdkSidecarProgramRunRefusedTools: return sidecarText("programs_run_refused_tools", agent, model)
        case SdkSidecarProgramRunRefusedBudget: return sidecarText("programs_run_refused_budget", agent)
        case SdkSidecarProgramRunRefusedImport: return sidecarText("programs_run_refused_import")
        case SdkSidecarProgramRunRefusedDue: return sidecarText("programs_run_refused_due")
        case SdkSidecarProgramRunRefusedPlace: return sidecarText("programs_run_refused_place", place)
        case SdkSidecarProgramRunRefusedPlaceOfSkill: return sidecarText("programs_run_refused_place_of_skill", place)
        case SdkSidecarProgramRunRefusedTier: return sidecarText("programs_run_refused_tier", place)
        case SdkSidecarProgramRunRefusedChanged: return sidecarText("programs_run_refused_changed")
        // it may run: nothing starts it again but the person
        case SdkSidecarProgramRunRefusedUnsure: return sidecarText("programs_run_refused_unsure")
        default: return sidecarText("programs_run_refused_failed")
        }
    }

    /// What is read over the form, which then still stands.
    static let disclosureWayId = SdkSidecarProgramRunWayDisclosure

    /// What helps, on a page or a sheet of its own.
    enum Way {
        /// the program's models, or the person's own rules for models
        case model
        case models
        case budget
        case enclave
        case skillImport

        /// Nil for none, for a field of the form, and for one that this build
        /// doesn't know.
        init?(_ wayId: String) {
            switch wayId {
            case SdkSidecarProgramRunWayModel: self = .model
            case SdkSidecarProgramRunWayModels: self = .models
            case SdkSidecarProgramRunWayBudget: self = .budget
            case SdkSidecarProgramRunWayEnclave: self = .enclave
            case SdkSidecarProgramRunWayImport: self = .skillImport
            default: return nil
            }
        }

        var label: String {
            switch self {
            case .model: return sidecarText("programs_run_way_model")
            case .models: return sidecarText("programs_run_way_models")
            case .budget: return sidecarText("programs_run_way_budget")
            case .enclave: return sidecarText("programs_run_way_enclave")
            case .skillImport: return sidecarText("programs_run_way_import")
            }
        }
    }

    // MARK: the form's fields

    static let dueId = "due"
    static let placeId = "place"
    static func inputId(_ name: String) -> String { "input:" + name }

    /// The field of the form that has to be changed, nil for none.
    static func field(_ refusal: BotProgramScreen.Refusal) -> String? {
        switch refusal.wayId {
        case SdkSidecarProgramRunWayInputs: return inputId(refusal.input)
        case SdkSidecarProgramRunWayDue: return dueId
        case SdkSidecarProgramRunWayPlace: return placeId
        default: return nil
        }
    }
}
