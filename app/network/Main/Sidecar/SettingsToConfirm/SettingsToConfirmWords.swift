//
//  SettingsToConfirmWords.swift
//  URnetwork
//
//  What a setting that waits is called, what it is set to and why it waits. A
//  setting goes by the name that it has on its own page.
//

import Foundation
import URnetworkSdk

enum SettingsToConfirmWords {
    /// One of a newer sdk goes by its key.
    static func label(_ key: String) -> String {
        switch key {
        case SdkSidecarSettingApprovals: return sidecarText("settings_auto_approval_title")
        case SdkSidecarSettingModelsAllow: return sidecarText("models_allow")
        case SdkSidecarSettingModelsTiers: return sidecarText("model_tiers_title")
        case SdkSidecarSettingModelsTeeOnly: return sidecarText("models_tee_only")
        case SdkSidecarSettingModelsResidency: return sidecarText("models_residency")
        case SdkSidecarSettingModelsEgress: return sidecarText("settings_confirm_name_egress")
        case SdkSidecarSettingModelsAnySeller: return sidecarText("models_any_seller")
        case SdkSidecarSettingModelsMcpMail: return sidecarText("settings_confirm_name_mcp_mail")
        case SdkSidecarSettingModelsSignInMail: return sidecarText("settings_confirm_name_sign_in_mail")
        case SdkSidecarSettingCacheLonger: return sidecarText("models_cache_longer")
        case SdkSidecarSettingModelsSearchEngine: return sidecarText("models_search_engine")
        case SdkSidecarSettingDeadlines: return sidecarText("settings_confirm_name_deadlines")
        case SdkSidecarSettingDisclosures: return sidecarText("settings_confirm_name_disclosures")
        case SdkSidecarSettingIndexerGrant: return sidecarText("settings_confirm_name_indexer")
        case SdkSidecarSettingPrograms: return sidecarText("settings_confirm_name_programs")
        case SdkSidecarSettingInstructions: return sidecarText("agent_prefs_instructions")
        default: return sidecarAddress(key)
        }
    }

    // MARK: a value

    static func value(_ value: SettingToConfirm.Value, of key: String) -> String {
        switch value.kindId {
        case SdkSidecarSettingValueOn: return String(localized: "On")
        case SdkSidecarSettingValueOff: return String(localized: "Off")
        case SdkSidecarSettingValueWord: return word(value.text, of: key)
        case SdkSidecarSettingValueText: return value.text
        case SdkSidecarSettingValueList: return list(value.items, of: key)
        case SdkSidecarSettingValueFields:
            return value.fields.isEmpty
                ? sidecarText("settings_confirm_list_none")
                : value.fields.map { field($0, of: key) }.joined(separator: "\n")
        default: return unset(key)
        }
    }

    /// Nothing is set, which means something else for each setting.
    private static func unset(_ key: String) -> String {
        switch key {
        case SdkSidecarSettingModelsAllow: return sidecarText("models_allow_every")
        case SdkSidecarSettingModelsResidency: return sidecarText("models_residency_anywhere")
        case SdkSidecarSettingModelsSearchEngine: return sidecarText("models_search_engine_auto")
        default: return sidecarText("models_default")
        }
    }

    /// One of the setting's own words; one that this app doesn't know stands as
    /// it is.
    private static func word(_ text: String, of key: String) -> String {
        switch (key, text) {
        case (SdkSidecarSettingApprovals, "ask"): return sidecarText("settings_auto_approval_ask")
        case (SdkSidecarSettingApprovals, "auto"), (SdkSidecarSettingCacheLonger, "auto"): return sidecarText("auto")
        case (SdkSidecarSettingModelsSignInMail, "allow"), (SdkSidecarSettingCacheLonger, "on"):
            return String(localized: "On")
        case (SdkSidecarSettingModelsSignInMail, "withhold"), (SdkSidecarSettingCacheLonger, "off"):
            return String(localized: "Off")
        case (SdkSidecarSettingModelsSearchEngine, SdkSidecarModelSearchEngineAuto):
            return sidecarText("models_search_engine_auto")
        case (SdkSidecarSettingModelsSearchEngine, SdkSidecarModelSearchEngineBrave): return "Brave"
        case (SdkSidecarSettingModelsSearchEngine, SdkSidecarModelSearchEngineParallel): return "Parallel"
        default: return sidecarAddress(text)
        }
    }

