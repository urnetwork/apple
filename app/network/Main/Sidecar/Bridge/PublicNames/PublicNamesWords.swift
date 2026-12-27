//
//  PublicNamesWords.swift
//  URnetwork
//
//  What the public names of a computer's ports are called. A service, a device
//  and a name are other people's words: text alone, never a link.
//

import Foundation
import URnetworkSdk

enum PublicNamesWords {
    /// Why this computer gives no names, nil where it does.
    static func unavailable(_ id: String) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarPublishNameUnavailableOldDevice: return sidecarText("publish_name_old_device")
        case SdkSidecarPublishNameUnavailableEnclave: return sidecarText("publish_name_no_enclave")
        default: return sidecarText("publish_name_none")
        }
    }

    static func failed(_ shown: KitShown, deviceName: String) -> String {
        BotRemoteWords.link(shown.errorId, holder: sidecarName(deviceName)) ?? sidecarText("bridge_list_unavailable")
    }

    // MARK: one name

    static func service(_ service: String) -> String {
        service.isEmpty ? sidecarText("publish_name_unknown_service") : sidecarName(service)
    }

    /// How it stands. It is up in no other state than open.
    static func state(_ name: PublicNamesScreen.Name) -> String? {
        switch name.stateId {
        case SdkSidecarPublishNameStateAsking: return sidecarText("publish_name_asking")
        case SdkSidecarPublishNameStateOpening: return sidecarText("publish_name_opening")
        case SdkSidecarPublishNameStateOpen: return name.until.map { sidecarText("bot_thr_until", until($0)) }
        case SdkSidecarPublishNameStateEnded: return name.limit?.text ?? ended(name.endedId)
        default: return nil
        }
    }

    static func until(_ at: Date) -> String {
        at.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }

    static func ended(_ id: String) -> String {
        switch id {
        case SdkSidecarPublishNameEndedRestarted: return sidecarText("publish_name_ended_restarted")
        case SdkSidecarPublishNameEndedTime: return sidecarText("publish_name_ended_time")
        case SdkSidecarPublishNameEndedStopped: return sidecarText("publish_name_ended_stopped")
        case SdkSidecarPublishNameEndedRefused: return sidecarText("publish_name_ended_refused")
        case SdkSidecarPublishNameEndedUnanswered: return sidecarText("publish_name_ended_unanswered")
        case SdkSidecarPublishNameEndedChanged: return sidecarText("publish_name_ended_changed")
        case SdkSidecarPublishNameEndedPortClosed: return sidecarText("publish_name_ended_port_closed")
        case SdkSidecarPublishNameEndedRules: return sidecarText("publish_name_ended_rules")
        case SdkSidecarPublishNameEndedTaken: return sidecarText("publish_name_ended_taken")
        case SdkSidecarPublishNameEndedCertificate: return sidecarText("publish_name_ended_certificate")
        default: return sidecarText("publish_name_ended_failed")
        }
    }

    /// What stopping it, taking it off the list or its new link came to, where
    /// that isn't known.
    static func unsettled(_ name: PublicNamesScreen.Name) -> String? {
        name.isWorking ? nil : error(name.errorId)
    }

    /// Whether its address lets in whoever has it, and so is a secret. So is
    /// that of an audience which this app doesn't know.
    static func isSecret(_ name: PublicNamesScreen.Name) -> Bool {
        name.isUrlSecret || ![
            SdkSidecarBridgeAudienceMembers, SdkSidecarBridgeAudienceDevices, SdkSidecarBridgeAudienceAccounts,
            SdkSidecarBridgeAudienceInvited, SdkSidecarBridgeAudiencePublic,
        ].contains(name.audienceId)
    }

    /// What a link for whoever has it means, or that there is none yet.
    static func link(_ name: PublicNamesScreen.Name) -> String? {
        if name.isOpen, name.canNewLink, name.url == nil {
            return sidecarText("publish_name_no_link")
        }
        return name.url != nil && name.isUrlSecret ? sidecarText("publish_name_link_secret") : nil
    }

    /// Which port and what runs on it, and who may open it.
    static func facts(_ name: PublicNamesScreen.Name) -> String? {
        KitRules.facts([port(name.port), service(name.service), audience(name.audienceId)])
    }

    static func port(_ port: Int64) -> String {
        "\(sidecarText("publish_name_port")) \(sidecarAddress(String(port)))"
    }

    /// A newer one keeps its id: nothing may hide who can open a name.
    static func audience(_ id: String) -> String { BridgeSignInWords.audience(id) ?? id }

    /// Its address, while it is open and one that a browser may be sent to.
    static func address(_ name: PublicNamesScreen.Name) -> URL? {
        guard name.isOpen, let text = name.url?.text, let url = URL(string: text),
              url.scheme == "https", url.user == nil,
              url.host?.lowercased() == name.host.lowercased() else { return nil }
        return url
    }

    // MARK: the sheet

    static func portError(_ id: String) -> String? {
        id == SdkSidecarPublishNameErrorInvalid ? sidecarText("publish_name_error_port_number") : error(id)
    }

    static func error(_ id: String) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarPublishNameErrorInvalid: return sidecarText("publish_name_error_invalid")
        case SdkSidecarPublishNameErrorPortClosed: return sidecarText("publish_name_error_port_closed")
        case SdkSidecarPublishNameErrorPortOwn: return sidecarText("publish_name_error_port_own")
        case SdkSidecarPublishNameErrorTaken: return sidecarText("publish_name_error_taken")
        case SdkSidecarPublishNameErrorRules: return sidecarText("publish_name_error_rules")
        case SdkSidecarPublishNameErrorLimit: return sidecarText("publish_name_error_limit")
        case SdkSidecarPublishNameErrorNotReached: return sidecarText("publish_name_error_not_reached")
        default: return sidecarText("publish_name_error_failed")
        }
    }

    /// What became of Publish, nil while nothing did.
    static func outcome(_ form: PublicNamesScreen.Form) -> String? {
        switch form.stepId {
        case SdkSidecarPublishNameStepFailed: return error(form.errorId) ?? sidecarText("publish_name_error_failed")
        case SdkSidecarPublishNameStepChanged: return sidecarText("team_error_changed")
        default: return nil
        }
    }

    /// All that the yes is about: another choice is another request.
    static func asked(_ form: PublicNamesScreen.Form) -> AnyHashable {
        AnyHashable([
            form.digest, form.portText, form.service, form.host, form.audienceId, "\(form.durationMillis)",
            "\(form.isForStrangers)", form.showsNetwork ? form.networkHost : "",
        ])
    }
}
