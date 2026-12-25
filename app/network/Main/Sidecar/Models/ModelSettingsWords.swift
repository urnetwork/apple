//
//  ModelSettingsWords.swift
//  URnetwork
//
//  What Settings > Models and its pages say (DESIGN-UI T49, T62 and T24).
//

import Foundation
import URnetworkSdk

enum ModelSettingsWords {
    /// What a type of task runs on: "Gemma 4 E4B · Local · free · Default".
    static func pick(_ pick: ModelSettingsScreen.Pick) -> String {
        if pick.usesId == SdkSidecarModelUsesNone {
            return sidecarText("models_allow_none")
        }
        return KitRules.facts([
            pick.worker,
            pick.mentor,
            pick.isLocal ? sidecarText("picker_free") : nil,
            pick.usesId == SdkSidecarModelUsesPick ? nil : sidecarText("models_default"),
            pick.isUnavailable ? sidecarText("picker_group_gone") : nil,
        ]) ?? ""
    }

    static func defaultModel(_ model: ModelSettingsScreen.Default) -> String {
        if model.usesId == SdkSidecarModelUsesNone {
            return sidecarText("models_allow_none")
        }
        return KitRules.facts([
            model.name,
            model.isLocal ? sidecarText("picker_free") : nil,
            model.isUnavailable ? sidecarText("picker_group_gone") : nil,
        ]) ?? ""
    }

    static func allowed(_ screen: ModelSettingsScreen) -> String {
        if screen.allowsEvery {
            return sidecarText("models_allow_every")
        }
        return screen.allowedCount == 0
            ? sidecarText("models_allow_none") : sidecarText("models_allow_some", screen.allowedCount)
    }

    static func resetRow(_ row: ModelSettingsScreen.ResetRow) -> String? {
        KitRules.facts([
            row.name,
            row.isLocal && row.isFree ? sidecarText("picker_free") : row.price,
            row.isLocal || !row.tierId.isEmpty ? nil : row.privacy,
        ] + row.disclosures)
    }

    // MARK: where models may run

    static func rule(_ ruleId: String) -> String {
        switch ruleId {
        case SdkSidecarModelResidencyCustodian: return sidecarText("models_residency_custodian")
        case SdkSidecarModelResidencyAllow: return String(localized: "Allow")
        case SdkSidecarModelResidencyDeny: return sidecarText("bot_run_deny")
        default: return sidecarText("models_residency_anywhere")
        }
    }

    /// "Allow · Germany, France", or the rule alone.
    static func residency(_ residency: ModelSettingsScreen.Residency) -> String {
        KitRules.facts([rule(residency.ruleId), names(residency.places.map(place))]) ?? ""
    }

    /// A place's name in the person's language. The bloc is written as it is.
    static func place(_ code: String) -> String {
        if code == SdkSidecarModelPlaceEurope {
            return code
        }
        return Locale.current.localizedString(forRegionCode: code) ?? code.uppercased()
    }

    /// "SayGM, Engy", nil for none.
    static func names(_ names: [String]) -> String? {
        names.isEmpty ? nil : names.joined(separator: ", ")
    }

    // MARK: how calls leave

    /// "This device", "URnetwork in Germany", "office, an exit of your
    /// network".
    static func way(_ kindId: String, target: String) -> String {
        switch kindId {
        case SdkSidecarModelExitDevice: return sidecarText("models_exits_device")
        case SdkSidecarModelExitAuto:
            return target.isEmpty ? sidecarText("models_exits_auto") : sidecarText("models_exits_auto_country", place(target))
        case SdkSidecarModelExitNamed: return sidecarText("models_exits_exit", sidecarName(target))
        case SdkSidecarModelExitEnclave: return sidecarText("models_exits_enclave", sidecarName(target))
        default: return sidecarText("models_exits_unknown")
        }
    }

    /// What the company would see. Nil for a way this app doesn't know.
    static func sees(_ kindId: String) -> String? {
        switch kindId {
        case SdkSidecarModelExitDevice: return sidecarText("models_exits_sees_device")
        case SdkSidecarModelExitAuto, SdkSidecarModelExitNamed: return sidecarText("models_exits_sees_exit")
        case SdkSidecarModelExitEnclave: return sidecarText("models_exits_sees_enclave")
        default: return nil
        }
    }

    /// Why a way can't be chosen, in the core's words where the app has none.
    static func refusal(_ way: ModelSettingsScreen.Way) -> String? {
        if way.isAway {
            return sidecarText("models_exits_away", self.way(way.kindId, target: way.target))
        }
        if way.canChoose || way.isChosen {
            return nil
        }
        switch way.refusedId {
        case "page": return sidecarText("models_exits_refused_page")
        case "policy": return sidecarText("models_exits_refused_policy")
        case "egress_mode": return sidecarText("models_exits_refused_egress_mode")
        default: return way.refusal.isEmpty ? sidecarText("models_exits_refused_policy") : way.refusal
        }
    }
}

/// A place that a rule can name.
struct ModelPlace: Identifiable, Equatable {
    /// the bloc's name, or a country's two letters
    let id: String
    let name: String

    /// The bloc first and the countries by their names, which only an app
    /// knows in the person's language.
    static func list(_ codes: [String]) -> [ModelPlace] {
        codes.map { ModelPlace(id: $0, name: ModelSettingsWords.place($0)) }
            .sorted { one, other in
                let isEurope = one.id == SdkSidecarModelPlaceEurope
                if isEurope != (other.id == SdkSidecarModelPlaceEurope) {
                    return isEurope
                }
                return one.name.localizedStandardCompare(other.name) == .orderedAscending
            }
    }

    /// Whether its name or its code has every word of `query`.
    func matches(_ query: String) -> Bool {
        query.split(whereSeparator: \.isWhitespace).allSatisfy {
            name.localizedStandardContains($0) || id.localizedCaseInsensitiveContains($0)
        }
    }
}