    /// An empty list of models is no model, never every one.
    private static func list(_ items: [String], of key: String) -> String {
        guard !items.isEmpty else { return sidecarText("settings_confirm_list_none") }
        return items.map { item in
            key == SdkSidecarSettingModelsTiers ? ModelTierWords.pill(item)?.words ?? item : sidecarAddress(item)
        }.joined(separator: ", ")
    }

    private static func field(_ field: SettingToConfirm.Value.Field, of key: String) -> String {
        guard key == SdkSidecarSettingDeadlines else {
            return "\(sidecarAddress(field.name)): \(sidecarAddress(field.value))"
        }
        let minutes = Int64(field.value).map(AgentSettingsWords.minutes) ?? field.value
        switch field.name {
        case "default_minutes": return "\(sidecarText("bot_deadline_default")): \(minutes)"
        case "proposal_cap_minutes": return "\(sidecarText("bot_deadline_maximum")): \(minutes)"
        case "notify_first_pass":
            let state = field.value == "true" ? String(localized: "On") : String(localized: "Off")
            return "\(sidecarText("bot_deadline_notify")): \(state)"
        default: return "\(sidecarAddress(field.name)): \(sidecarAddress(field.value))"
        }
    }

    // MARK: why it waits

    /// Nil for a reason that this app doesn't know.
    static func reason(_ setting: SettingToConfirm) -> String? {
        switch setting.reasonId {
        case SdkSidecarSettingWritten: return sentence("settings_confirm_reason_written", setting.deviceName)
        case SdkSidecarSettingReset: return sentence("settings_confirm_reason_reset", setting.deviceName)
        case SdkSidecarSettingUnread: return sidecarText("settings_confirm_reason_unread")
        case SdkSidecarSettingUnclear: return sentence("settings_confirm_reason_unclear", setting.deviceName)
        case SdkSidecarSettingOther: return sentence("settings_confirm_reason_other", setting.deviceName)
        default: return nil
        }
    }

    /// The reason, and that something waits for the answer.
    static func why(_ setting: SettingToConfirm) -> String? {
        let lines = [reason(setting), setting.waits ? sidecarText("bot_run_needs_confirmation") : nil].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Whose value the other one is.
    static func theirs(_ deviceName: String) -> String { sentence("settings_confirm_theirs", deviceName) }

    /// A device whose name can't be read is told of all the same.
    private static func sentence(_ wordsId: String, _ deviceName: String) -> String {
        sidecarText(wordsId, deviceName.isEmpty ? sidecarText("settings_confirm_no_device") : sidecarName(deviceName))
    }

    // MARK: in a run

    /// The value that holds, the other one where there is one, and why it waits.
    static func inRun(_ setting: SettingToConfirm) -> String {
        [
            value(setting.value, of: setting.id),
            setting.theirs.map { "\(theirs(setting.deviceName)): \(value($0, of: setting.id))" },
            why(setting),
        ].compactMap { $0 }.joined(separator: "\n")
    }

    /// All that is shown of it, for what a yes to it answers.
    static func asked(_ setting: SettingToConfirm) -> [String] { [setting.id, inRun(setting)] }

    // MARK: the page

    /// What the Bot can't do meanwhile, nil where nothing of it waits.
    static func models(_ screen: SettingsToConfirmScreen) -> String? {
        screen.doModelsWait
            ? sidecarText("settings_confirm_models_wait")
            : screen.doRemoteModelsWait ? sidecarText("settings_confirm_remote_wait") : nil
    }

    /// The one button, with how many it answers.
    static func confirm(_ screen: SettingsToConfirmScreen) -> String {
        let count = screen.chosenCount
        return KitRules.facts([
            sidecarText("settings_confirm_do"), 0 < count ? count.formatted() : nil,
        ]) ?? ""
    }

    /// Why nothing was confirmed, nil for no refusal.
    static func failed(_ reasonId: String) -> String? {
        switch reasonId {
        case "": return nil
        case SdkSidecarSettingsToConfirmChanged: return sidecarText("settings_confirm_changed")
        case SdkSidecarSettingsToConfirmOffline: return sidecarText("netshare_offline")
        default: return StorageWords.notReady(reasonId, deviceName: "") ?? sidecarText("storage_act_refused")
        }
    }
}
