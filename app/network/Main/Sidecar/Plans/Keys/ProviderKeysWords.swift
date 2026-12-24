//
//  ProviderKeysWords.swift
//  URnetwork
//
//  What the ids of a provider key say. An amount is about what it came to, and
//  one that isn't known is never 0.
//

import Foundation
import URnetworkSdk

enum ProviderKeysWords {
    /// A form that an address may have: nobody's own, and the same in every
    /// language.
    static let addressExample = "https://models.example.com/v1"

    /// Under its name in the list, nil for one that isn't connected.
    static func row(_ key: ProviderKeysScreen.Key) -> String? {
        guard !key.canConnect else { return nil }
        return KitRules.facts([state(key.stateId), month(key)])
    }

    /// Its most urgent state in few words, nil for one that works.
    private static func state(_ id: String) -> String? {
        switch id {
        case SdkSidecarProviderKeyRefused, SdkSidecarProviderKeyTypeAgain: return sidecarText("provider_key_needs_new")
        case SdkSidecarProviderKeyWaiting: return sidecarText("plans_waiting_for_copy")
        default: return nil
        }
    }

    /// What this month came to, and the limit alone while nobody knows.
    private static func month(_ key: ProviderKeysScreen.Key) -> String {
        guard let spent = key.spentNanoUsd else {
            return limit(isUnlimited: key.isUnlimited, nanoUsd: key.limitNanoUsd)
        }
        return key.isUnlimited
            ? sidecarText("provider_keys_spent_no_limit", money(spent))
            : sidecarText("provider_keys_spent", money(spent), money(key.limitNanoUsd))
    }

    static func limit(isUnlimited: Bool, nanoUsd: Int64) -> String {
        isUnlimited ? String(localized: "No limit") : sidecarText("compute_per_month", money(nanoUsd))
    }

    static func about(_ nanoUsd: Int64) -> String { sidecarText("provider_key_about", money(nanoUsd)) }

    static func money(_ nanoUsd: Int64) -> String { KitMoney.text(nanoUsd: nanoUsd, form: .balance) }

    /// What a model costs, or that nobody said.
    static func price(_ price: ProviderKeysScreen.Price?) -> String {
        guard let price else { return sidecarText("provider_key_price_unknown") }
        return sidecarText(
            "models_price", KitMoney.text(nanoUsd: price.inputNanoUsd, form: .price),
            KitMoney.text(nanoUsd: price.outputNanoUsd, form: .price)
        )
    }

    /// Whether the person has something to do about it.
    static func needsPerson(_ key: ProviderKeysScreen.Key) -> Bool {
        let ids = [
            SdkSidecarProviderKeyNoticeTypeAgain, SdkSidecarProviderKeyNoticeRefused,
            SdkSidecarProviderKeyNoticeChoices, SdkSidecarProviderKeyNoticeFormer,
        ]
        return key.noticeIds.contains(where: ids.contains)
    }

    static func app(_ app: ProviderKeysScreen.App) -> String {
        app.isHere ? app.name : sidecarText(
            "plans_gateway_row", app.name,
            app.deviceName.isEmpty ? sidecarText("bot_sessions_another_device") : sidecarName(app.deviceName)
        )
    }

    /// A use's tokens, and how many calls said nothing of theirs.
    static func tokens(_ use: ProviderKeysScreen.Use, notReportedCount: Int64) -> String? {
        KitRules.facts([
            sidecarText("provider_key_tokens", use.inputTokens.formatted(), use.outputTokens.formatted()),
            notReportedCount == 0 ? nil : sidecarText("provider_key_not_reported", notReportedCount.formatted()),
        ])
    }

    /// The name of what a step is about.
    static func title(_ step: ProviderKeysScreen.Step) -> String {
        step.name.isEmpty
            ? sidecarText("provider_keys_add_address") : sidecarText("provider_key_title", sidecarName(step.name))
    }

    /// Why an act wasn't done, or a field not taken. `name` is who the key is
    /// of, `otherName` the provider that it turned out to be of, and `most`
    /// where a count ends.
    static func error(_ id: String, name: String, otherName: String = "", most: Int = 0) -> String {
        let name = sidecarName(name)
        switch id {
        case SdkSidecarProviderKeyErrorOffline: return sidecarText("compute_pay_offline")
        case SdkSidecarProviderKeyErrorChanged: return sidecarText("agent_prefs_moved")
        case SdkSidecarProviderKeyErrorNotAllowed: return sidecarText("provider_key_error_device")
        case SdkSidecarProviderKeyErrorOff: return sidecarText("provider_key_error_off", name)
        case SdkSidecarProviderKeyErrorWaiting: return sidecarText("plans_waiting_for_copy")
        case SdkSidecarProviderKeyErrorNeedsLimit: return sidecarText("provider_key_error_needs_limit")
        case SdkSidecarProviderKeyErrorTooMany: return sidecarText("provider_key_error_too_many", most.formatted())
        case SdkSidecarProviderKeyErrorName: return sidecarText("provider_key_error_name")
        case SdkSidecarProviderKeyErrorNameTaken: return sidecarText("provider_key_error_name_taken")
        case SdkSidecarProviderKeyErrorAddressHttps: return sidecarText("provider_key_error_https")
        case SdkSidecarProviderKeyErrorAddressForm, SdkSidecarProviderKeyErrorAddressName:
            return sidecarText("provider_key_error_address", addressExample)
        case SdkSidecarProviderKeyErrorAddressLocal, SdkSidecarProviderKeyErrorAddressPrivate,
             SdkSidecarProviderKeyErrorAddressOwn:
            return sidecarText("provider_key_error_private")
        case SdkSidecarProviderKeyErrorAddressListed: return sidecarText("provider_key_error_listed")
        case SdkSidecarProviderKeyErrorAddressPort: return sidecarText("provider_key_error_port")
        case SdkSidecarProviderKeyErrorKeyForm: return sidecarText("provider_key_error_key")
        case SdkSidecarProviderKeyErrorKeyOther:
            return sidecarText("provider_key_error_other", sidecarName(otherName))
        case SdkSidecarProviderKeyErrorUnreachable: return sidecarText("provider_key_error_unreachable", name)
        case SdkSidecarProviderKeyErrorRefused: return sidecarText("provider_key_refused", name)
        case SdkSidecarProviderKeyErrorLimit: return sidecarText("provider_key_error_limit", name)
        case SdkSidecarProviderKeyErrorRegion: return sidecarText("provider_key_error_region", name)
        case SdkSidecarProviderKeyErrorWorkspace: return sidecarText("provider_key_error_workspace")
        case SdkSidecarProviderKeyErrorBusy, SdkSidecarProviderKeyErrorModel, SdkSidecarProviderKeyErrorRequest,
             SdkSidecarProviderKeyErrorProvider:
            return sidecarText("provider_key_error_provider", name)
        case SdkSidecarProviderKeyErrorNoModel: return sidecarText("provider_key_error_no_model")
        case SdkSidecarProviderKeyErrorManyModels:
            return sidecarText("provider_key_error_many_models", most.formatted())
        case SdkSidecarProviderKeyErrorModelName: return sidecarText("provider_key_error_model_name", name)
        case SdkSidecarProviderKeyErrorAmount: return sidecarText("provider_key_error_amount")
        default: return sidecarText("models_change_failed")
        }
    }

    // MARK: a run that stopped at a key

    /// The core's own message is English and says the same.
    static func stop(_ stop: BotRequestsScreen.KeyStop) -> String {
        let name = sidecarName(stop.name)
        switch stop.id {
        case SdkSidecarRunKeyStopLimit: return sidecarText("provider_key_run_limit", name)
        case SdkSidecarRunKeyStopProviderLimit: return sidecarText("provider_key_error_limit", name)
        default: return sidecarText("provider_key_refused", name)
        }
    }

    /// What makes that key work again, on its page.
    static func mend(_ stop: BotRequestsScreen.KeyStop) -> String {
        switch stop.id {
        case SdkSidecarRunKeyStopLimit: return sidecarText("provider_key_raise")
        case SdkSidecarRunKeyStopProviderLimit: return sidecarText("provider_key_raise_there", sidecarName(stop.name))
        default: return sidecarText("provider_key_replace_it")
        }
    }

    /// What a provider said, told apart from the app's words, nil for nothing.
    static func said(_ text: String, by name: String) -> String? {
        text.isEmpty ? nil : sidecarText("provider_key_said", sidecarName(name)) + "\n" + text
    }
}
